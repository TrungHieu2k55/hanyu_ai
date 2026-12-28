import asyncio
import hashlib
import io
import json
import math
import os
from functools import lru_cache
from pathlib import Path
from threading import Lock
from typing import Protocol
from uuid import UUID, uuid4

from psycopg.types.json import Jsonb
from pypinyin import Style, lazy_pinyin

from app.core.errors import ApiError, missing, unavailable
from app.core.ports import Call, Result
from app.core.validation import uuid_str
from app.features.accounts.accounts import Accounts
from app.infrastructure.operations import fingerprint, lock_owner, receipt, write_receipt
from app.infrastructure.postgres import Database, many, one


class Model(Protocol):
    version: str
    sha256: str
    preprocess_version: str

    def logits(self, image: bytes) -> list[float]: ...


class OnnxModel:
    def __init__(self, version: str, path: str, expected_hash: str, *, robust: bool = False):
        import onnxruntime
        from hanyu_cnn.preprocess import InvalidInk, PreprocessConfig, preprocess
        from app.features.writing.ink_guard import detect_doodle
        from app.features.writing.robust_inference import robust_logits
        from PIL import Image

        with Path(path).open("rb") as artifact:
            model = artifact.read(64 * 1024 * 1024 + 1)
        if (
            len(model) > 64 * 1024 * 1024
            or hashlib.sha256(model).hexdigest() != expected_hash
        ):
            raise ValueError(
                "CNN weight file is too large or its checksum does not match"
            )
        options = onnxruntime.SessionOptions()
        options.intra_op_num_threads = min(2, os.cpu_count() or 1)
        options.inter_op_num_threads = 1
        self._session = onnxruntime.InferenceSession(
            model, sess_options=options, providers=["CPUExecutionProvider"]
        )
        self._input_name = self._session.get_inputs()[0].name
        self._robust_logits = robust_logits
        self.robust = robust
        self._prepare = preprocess
        self._detect_doodle = detect_doodle
        self._image = Image
        self._invalid_ink = InvalidInk
        self._config = PreprocessConfig()
        self.version, self.sha256 = version, expected_hash
        self.preprocess_version = self._config.version

    @property
    def class_count(self) -> int:
        (output,) = self._session.get_outputs()
        if len(output.shape) != 2 or type(output.shape[1]) is not int:
            raise ValueError(
                "CNN must return one logit per class at a fixed output width"
            )
        return output.shape[1]

    def logits(self, image: bytes) -> list[float]:
        try:
            with self._image.open(io.BytesIO(image)) as canvas:
                tensor = self._prepare(canvas, self._config)[None]
        except self._invalid_ink as exc:
            raise ApiError(
                422, "INVALID_CANVAS", "Hãy viết chữ trước khi nhận diện."
            ) from exc
        if self._detect_doodle(tensor[0]) is not None:
            raise ApiError(
                422,
                "INVALID_CANVAS",
                "Nét vẽ giống hình tròn hoặc ngôi sao. Hãy viết một chữ Hán rồi thử lại.",
            )
        if self.robust:
            return self._robust_logits(tensor[0], self._single_view).tolist()
        return self._single_view(tensor[0]).tolist()

    def _single_view(self, ink):
        result = self._session.run(None, {self._input_name: ink[None]})[0]
        if result.ndim != 2 or result.shape[0] != 1:
            raise ValueError("unexpected CNN output")
        return result[0]


def model_from_env():
    version, path, checksum = [
        os.getenv(var, "").strip()
        for var in ("HANYU_CNN_VERSION", "HANYU_CNN_ONNX", "HANYU_CNN_SHA256")
    ]
    if not any((version, path, checksum)):
        return None
    if not all((version, path, checksum)):
        raise ValueError("Configure CNN version, path and checksum together")
    # This inference variant was validated against the current frozen model.
    # Other registered versions retain their original single-view behavior.
    return OnnxModel(version, path, checksum, robust=version == "casia-pahcc-d0-e30")


# The table stores the three strongest; learners can choose from more.
_STORED, _SHOWN = 3, 10
# Below this the combined views disagreed or the ink was hard to read. Chosen
# on rendered stroke guides, so it only words a hint and promises no accuracy.
_ROBUST_UNREADABLE = 0.3


