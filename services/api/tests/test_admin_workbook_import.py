import io
import unittest

from openpyxl import Workbook

from app.core.errors import ApiError
from app.core.ports import Media
from app.features.admin.admin_import import (
    XLSX_MIME,
    canonical_import,
    csv_records,
    stage_rows,
)


class WorkbookImportTests(unittest.TestCase):
    def workbook(self, row=None, extra_sheet=False):
        book = Workbook()
        sheet = book.active
        sheet.append(
            [
                "hanzi",
                "reading_key",
                "pinyin_display",
                "vietnamese",
                "hsk_level",
                "source_name",
                "source_external_id",
                "source_version",
                "license",
                "part_of_speech",
                "example_hanzi",
                "example_pinyin",
                "example_vietnamese",
            ]
        )
        sheet.append(
            row
            or [
                "安排",
                "an1pai2",
                "ānpái",
                "sắp xếp",
                4,
                "Demo",
                "arrange",
                "1",
                "Own content",
                "động từ",
                "我安排了会议。",
                "Wǒ ānpái le huìyì.",
                "Tôi đã sắp xếp cuộc họp.",
            ]
        )
        if extra_sheet:
            book.create_sheet("Extra")
        out = io.BytesIO()
        book.save(out)
        book.close()
        return Media(out.getvalue(), XLSX_MIME)

    def test_image_requires_full_attribution_and_details_are_nested(self):
        from uuid import uuid4

        header, rows = csv_records(canonical_import(self.workbook())[0].data)
        header += [
            "topic",
            "radical",
            "structure",
            "image_media_id",
            "image_alt",
            "image_source",
        ]
        image = str(uuid4())
        row = rows[0] + ["Công việc", "扌", "Trái phải", image, "Họp", "Hanyu AI"]
        good, bad = stage_rows(header, [row, row[:-1] + [""]], {k: k for k in header})
        self.assertEqual(good["content"]["content"]["illustration"]["media_id"], image)
        self.assertEqual(good["content"]["content"]["study_details"]["radical"], "扌")
        self.assertEqual(bad["errors"][0]["field"], "image_media_id")

    def test_import_limit_uses_data_lines_not_csv_header(self):
        source = b"han,reading\n" + b"demo,demo1\n" * 1000
        columns, entries = csv_records(source)
        self.assertEqual(columns, ["han", "reading"])
        self.assertEqual(len(entries), 1000)
        with self.assertRaises(ApiError):
            csv_records(source + b"extra,extra1\n")
        with self.assertRaises(ApiError):
            csv_records(b"han, han\nrow,1\n")
        with self.assertRaises(ApiError):
            csv_records(b"a" * 1001 + b"\nrow\n")

    def test_xlsx_uses_same_csv_validator_and_preserves_examples(self):
        media, columns = canonical_import(self.workbook())
        self.assertEqual(media.content_type, "text/csv")
        header, rows = csv_records(media.data)
        self.assertEqual(columns, header)
        staged = stage_rows(header, rows, {name: name for name in header})
        self.assertEqual(staged[0]["errors"], [])
        content = staged[0]["content"]["content"]
        self.assertEqual(content["hsk_level"], 4)
        self.assertEqual(content["examples"][0]["hanzi"], "我安排了会议。")
        self.assertEqual(content["part_of_speech"], "động từ")

    def test_multiple_sheets_and_formula_are_rejected(self):
        with self.assertRaises(ApiError):
            canonical_import(self.workbook(extra_sheet=True))
        with self.assertRaises(ApiError):
            canonical_import(self.workbook(row=["=1+1"]))

    def test_missing_example_translation_is_a_row_error(self):
        media, _ = canonical_import(
            self.workbook(
                row=[
                    "安排",
                    "an1pai2",
                    "ānpái",
                    "sắp xếp",
                    4,
                    "Demo",
                    "item",
                    "1",
                    "Own",
                    "động từ",
                    "我安排了会议。",
                    "Wǒ ānpái le huìyì.",
                    None,
                ]
            )
        )
        header, rows = csv_records(media.data)
        staged = stage_rows(header, rows, {name: name for name in header})
        self.assertEqual(staged[0]["errors"][0]["field"], "examples")
        self.assertIsNone(staged[0]["content"])
