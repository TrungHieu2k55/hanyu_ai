import csv

import torch
from PIL import Image, ImageDraw

from hanyu_cnn.canvas import COLUMNS, evaluate, fine_tune, load_canvas
from hanyu_cnn.data import digest, load_classes
from hanyu_cnn.training import TrainConfig, train

from test_foundation import DatasetFixture


class CanvasTests(DatasetFixture):
    def canvas(self, *, leak=False):
        folder = self.root / "canvas"
        folder.mkdir()
        with (folder / "canvas.csv").open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=sorted(COLUMNS))
            writer.writeheader()
            for i, split in enumerate(("train", "validation", "test")):
                for j, character in enumerate(("人", "中")):
                    path = folder / f"{i}-{j}.png"
                    image = Image.new("L", (256, 256), "white")
                    ImageDraw.Draw(image).line((50, 50 + i, 120 + j * 15, 200), fill=0, width=10)
                    image.save(path)
                    writer.writerow({
                        "relative_path": path.name, "sha256": digest(path),
                        "writer_id": "leaked" if leak else f"w{i}", "split": split,
                        "device": "android" if j == 0 else "ios", "kind": "human",
                        "character": character,
                    })
        return folder

    def test_rejects_same_writer_even_on_two_devices(self):
        with self.assertRaisesRegex(ValueError, "more than one split"):
            load_canvas(self.canvas(leak=True), load_classes(self.class_map))

    def test_fine_tune_keeps_frozen_labels_and_scores_holdout_only(self):
        baseline = self.root / "baseline"
        train(self.gate(), baseline, TrainConfig(epochs=1, batch_size=2))
        initial = baseline / "best-validation.pt"
        initial_hash = digest(initial)
        output = self.root / "candidate"
        samples = load_canvas(self.canvas(), load_classes(self.class_map))
        args = (initial, self.class_map, samples, self.root, self.root, output)
        options = {"platform": "local", "replay_minimum": 1, "replay_per_class": 1, "epochs": 1}
        result = fine_tune(*args, **options)
        self.assertEqual(result["initialized_from_sha256"], initial_hash)
        self.assertEqual(result["replay_samples"], 2)
        self.assertEqual(result["best_validation"]["samples"], 2)
        self.assertEqual(digest(initial), initial_hash)
        self.assertFalse(result["published"])
        candidate = output / "best-validation.pt"
        saved = torch.load(candidate, weights_only=True, map_location="cpu")
        self.assertEqual(saved["metadata"]["classes"], ["人", "中"])
        score = evaluate(candidate, self.class_map, samples)
        self.assertEqual(score["metrics"]["all"]["samples"], 2)
        self.assertEqual(score["metrics"]["device:android"]["samples"], 1)
        self.assertEqual(score["metrics"]["device:ios"]["samples"], 1)
        self.assertEqual(score["writers"], 1)
        shifted = evaluate(candidate, self.class_map, samples, center_shifts=True)
        self.assertEqual(shifted["inference_variant"], "center-shifts")
        self.assertEqual(shifted["manifest_fingerprint"], score["manifest_fingerprint"])
        self.assertEqual(shifted["metrics"]["all"]["samples"], 2)
        result = fine_tune(*args, **options)
        self.assertTrue(result["replay_gate_reused"])
        self.assertTrue(result["reused"])
