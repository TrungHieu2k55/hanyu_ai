"""Register a verified ONNX handwriting model in an explicitly selected database."""

import argparse
import json
import os
import sys
from pathlib import Path

import psycopg

from app.features.writing.cnn import OnnxModel


def register_model(
    connection: psycopg.Connection,
    *,
    version: str,
    checksum: str,
    preprocess_version: str,
    labels: list[str],
    publish: bool = False,
) -> str:
    """Insert all labels atomically. Reusing a version requires the same model and labels."""
    with connection.transaction():
        connection.execute("LOCK TABLE app.model_versions IN SHARE ROW EXCLUSIVE MODE")
        existing = connection.execute(
            """SELECT id, status, weights_sha256, preprocess_version
               FROM app.model_versions WHERE model_version = %s""",
            (version,),
        ).fetchone()
        if existing is None:
            (model_id,) = connection.execute(
                """INSERT INTO app.model_versions
                       (model_version, status, weights_sha256, preprocess_version)
                   VALUES (%s, 'candidate', %s, %s) RETURNING id""",
                (version, checksum, preprocess_version),
            ).fetchone()
            status = "candidate"
            connection.execute(
                """INSERT INTO app.characters (hanzi)
                   SELECT hanzi FROM unnest(%s::text[]) AS labels(hanzi)
                   ON CONFLICT (hanzi) DO NOTHING""",
                (labels,),
            )
            connection.execute(
                """INSERT INTO app.model_classes (model_id, class_index, character_id)
                   SELECT %s, (labels.position - 1)::integer, characters.id
                   FROM unnest(%s::text[]) WITH ORDINALITY AS labels(hanzi, position)
                   JOIN app.characters AS characters ON characters.hanzi = labels.hanzi""",
                (model_id, labels),
            )
        else:
            model_id, status, weights_sha256, stored_preprocess_version = existing
            if (weights_sha256, stored_preprocess_version) != (
                checksum,
                preprocess_version,
            ):
                raise ValueError(
                    "This model version already identifies a different artifact"
                )

        stored_labels = connection.execute(
            """SELECT class_index, hanzi
               FROM app.model_classes AS classes
               JOIN app.characters AS characters ON characters.id = classes.character_id
               WHERE model_id = %s ORDER BY class_index""",
            (model_id,),
        ).fetchall()
        if stored_labels != list(enumerate(labels)):
            raise ValueError("Registry labels differ from the ordered class map")

        if not publish or status == "published":
            return status
        if status != "candidate":
            raise ValueError("Only a candidate can be published")
        active = connection.execute(
            "SELECT model_version FROM app.model_versions WHERE status = 'published'"
        ).fetchone()
        if active is not None:
            raise ValueError(
                "A different model is published. Use a planned model changeover."
            )
        connection.execute(
            "UPDATE app.model_versions SET status = 'published' WHERE id = %s",
            (model_id,),
        )
        return "published"


def main() -> int:
    from hanyu_cnn.data import digest, load_classes

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", required=True)
    parser.add_argument("--onnx", type=Path, required=True)
    parser.add_argument("--weights-sha256", required=True)
    parser.add_argument("--class-map", type=Path, required=True)
    parser.add_argument("--class-map-sha256", required=True)
    parser.add_argument(
        "--publish", action="store_true", help="Activate the registered candidate"
    )
    args = parser.parse_args()
    dsn = os.getenv("HANYU_CNN_REGISTRY_DATABASE_URL")
    if not dsn:
        parser.error("Set HANYU_CNN_REGISTRY_DATABASE_URL for the target database")
    if (
        not 1 <= len(args.version.strip()) <= 100
        or args.version != args.version.strip()
    ):
        parser.error("Provide a non-blank model version of at most 100 characters")

    try:
        if digest(args.class_map) != args.class_map_sha256:
            raise ValueError("Class map checksum does not match the verified export")
        labels = load_classes(args.class_map)
        model = OnnxModel(args.version, str(args.onnx), args.weights_sha256)
        if len(labels) < 3 or model.class_count != len(labels):
            raise ValueError("ONNX output width does not match the ordered class map")
        with psycopg.connect(
            dsn, connect_timeout=5, prepare_threshold=None
        ) as connection:
            status = register_model(
                connection,
                version=model.version,
                checksum=model.sha256,
                preprocess_version=model.preprocess_version,
                labels=labels,
                publish=args.publish,
            )
    except psycopg.Error as exc:
        print(
            f"Model registration failed (database error {exc.sqlstate or 'connection'}).",
            file=sys.stderr,
        )
        return 1
    except (OSError, ValueError) as exc:
        print(f"Model registration failed: {exc}", file=sys.stderr)
        return 1

    print(
        json.dumps(
            {
                "model_version": model.version,
                "status": status,
                "class_count": len(labels),
            }
        )
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
