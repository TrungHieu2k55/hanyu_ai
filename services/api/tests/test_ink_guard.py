"""Shape regression and optional real-ONNX check on synthetic canvases."""
import hashlib
import importlib.util
import io
import json
import math
import os
import random
import unittest
from pathlib import Path

from PIL import Image, ImageDraw

from app.core.errors import ApiError
from app.features.writing.cnn import OnnxModel, rank

HAS_CNN = all(importlib.util.find_spec(name) for name in ("numpy", "hanyu_cnn"))
if HAS_CNN:
    from hanyu_cnn.preprocess import preprocess
    from app.features.writing.ink_guard import Doodle, detect_doodle


def canvas(paths, width):
    image = Image.new("L", (256, 256), 255)
    draw = ImageDraw.Draw(image)
    for points in paths:
        draw.line(points, fill=0, width=width, joint="curve")
    return image


def doodles():
    rng = random.Random(20261219)
    for index in range(6):
        # Irregular ellipse, including shifts, variable radius and thickness.
        phase = rng.uniform(0, 2 * math.pi)
        points = []
        for step in range(96):
            angle = step * 2 * math.pi / 96
            wobble = 1 + .035 * math.sin(angle * 3 + phase) + .018 * math.cos(angle * 7)
            points.append((123 + 81 * wobble * math.cos(angle), 130 + (65 + index * 2) * wobble * math.sin(angle)))
        yield "round", canvas([points + points[:1]], 8 + index)
        for star_type in ("outline", "pentagram"):
            length = 10 if star_type == "outline" else 5
            points = []
            for step in range(length):
                angle = phase + step * (math.pi / 5 if star_type == "outline" else 4 * math.pi / 5)
                radius = 37 if star_type == "outline" and step % 2 else 83
                points.append((128 + radius * math.cos(angle) + rng.uniform(-3, 3), 122 + radius * math.sin(angle) + rng.uniform(-3, 3)))
            yield "star", canvas([points + points[:1]], 8 + index)


ROUGH_CHARACTERS = {
    "人": [[(137, 42), (110, 112), (44, 209)], [(120, 95), (161, 151), (216, 205)]],
    "入": [[(80, 45), (130, 105), (206, 211)], [(145, 82), (103, 148), (49, 210)]],
    "八": [[(98, 60), (75, 127), (39, 204)], [(155, 65), (172, 143), (212, 207)]],
    "十": [[(40, 118), (205, 128)], [(125, 40), (122, 214)]],
    "口": [[(59, 55), (54, 202), (201, 211), (191, 62), (59, 55)]],
    "日": [[(70, 43), (62, 211), (191, 205), (182, 44), (70, 43)], [(66, 128), (186, 125)]],
    "中": [[(47, 75), (45, 167), (211, 171), (205, 74), (47, 75)], [(129, 35), (132, 218)]],
    # A roof over crossing lines covers much of a star without its open middle.
    "早": [[(70, 40), (66, 122)], [(70, 40), (188, 44), (182, 122)], [(68, 80), (184, 84)], [(66, 122), (182, 122)], [(30, 160), (226, 164)], [(126, 122), (128, 228)]],
    "米": [[(126, 40), (129, 220)], [(43, 126), (213, 128)], [(63, 52), (102, 91)], [(190, 53), (147, 97)], [(124, 134), (47, 208)], [(132, 137), (211, 203)]],
}


def characters():
    rng = random.Random(987)
    for character, paths in ROUGH_CHARACTERS.items():
        for width in (8, 13, 18):
            jittered = [[(x + rng.randint(-4, 4), y + rng.randint(-4, 4)) for x, y in path] for path in paths]
            yield character, canvas(jittered, width)


def png(image):
    output = io.BytesIO()
    image.save(output, format="PNG")
    return output.getvalue()


