"""Synthetic fixtures verify mechanics only; never report recognition accuracy from these."""

import csv
import json
import tempfile
import unittest
import struct
from pathlib import Path
from unittest.mock import patch

import numpy as np
import torch
from PIL import Image, ImageDraw

from hanyu_cnn.cache import build_filtered_manifest_and_cache, load_cache, prepare_cached_dataset
from hanyu_cnn.coverage import coverage_report
from hanyu_cnn.data import InkDataset, digest, load_classes, validate_dataset
from hanyu_cnn.model import HanziCNN
from hanyu_cnn.pahcc import prepare_mixed_dataset
from hanyu_cnn.preprocess import InvalidInk, preprocess
from hanyu_cnn.training import TrainConfig, train, validate
from hanyu_cnn.gnt import _decode_tag, convert_gnt_dataset, read_gnt

torch.set_num_threads(2)


class DatasetFixture(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.class_map = self.root / "classes.json"
        self.class_map.write_text(json.dumps({"frozen": True, "classes": [
            {"index": 0, "character": "人"}, {"index": 1, "character": "中"}]}), encoding="utf-8")
        self.sources = self.root / "sources.json"
        self.sources.write_text(json.dumps({"sources": {"fixture": {
            "research_training_allowed": True, "kaggle_processing_allowed": False,
            "evidence_ref": "synthetic-test-only-not-a-real-source"}}}), encoding="utf-8")
        self.manifest = self.root / "manifest.csv"
        self.rows = []
        for writer, split in enumerate(("train", "validation", "test")):
            for label, char in enumerate(("人", "中")):
                name = f"sample-{writer}-{label}.png"
                image = Image.new("L", (64, 64), "white")
                ImageDraw.Draw(image).rectangle((8 + writer, 8 + label, 20 + writer, 35 + label), fill=0)
                image.save(self.root / name)
                self.rows.append({"sample_id": name, "relative_path": name,
                    "sha256": digest(self.root / name), "writer_id": str(writer),
                    "writer_namespace": "fixture-writers", "source_id": "fixture",
                    "class_index": str(label), "character": char, "quality_status": "accepted",
                    "split": split, "permission_ref": "test-fixture-generated"})
        self.write_manifest()

    def write_manifest(self):
        with self.manifest.open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=list(self.rows[0]))
            writer.writeheader()
            writer.writerows(self.rows)

    def gate(self, **kwargs):
        return validate_dataset(self.manifest, self.root, self.class_map, self.sources, **kwargs)


class MixedDatasetTests(DatasetFixture):
    def test_combines_printed_with_train_and_preserves_writer_holdout(self):
        casia = self.root / "casia"
        images = casia / "images"
        images.mkdir(parents=True)
        for row in self.rows:
            self.root.joinpath(row["relative_path"]).replace(images / row["relative_path"])
        self.manifest.replace(casia / "manifest.csv")
        self.class_map.replace(casia / "class_map.json")
        self.sources.replace(casia / "sources.json")
        printed = self.root / "d0"
        for character in ("人", "中"):
            folder = printed / character.encode("gb2312").hex()
            folder.mkdir(parents=True)
            image = Image.new("L", (64, 64), 182)
            x = 14 if character == "人" else 20
            ImageDraw.Draw(image).line((x, 8, 31, 40), fill=0, width=4)
            image.save(folder / "char.png")

        source_path = casia / "sources.json"
        casia_sources = json.loads(source_path.read_text(encoding="utf-8"))
        casia_sources["sources"]["fixture"]["kaggle_processing_allowed"] = True
        source_path.write_text(json.dumps(casia_sources), encoding="utf-8")

        snapshot, report = prepare_mixed_dataset(casia, printed)
        mixed_sources = json.loads((snapshot / "sources.json").read_text(encoding="utf-8"))
        source = mixed_sources["sources"]["PaHCC-d0"]
        self.assertIsNone(source["kaggle_processing_allowed"])
        self.assertFalse(source["commercial_model_deployment_allowed"])
        self.assertEqual(report["pahcc_d0_train"], 2)
        self.assertFalse(report["reused"])
        second, report = prepare_mixed_dataset(
            casia, printed, evidence_ref="", permission_ref="", kaggle_processing_allowed=False
        )
        self.assertEqual(second, snapshot)
        self.assertTrue(report["reused"])
        data, cache_path, _ = prepare_cached_dataset(
            snapshot / "manifest.csv", casia, casia / "class_map.json",
            snapshot / "sources.json", snapshot, platform="kaggle", workers=1
        )
        self.assertEqual(data.classes, ("人", "中"))
        self.assertEqual(data.summary()["split_samples"], {"train": 4, "validation": 2, "test": 2})
        printed_samples = [sample for sample in data.samples if sample.writer_key[0] == "PaHCC-d0"]
        self.assertEqual([sample.split for sample in printed_samples], ["train", "train"])
        for sample in printed_samples:
            with Image.open(sample.path) as image:
                self.assertEqual(image.getpixel((0, 0)), 255)
        result = train(
            data, self.root / "mixed-run", TrainConfig(epochs=1, batch_size=2),
            cache=load_cache(cache_path, data),
        )
        self.assertEqual(result["epochs_completed"], 1)
        self.assertTrue((self.root / "mixed-run/last.pt").is_file())


