
"""Validate or import the bundled Hanyu HSK practice exams as admin drafts."""

import argparse
import hashlib
import json
import os
import re
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import urlsplit
from uuid import NAMESPACE_URL, uuid5

import httpx

from app.core.contract import validator
from app.core.errors import ApiError
from app.core.media import media_limit, verify_wav


@dataclass(frozen=True)
class ExamDraft:
    level: int
    source: str
    questions: list[dict]
    audio: dict[int, tuple[str, bytes]]


def read_drafts(manifest: Path, audio_dir: Path) -> list[ExamDraft]:
    data = json.loads(manifest.read_text(encoding="utf-8-sig"))
    if not isinstance(data, list) or len(data) != 6:
        raise ValueError("Expected exactly six exam packages.")
    if any(not isinstance(item, dict) for item in data):
        raise ValueError("Invalid exam package.")
    if {item.get("level") for item in data} != set(range(1, 7)):
        raise ValueError("Expected exactly one exam for each HSK level 1–6.")

    question_schema = validator({"$ref": "#/components/schemas/QuestionInput"})
    drafts = []
    for item in sorted(data, key=lambda item: item["level"]):
        level, version = item["level"], item["version"]
        if not isinstance(version, str) or not re.fullmatch(r"[\w-]{1,80}", version):
            raise ValueError(f"HSK {level} has an invalid bundle version.")
        questions = []
        audio = {}
        fingerprint = hashlib.sha256()
        for position, entry in enumerate(item["questions"], 1):
            kind = "listening" if position <= 10 else "reading"
            question = {
                **{key: value for key, value in entry.items() if key != "audio_file"},
                "audio_media_id": None,
            }
            if (
                not question_schema.is_valid(question)
                or question["position"] != position
                or question["kind"] != kind
                or any(not value.strip() for value in question["options"])
                or len({value.strip() for value in question["options"]}) != 4
                or not question["prompt"].strip()
                or not question["explanation"].strip()
            ):
                raise ValueError(f"HSK {level}, question {position}: invalid question.")
            filename = entry.get("audio_file")
            if kind == "listening":
                expected = f"draft-{level}-listening-{position - 1}.wav"
                if filename != expected:
                    raise ValueError(f"HSK {level}, question {position}: expected {expected}.")
                path = audio_dir / filename
                if path.stat().st_size > media_limit("uploadLearningMedia"):
                    raise ValueError(f"{filename}: audio exceeds the upload limit.")
                wav = path.read_bytes()
                try:
                    playable = verify_wav(wav, 1200)
                except ApiError:
                    playable = False
                if not playable:
                    raise ValueError(f"{filename}: invalid WAV.")
                fingerprint.update(hashlib.sha256(wav).digest())
                audio[position] = (filename, wav)
            elif filename is not None:
                raise ValueError(f"HSK {level}, question {position}: reading has audio.")
            questions.append(question)
        if len(questions) != 20 or len(audio) != 10:
            raise ValueError(f"HSK {level} requires 10 listening and 10 reading questions.")
        if len({question["prompt"] for question in questions}) != 20:
            raise ValueError(f"HSK {level} contains duplicate prompts.")
        fingerprint.update(json.dumps(questions, sort_keys=True).encode())
        source = f"Hanyu AI · bộ đề nháp {version} · SHA256 {fingerprint.hexdigest()}"
        drafts.append(ExamDraft(level, source, questions, audio))
    return drafts


def mutation_key(*parts: object) -> str:
    return str(uuid5(NAMESPACE_URL, ":".join(map(str, ("hanyu-dev-exams", *parts)))))


def _call(client, method, path, **kwargs):
    result = client.request(method, path, **kwargs)
    try:
        body = result.json()
    except ValueError:
        body = {}
    if not result.is_success:
        code = body.get("code", "HTTP_ERROR") if isinstance(body, dict) else "HTTP_ERROR"
        raise ValueError(f"{method} {path}: HTTP {result.status_code} ({code}).")
    return body


def import_drafts(client, drafts: list[ExamDraft], report=print) -> None:
    listing = _call(client, "GET", "/v1/admin/tests")
    exams = {row["hsk_level"]: row for row in listing["items"]}
    missing = [str(draft.level) for draft in drafts if draft.level not in exams]
    if missing:
        raise ValueError("Run the dev exam seed first. Missing shells: " + ", ".join(missing))
    for draft in drafts:
        exam = exams[draft.level]
        root = f"/v1/admin/tests/{exam['test_id']}"
        current = _call(client, "GET", root)
        latest = current["latest"]
        content = current["content"]
        if content["source"] == draft.source and len(content["questions"]) == 20:
            report(f"HSK {draft.level}: revision {latest['revision']} already imported.")
            continue
        if latest["status"] == "in_review":
            raise ValueError(f"HSK {draft.level} already has a revision under review.")

        question_payload = []
        for question in draft.questions:
            question = dict(question)
            position = question["position"]
            if position in draft.audio:
                filename, wav = draft.audio[position]
                upload = _call(
                    client,
                    "POST",
                    "/v1/admin/media",
                    headers={
                        "Idempotency-Key": mutation_key(
                            hashlib.sha256(wav).hexdigest(), "audio"
                        )
                    },
                    data={"kind": "learning_audio"},
                    files={"file": (filename, wav, "audio/wav")},
                )
                question["audio_media_id"] = upload["media_id"]
            question_payload.append(question)
        result = _call(
            client,
            "POST",
            root + "/revisions",
            headers={
                "Idempotency-Key": mutation_key(
                    exam["test_id"], latest["revision"], draft.source, "revision"
                )
            },
            json={
                "expected_latest_revision": latest["revision"],
                "content": {
                    "duration_seconds": 1200,
                    "source": draft.source,
                    "license": "Học liệu nội bộ Hanyu AI",
                    "questions": question_payload,
                },
            },
        )
        report(f"HSK {draft.level}: draft revision {result['latest']['revision']}, 20 questions.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("audio_dir", type=Path)
    parser.add_argument("--dev-api-url")
    parser.add_argument("--apply", action="store_true", help="Create drafts in the selected dev API.")
    args = parser.parse_args()
    try:
        drafts = read_drafts(args.manifest, args.audio_dir)
        print("Validated 6 exam packages, 120 questions and 60 WAV files.")
        if args.apply:
            token = os.getenv("HANYU_EXAM_IMPORT_TOKEN", "").strip()
            url = urlsplit(args.dev_api_url or "")
            if (
                not token
                or not url.hostname
                or url.username
                or url.password
                or url.query
                or url.fragment
                or url.path not in ("", "/")
                or (url.scheme != "https" and not (
                    url.scheme == "http" and url.hostname in ("127.0.0.1", "localhost", "::1")
                ))
            ):
                raise ValueError("--apply needs HANYU_EXAM_IMPORT_TOKEN and a dev API origin.")
            with httpx.Client(
                base_url=args.dev_api_url,
                headers={"Authorization": f"Bearer {token}"},
                timeout=30,
            ) as client:
                import_drafts(client, drafts)
    except (OSError, httpx.RequestError, KeyError, TypeError, ValueError) as exc:
        parser.exit(1, f"Import failed: {exc}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