@unittest.skipUnless(HAS_CNN, "Requires handwriting preprocessing dependencies")
class InkGuardTests(unittest.TestCase):
    def test_rejects_round_and_five_point_shapes(self):
        for kind, image in doodles():
            with self.subTest(kind=kind):
                self.assertEqual(detect_doodle(preprocess(image)), Doodle(kind))

    def test_skewed_hand_drawn_star_from_mobile_pad(self):
        # Trace on a 312 x 313 dp pad. The last two points overshoot slightly.
        trace = [
            (145, 183), (153, 196), (156, 213), (175, 252), (222, 351),
            (250, 378), (259, 393), (251, 379), (205, 338), (174, 309),
            (123, 263), (88, 232), (109, 229), (180, 229), (249, 228),
            (261, 224), (246, 245), (211, 266), (179, 278), (148, 303),
            (124, 337), (126, 310), (134, 258), (152, 215), (154, 198),
            (165, 181),
        ]
        points = [(round(10 + (x - 34) * 236 / 312),
                   round(10 + (y - 99) * 236 / 313)) for x, y in trace]
        for width in (6, 8, 10, 12, 14):
            for path in (points, points[::-1]):
                with self.subTest(width=width):
                    self.assertEqual(detect_doodle(preprocess(canvas([path], width))), Doodle.STAR)

    def test_crooked_star_with_curved_arms(self):
        # Drawn on the phone: the first arm bends and the tips are uneven.
        trace = [
            (161, 67), (146, 95), (128, 130), (125, 162), (128, 195),
            (135, 240), (145, 285), (165, 232), (187, 180), (195, 150),
            (208, 127), (220, 105), (190, 113), (150, 125), (115, 134),
            (87, 140), (105, 158), (128, 178), (158, 197), (187, 215),
            (210, 236), (228, 254), (208, 208), (190, 165), (175, 115),
            (161, 67),
        ]
        points = [(round(10 + x * 236 / 312), round(10 + y * 236 / 312)) for x, y in trace]
        # The app always draws with a width of 10.
        for width in (8, 10, 12):
            with self.subTest(width=width):
                self.assertEqual(detect_doodle(preprocess(canvas([points], width))), Doodle.STAR)

    def test_does_not_reject_rough_hanzi(self):
        for character, image in characters():
            with self.subTest(character=character):
                self.assertIsNone(detect_doodle(preprocess(image)))

    @unittest.skipUnless(os.getenv("HANYU_TEST_ONNX_DIR") and importlib.util.find_spec("onnxruntime"), "Requires local ONNX artifact and opt-in")
    def test_real_model_before_after(self):
        folder = Path(os.environ["HANYU_TEST_ONNX_DIR"])
        artifact = folder / "model.onnx"
        model = OnnxModel("fixture", str(artifact), hashlib.sha256(artifact.read_bytes()).hexdigest(), robust=True)
        mapping = json.loads((folder / "class_map.json").read_text(encoding="utf-8"))["classes"]
        classes = [{"hanzi": row["character"], "character_id": str(row["index"])} for row in mapping]
        self.assertEqual(len(classes), model.class_count)
        def original(image):
            # Measure the previous closed-set CNN directly, bypassing the new gate only in this test.
            tensor = preprocess(image)[None]
            scores = model._session.run(None, {model._session.get_inputs()[0].name: tensor})[0][0]
            return rank(scores.tolist(), classes, 3)
        rejected = 0
        highest_bad = 0.0
        for kind, image in doodles():
            previous = original(image)
            self.assertEqual(len(previous), 3)
            highest_bad = max(highest_bad, previous[0]["confidence"])
            with self.subTest(kind=kind), self.assertRaises(ApiError) as error:
                model.logits(png(image))
            self.assertEqual(error.exception.code, "INVALID_CANVAS")
            rejected += 1
        old1 = old3 = correct1 = correct3 = passed = 0
        for character, image in characters():
            previous = original(image)
            current = rank(model.logits(png(image)), classes, 3)
            old1 += previous[0]["hanzi"] == character
            old3 += character in [item["hanzi"] for item in previous]
            correct1 += current[0]["hanzi"] == character
            correct3 += character in [item["hanzi"] for item in current]
            passed += 1
        self.assertGreaterEqual(correct1, old1)
        self.assertGreater(correct3, old3)
        print(f"ONNX synthetic: doodles rejected {rejected}/{rejected}; previous maximum false confidence {highest_bad:.1%}; rough Hanzi accepted {passed}/{passed}, top1 {old1}->{correct1}/{passed}, top3 {old3}->{correct3}/{passed}")