class ModelTests(unittest.TestCase):
    def test_dynamic_heads_forward_backward(self):
        for classes in (50, 500, 3755):
            with self.subTest(classes=classes):
                model = HanziCNN(classes)
                logits = model(torch.zeros(2, 1, 64, 64))
                self.assertEqual(tuple(logits.shape), (2, classes))
                loss = torch.nn.functional.cross_entropy(logits, torch.tensor([0, classes - 1]))
                loss.backward()
                self.assertTrue(torch.isfinite(model.classifier[-1].weight.grad).all())

    def test_invalid_class_count(self):
        for value in (0, 1, -5, True, 2.5):
            with self.assertRaises(ValueError):
                HanziCNN(value)


class GntConverterTests(unittest.TestCase):
    @staticmethod
    def write_gnt(path, records):
        with path.open("wb") as stream:
            for character, width, height, pixels in records:
                tag = character.encode("gb18030")
                stream.write(struct.pack("<I", 10 + width * height))
                stream.write(tag)
                stream.write(struct.pack("<HH", width, height))
                stream.write(pixels)

    def test_read_and_convert_gnt(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            train = root / "train"
            test = root / "test"
            train.mkdir(); test.mkdir()
            records = [("人", 3, 3, bytes((0, 0, 0, 0, 255, 0, 0, 0, 0))),
                       ("中", 3, 3, bytes((0, 0, 0, 255, 255, 255, 0, 0, 0)))]
            self.write_gnt(train / "writer-a.gnt", records)
            self.write_gnt(train / "writer-b.gnt", [
                (character, width, height, bytes((value + 1) % 256 for value in pixels))
                for character, width, height, pixels in records])
            self.write_gnt(test / "writer-c.gnt", [
                (character, width, height, bytes((value + 2) % 256 for value in pixels))
                for character, width, height, pixels in records])
            self.assertEqual([record.character for record in read_gnt(train / "writer-a.gnt")],
                             ["人", "中"])
            result = convert_gnt_dataset(
                train_roots=[train], test_root=test, output=root / "converted",
                evidence_ref="fixture-evidence", permission_ref="fixture-permission",
                kaggle_processing_allowed=False, validation_fraction=0.5)
            self.assertEqual(result["classes"], 2)
            self.assertEqual(result["split_samples"], {"train": 2, "validation": 2, "test": 2})
            self.assertTrue((root / "converted/manifest.csv").is_file())
            self.assertEqual(load_classes(root / "converted/class_map.json"), ["中", "人"])

    def test_tag_decoder_supports_gb18030_and_utf16(self):
        self.assertEqual(_decode_tag("中".encode("gb18030")), "中")
        self.assertEqual(_decode_tag("中".encode("utf-16le")), "中")
        self.assertEqual(_decode_tag(b"!\x00"), "!")


class PreprocessTests(unittest.TestCase):
    def test_alpha_composite_and_deterministic_input(self):
        transparent = Image.new("RGBA", (96, 80), (0, 0, 0, 0))
        ImageDraw.Draw(transparent).line((20, 10, 50, 65), fill="black", width=4)
        white = Image.new("RGBA", transparent.size, "white")
        white.alpha_composite(transparent)
        first, second = preprocess(transparent), preprocess(white)
        self.assertEqual(first.shape, (1, 64, 64))
        self.assertEqual(first.dtype, np.float32)
        np.testing.assert_array_equal(first, second)
        self.assertGreater(first.max(), 0)
        self.assertEqual(first[:, 0, :].max(), 0)

    def test_blank_and_transparent_canvas_rejected(self):
        for image in (Image.new("L", (32, 32), 255), Image.new("RGBA", (32, 32), (0, 0, 0, 0))):
            with self.assertRaises(InvalidInk):
                preprocess(image)


class GateTests(DatasetFixture):
    def test_valid_fixture_and_frozen_map(self):
        self.assertEqual(self.gate().summary()["split_samples"], {"train": 2, "validation": 2, "test": 2})
        content = json.loads(self.class_map.read_text())
        content["frozen"] = False
        self.class_map.write_text(json.dumps(content))
        with self.assertRaisesRegex(ValueError, "not frozen"):
            self.gate()

    def test_writer_leakage(self):
        self.rows[2]["writer_id"] = self.rows[0]["writer_id"]
        self.write_manifest()
        with self.assertRaisesRegex(ValueError, "Writer leakage"):
            self.gate()

    def test_duplicate_content(self):
        self.rows[1]["relative_path"] = self.rows[0]["relative_path"]
        self.rows[1]["sha256"] = self.rows[0]["sha256"]
        self.write_manifest()
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            self.gate()

    def test_corrupt_hash_and_label(self):
        self.rows[0]["sha256"] = "0" * 64
        self.write_manifest()
        with self.assertRaisesRegex(ValueError, "checksum"):
            self.gate()
        self.rows[0]["character"] = "学"
        self.write_manifest()
        with self.assertRaisesRegex(ValueError, "mismatch"):
            self.gate()

    def test_paths_cannot_escape_root(self):
        self.rows[0]["relative_path"] = "../not-a-sample.png"
        self.write_manifest()
        with self.assertRaises(ValueError):
            self.gate()

    def test_missing_split_coverage(self):
        self.rows.pop()
        self.write_manifest()
        with self.assertRaisesRegex(ValueError, "Insufficient test coverage"):
            self.gate()

    def test_platform_permission_is_separate(self):
        with self.assertRaisesRegex(ValueError, "Kaggle processing"):
            self.gate(platform="kaggle")
        source = json.loads(self.sources.read_text())
        source["sources"]["fixture"]["research_training_allowed"] = False
        self.sources.write_text(json.dumps(source))
        with self.assertRaisesRegex(ValueError, "training permission"):
            self.gate()

    def test_coverage_counts_characters_not_words(self):
        vocabulary = self.root / "vocabulary.csv"
        vocabulary.write_text("hanzi,review_status\n中国,draft\n中国人,draft\n", encoding="utf-8")
        report = coverage_report(vocabulary, load_classes(self.class_map))
        self.assertEqual(report["target_unique_hanzi"], 3)
        self.assertEqual(report["missing"], ["国"])
        self.assertFalse(report["all_vocabulary_rows_reviewed"])

    def test_parallel_cache_preserves_pixels_and_recovers_from_truncation(self):
        blank = self.root / "blank.png"
        Image.new("L", (64, 64), "white").save(blank)
        self.rows.insert(1, {
            **self.rows[0],
            "sample_id": "blank",
            "relative_path": blank.name,
            "sha256": digest(blank),
        })
        self.write_manifest()
        filtered, rejected, cache = (
            self.root / name for name in ("filtered.csv", "rejected.csv", "ink-cache.npy")
        )

        def build():
            return build_filtered_manifest_and_cache(
                self.manifest, self.root, filtered, rejected, cache, workers=2
            )

        report = build()
        self.assertEqual((report["accepted"], report["rejected_blank"]), (6, 1))
        self.assertTrue(build()["reused"])
        dataset = validate_dataset(
            filtered, self.root, self.class_map, self.sources, workers=2, check_ink=False
        )
        pixels = load_cache(cache, dataset)
        for split in ("train", "validation", "test"):
            original = InkDataset(dataset, split)
            optimized = InkDataset(dataset, split, cache=pixels)
            for index in range(len(original)):
                expected, label = original[index]
                actual, cached_label = optimized[index]
                self.assertEqual(label, cached_label)
                self.assertTrue(torch.equal(actual.float() / 255, expected))
        with cache.open("r+b") as stream:
            stream.truncate(128)
        self.assertFalse(build()["reused"])
        np.testing.assert_array_equal(load_cache(cache, dataset), pixels)
        result = train(dataset, self.root / "cached-run", TrainConfig(epochs=1, batch_size=2),
                       cache=pixels, amp=True)
        self.assertEqual(result["epochs_completed"], 1)
        self.assertFalse(result["published"])

    def test_persisted_gate_reuses_snapshot_and_rechecks_changed_permissions(self):
        cache_dir = self.root / "prepared"

        def prepare():
            return prepare_cached_dataset(
                self.manifest, self.root, self.class_map, self.sources, cache_dir, workers=1
            )

        first, _, reused = prepare()
        self.assertFalse(reused)
        with patch("hanyu_cnn.cache.validate_dataset", side_effect=AssertionError("Gate ran again")), \
                patch("hanyu_cnn.cache.Pool", side_effect=AssertionError("Images were opened again")):
            second, pixel_path, reused = prepare()
        self.assertTrue(reused)
        self.assertEqual(first, second)
        self.assertIsInstance(load_cache(pixel_path, second, in_memory=False), np.memmap)

        sources = json.loads(self.sources.read_text(encoding="utf-8"))
        sources["sources"]["fixture"]["research_training_allowed"] = False
        self.sources.write_text(json.dumps(sources), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "training permission"):
            prepare()

    def test_synthetic_one_epoch_checkpoint_is_not_published(self):
        result = train(self.gate(), self.root / "run", TrainConfig(epochs=1, batch_size=2))
        self.assertFalse(result["published"])
        self.assertIsNone(result["test_metrics"])
        checkpoint = torch.load(self.root / "run/best-validation.pt", weights_only=True)
        self.assertEqual(checkpoint["epoch"], 1)
        self.assertEqual(checkpoint["metadata"]["classes"], ["人", "中"])
        with self.assertRaises(FileExistsError):
            train(self.gate(), self.root / "run", TrainConfig(epochs=1))

    def test_resume_matches_uninterrupted_epochs(self):
        data = self.gate()
        train(data, self.root / "continuous", TrainConfig(epochs=2, batch_size=2))
        train(data, self.root / "partial", TrainConfig(epochs=1, batch_size=2))
        result = train(data, self.root / "resumed", TrainConfig(epochs=2, batch_size=2),
                       resume_from=self.root / "partial/last.pt")
        self.assertEqual(result["epochs_completed"], 2)
        full = torch.load(self.root / "continuous/last.pt", weights_only=True)
        resumed = torch.load(self.root / "resumed/last.pt", weights_only=True)
        self.assertEqual(full["history"], resumed["history"])
        for key, tensor in full["model_state_dict"].items():
            self.assertTrue(torch.equal(tensor, resumed["model_state_dict"][key]), key)
        # The checkpoint format from earlier Kaggle runs keeps history in a sibling JSON.
        legacy_path = self.root / "partial/last.pt"
        legacy = torch.load(legacy_path, weights_only=True)
        legacy.pop("history")
        legacy.pop("best_key")
        torch.save(legacy, legacy_path)
        train(data, self.root / "legacy-resumed", TrainConfig(epochs=2, batch_size=2),
              resume_from=legacy_path)
        legacy_result = torch.load(self.root / "legacy-resumed/last.pt", weights_only=True)
        self.assertEqual(full["history"], legacy_result["history"])
        # Running an already completed checkpoint is a no-op, not another training epoch.
        last = self.root / "resumed/last.pt"
        with patch("hanyu_cnn.training.HanziCNN", side_effect=AssertionError("Model started again")):
            repeated = train(data, self.root / "reopened", TrainConfig(epochs=2, batch_size=2),
                             resume_from=last)
        self.assertTrue(repeated["reused"])
        self.assertEqual(repeated["epochs_completed"], 2)
        self.assertEqual(last.read_bytes(), (self.root / "reopened/last.pt").read_bytes())
        with self.assertRaisesRegex(ValueError, "configuration changed"):
            train(data, self.root / "invalid", TrainConfig(epochs=3, batch_size=1),
                  resume_from=self.root / "partial/last.pt")


if __name__ == "__main__":
    unittest.main()