def rank(logits, classes, count=_SHOWN):
    if (
        len(classes) < 3
        or len(logits) != len(classes)
        or not all(math.isfinite(x) for x in logits)
    ):
        raise unavailable(
            "MODEL_UNAVAILABLE", "Đầu ra CNN không phù hợp danh sách chữ."
        )
    peak = max(logits)
    weights = [math.exp(x - peak) for x in logits]
    total = sum(weights)
    ordered = sorted(range(len(weights)), key=weights.__getitem__, reverse=True)[:count]
    return [
        {
            "character_id": str(classes[i]["character_id"]),
            "hanzi": classes[i]["hanzi"],
            "rank": position,
            "confidence": weights[i] / total,
        }
        for position, i in enumerate(ordered, 1)
    ]


@lru_cache(maxsize=1)
def _reference_meanings() -> dict[str, str]:
    """Dictionary meanings for characters without a published word."""
    path = Path(__file__).with_name("char_meanings.json")
    return json.loads(path.read_text(encoding="utf-8"))["meanings"]


class HandwritingCnn:
    def __init__(self, db: Database, accounts: Accounts, model: Model | None):
        self.db, self.accounts, self.model = db, accounts, model
        self._slot = Lock()

    async def published(self, tx):
        if self.model is None:
            return None
        return await one(
            tx,
            """SELECT * FROM app.model_versions WHERE status='published'
                            AND model_version=%s AND weights_sha256=%s AND preprocess_version=%s""",
            (self.model.version, self.model.sha256, self.model.preprocess_version),
        )

    def _infer(self, image):
        try:
            return self.model.logits(image)
        finally:
            self._slot.release()

    async def predict(self, call: Call) -> Result:
        owner = call.identity.user_id
        operation = "writing.predict"
        digest = fingerprint(
            call, operation, {"sha256": hashlib.sha256(call.media.data).hexdigest()}
        )
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            if prior is not None:
                return Result(200, await self._dto(tx, owner, prior), replayed=True)
            model = await self.published(tx)
            if model is None:
                raise unavailable(
                    "MODEL_UNAVAILABLE", "Chưa nạp model chữ viết đã công bố."
                )
            classes = await many(
                tx,
                """SELECT m.class_index,m.character_id,c.hanzi FROM app.model_classes m
                  JOIN app.characters c ON c.id=m.character_id WHERE m.model_id=%s ORDER BY m.class_index""",
                (model["id"],),
            )
            if any(c["class_index"] != index for index, c in enumerate(classes)):
                raise unavailable(
                    "MODEL_UNAVAILABLE", "Danh sách lớp CNN không liên tục."
                )
        if not self._slot.acquire(blocking=False):
            raise unavailable("MODEL_UNAVAILABLE", "Model đang xử lý ảnh khác.")
        try:
            logits = await asyncio.wait_for(
                asyncio.shield(asyncio.to_thread(self._infer, call.media.data)), 5
            )
        except TimeoutError as exc:
            raise ApiError(
                504, "MODEL_UNAVAILABLE", "Nhận diện quá thời gian.", retryable=True
            ) from exc
        except (ValueError, RuntimeError) as exc:
            raise unavailable(
                "MODEL_UNAVAILABLE", "Không thể nhận diện với model hiện tại."
            ) from exc
        candidates = rank(logits, classes)
        threshold = model["confidence_threshold"]
        # Averaging logits changes the confidence distribution. A threshold
        # calibrated for one view cannot certify the combined result.
        if getattr(self.model, "robust", False):
            unreadable = candidates[0]["confidence"] < _ROBUST_UNREADABLE
            uncertainty = "low_confidence" if unreadable else "normal"
        elif threshold is None:
            uncertainty = "not_calibrated"
        else:
            low = candidates[0]["confidence"] < float(threshold) or (
                candidates[0]["confidence"] - candidates[1]["confidence"]
                < float(model["margin_threshold"])
            )
            uncertainty = "low_confidence" if low else "normal"
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            if prior is not None:
                return Result(200, await self._dto(tx, owner, prior), replayed=True)
            identifier = uuid4()
            op = await write_receipt(
                tx, call, operation, digest, identifier, "prediction_attempt"
            )
            await tx.execute(
                """INSERT INTO app.prediction_attempts(id,owner_id,model_id,operation_id,candidates,uncertainty)
                VALUES (%s,%s,%s,%s,%s,%s)""",
                (
                    identifier,
                    owner,
                    model["id"],
                    op,
                    Jsonb(candidates[:_STORED]),
                    uncertainty,
                ),
            )
            # A replayed request can only return the stored candidates.
            return Result(200, await self._dto(tx, owner, identifier, candidates))

    @staticmethod
    async def _dto(tx, owner, prediction, shown=None):
        row = await one(
            tx,
            """SELECT p.id,m.model_version,p.candidates,p.uncertainty,p.confirmed_character_id,p.confirmed_at
            FROM app.prediction_attempts p JOIN app.model_versions m ON m.id=p.model_id
            WHERE p.owner_id=%s AND p.id=%s""",
            (owner, prediction),
        )
        if row is None:
            raise missing()
        if shown is not None:
            row = {**row, "candidates": shown}
        words = await many(
            tx,
            """SELECT DISTINCT v.hanzi, r.pinyin_display AS pinyin, r.vietnamese
            FROM app.vocabulary v JOIN app.vocabulary_revisions r
              ON r.id=v.published_revision_id AND r.status='published'
            WHERE v.hanzi=ANY(%s) ORDER BY v.hanzi,r.pinyin_display,r.vietnamese""",
            ([candidate["hanzi"] for candidate in row["candidates"]],),
        )
        meanings = {}
        for word in words:
            meanings.setdefault(word["hanzi"], []).append(word)
        candidates = []
        for candidate in row["candidates"]:
            readings = meanings.get(candidate["hanzi"], [])
            if readings:
                candidate = {
                    **candidate,
                    "pinyin": " / ".join(dict.fromkeys(word["pinyin"] for word in readings))[:300],
                    "vietnamese": "; ".join(dict.fromkeys(word["vietnamese"] for word in readings))[:1000],
                }
            else:
                pinyin = " ".join(lazy_pinyin(candidate["hanzi"], style=Style.TONE))
                if pinyin.replace(" ", "") != candidate["hanzi"]:
                    candidate = {**candidate, "pinyin": pinyin}
                if meaning := _reference_meanings().get(candidate["hanzi"]):
                    candidate = {
                        **candidate,
                        "vietnamese": meaning,
                        "meaning_source": "cvdict",
                    }
            candidates.append(candidate)
        return {
            **row,
            "candidates": candidates,
            "id": str(row["id"]),
            "confirmed_character_id": uuid_str(row["confirmed_character_id"]),
            "confirmed_at": row["confirmed_at"].isoformat()
            if row["confirmed_at"]
            else None,
        }

    async def confirm(self, call: Call) -> Result:
        owner, prediction, character = (
            call.identity.user_id,
            call.path["prediction_id"],
            call.body["character_id"],
        )
        operation = "writing.confirm"
        digest = fingerprint(call, operation, {**call.path, **call.body})
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            result = await self._dto(tx, owner, prediction)
            if prior is not None:
                return Result(200, result, replayed=True)
            if result["confirmed_character_id"] not in {None, character.lower()}:
                raise ApiError(409, "INVALID_STATE", "Đã xác nhận một chữ khác.")
            if result["confirmed_character_id"] is None:
                valid = await one(
                    tx,
                    """SELECT c.character_id FROM app.prediction_attempts p JOIN app.model_classes c
                    ON c.model_id=p.model_id WHERE p.id=%s AND p.owner_id=%s AND c.character_id=%s""",
                    (prediction, owner, character),
                )
                if valid is None:
                    raise missing()
                await tx.execute(
                    """UPDATE app.prediction_attempts SET confirmed_character_id=%s,confirmed_at=clock_timestamp()
                    WHERE id=%s AND owner_id=%s""",
                    (character, prediction, owner),
                )
                await tx.execute(
                    """INSERT INTO app.activity_events(owner_id,prediction_attempt_id,occurred_at)
                    VALUES (%s,%s,clock_timestamp())""",
                    (owner, prediction),
                )
            await write_receipt(
                tx, call, operation, digest, UUID(prediction), "prediction_attempt"
            )
            return Result(200, await self._dto(tx, owner, prediction))
