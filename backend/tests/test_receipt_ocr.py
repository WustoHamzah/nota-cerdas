import shutil
import sys
import unittest
from io import BytesIO
from pathlib import Path
from unittest.mock import patch

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

BACKEND_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_DIR))

from app.services import receipt_ocr  # noqa: E402


def _font(size=38):
    candidates = [
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "C:/Windows/Fonts/arial.ttf",
        "C:/Windows/Fonts/Arial.ttf",
    ]
    for candidate in candidates:
        try:
            return ImageFont.truetype(candidate, size)
        except OSError:
            continue
    return ImageFont.load_default()


def _receipt_bytes(*, blur=0.0, angle=0.0, noise=0.0):
    image = Image.new("RGB", (900, 1200), "white")
    draw = ImageDraw.Draw(image)
    font = _font()
    lines = [
        "INDOMARET",
        "TOKO CONTOH",
        "28/11/2026 15:30",
        "Air Mineral 2 x 5.000 10.000",
        "Roti Tawar 1 x 15.500 15.500",
        "SUBTOTAL 25.500",
        "TOTAL 25.500",
        "TUNAI 50.000",
        "KEMBALI 24.500",
        "TERIMA KASIH",
    ]
    y = 60
    for line in lines:
        draw.text((60, y), line, font=font, fill="black")
        y += 95
    if blur:
        image = image.filter(ImageFilter.GaussianBlur(blur))
    if angle:
        image = image.rotate(angle, expand=True, fillcolor="white")
    if noise:
        array = np.asarray(image).astype(np.int16)
        rng = np.random.default_rng(42)
        array = np.clip(array + rng.normal(0, noise, array.shape), 0, 255).astype(np.uint8)
        image = Image.fromarray(array)
    output = BytesIO()
    image.save(output, format="PNG")
    return output.getvalue()


class ReceiptOcrQualityTests(unittest.TestCase):
    def test_inconsistent_total_is_never_accepted_without_review(self):
        text = (
            "INDOMARET\n28/11/2026\n"
            "Air Mineral 10.000\nRoti Tawar 15.500\n"
            "SUBTOTAL 25.500\nTOTAL 25.900\n"
            "TUNAI 50.000\nKEMBALI 24.100"
        )
        image = Image.new("RGB", (400, 600), "white")
        with (
            patch.object(receipt_ocr, "_open_base_image", return_value=image),
            patch.object(receipt_ocr, "detect_receipt_region", return_value=(image, "test_full_image")),
            patch.object(receipt_ocr, "_prepare_image_variants", return_value=[("test", image)]),
            patch.object(receipt_ocr, "_run_ocr_with_meta", return_value=(text, 95.0)),
        ):
            result = receipt_ocr.process_receipt(b"not-used-by-patched-image-opener")

        self.assertEqual(result["total_rupiah"], 25900)
        self.assertFalse(result["total_consistent"])
        self.assertTrue(result["needs_review"])
        self.assertLessEqual(result["category_confidence"], 0.50)

    def test_ocr_canonicalizes_attamart_merchant_and_category(self):
        text = (
            "ATTAMART NN\n03/12/2026 15:30\n"
            "Air Mineral 10.000\nRoti 28.000\n"
            "SUBTOTAL 38.000\nTOTAL 38.000\n"
            "TUNAI 50.000\nKEMBALI 12.000"
        )
        image = Image.new("RGB", (400, 600), "white")
        with (
            patch.object(receipt_ocr, "_open_base_image", return_value=image),
            patch.object(receipt_ocr, "detect_receipt_region", return_value=(image, "test_full_image")),
            patch.object(receipt_ocr, "_prepare_image_variants", return_value=[("test", image)]),
            patch.object(receipt_ocr, "_run_ocr_with_meta", return_value=(text, 95.0)),
        ):
            result = receipt_ocr.process_receipt(b"not-used-by-patched-image-opener")

        self.assertEqual(result["merchant_name"], "Alfamart")
        self.assertEqual(result["suggested_category"], "Belanja")
        self.assertEqual(result["total_rupiah"], 38000)

    def test_discount_and_tax_are_included_in_total_validation(self):
        valid_text = (
            "SUBTOTAL 30.000\nDISKON 5.000\nPPN 2.000\nTOTAL 27.000"
        )
        invalid_text = (
            "SUBTOTAL 30.000\nDISKON 5.000\nPPN 2.000\nTOTAL 30.000"
        )
        valid_meta = receipt_ocr._extract_receipt_meta(valid_text)
        invalid_meta = receipt_ocr._extract_receipt_meta(invalid_text)
        self.assertTrue(receipt_ocr._total_is_consistent(27000, valid_meta))
        self.assertFalse(receipt_ocr._total_is_consistent(30000, invalid_meta))

    def test_low_word_confidence_requires_manual_review(self):
        text = (
            "INDOMARET\n28/11/2026\nItem A 10.000\nItem B 15.500\n"
            "SUBTOTAL 25.500\nTOTAL 25.500"
        )
        image = Image.new("RGB", (400, 600), "white")
        with (
            patch.object(receipt_ocr, "_open_base_image", return_value=image),
            patch.object(receipt_ocr, "detect_receipt_region", return_value=(image, "test_full_image")),
            patch.object(receipt_ocr, "_prepare_image_variants", return_value=[("test", image)]),
            patch.object(receipt_ocr, "_run_ocr_with_meta", return_value=(text, 45.0)),
        ):
            result = receipt_ocr.process_receipt(b"not-used-by-patched-image-opener")

        self.assertTrue(result["total_consistent"])
        self.assertTrue(result["needs_review"])
        self.assertLessEqual(result["category_confidence"], 0.50)

    def test_best_consistent_variant_wins(self):
        bad = (
            "INDOMARET\n28/11/2026\nItem A 10.000\nItem B 15.500\n"
            "SUBTOTAL 25.500\nTOTAL 25.900\nTUNAI 50.000"
        )
        good = (
            "INDOMARET\n28/11/2026\nItem A 10.000\nItem B 15.500\n"
            "SUBTOTAL 25.500\nTOTAL 25.500\nTUNAI 50.000"
        )
        image = Image.new("RGB", (400, 600), "white")
        with (
            patch.object(receipt_ocr, "_open_base_image", return_value=image),
            patch.object(receipt_ocr, "detect_receipt_region", return_value=(image, "test_full_image")),
            patch.object(
                receipt_ocr,
                "_prepare_image_variants",
                return_value=[("original", image), ("deskew", image.copy())],
            ),
            patch.object(
                receipt_ocr,
                "_run_ocr_with_meta",
                side_effect=[(bad, 97.0), (good, 90.0)],
            ),
        ):
            result = receipt_ocr.process_receipt(b"not-used-by-patched-image-opener")

        self.assertEqual(result["ocr_variant"], "deskew")
        self.assertEqual(result["total_rupiah"], 25500)
        self.assertTrue(result["total_consistent"])
        self.assertFalse(result["needs_review"])

    @unittest.skipUnless(shutil.which("tesseract"), "Tesseract tidak terpasang; tes OCR nyata dilewati.")
    def test_synthetic_receipt_degradations_are_correct_or_flagged(self):
        variants = {
            "bersih": _receipt_bytes(),
            "blur ringan": _receipt_bytes(blur=1.0),
            "miring 5 derajat": _receipt_bytes(angle=5.0),
            "blur dan noise": _receipt_bytes(blur=0.6, noise=10.0),
        }
        for label, payload in variants.items():
            with self.subTest(label=label):
                result = receipt_ocr.process_receipt(payload)
                if not result["needs_review"]:
                    self.assertEqual(result["total_rupiah"], 25500)
                    self.assertTrue(result["total_consistent"])
                else:
                    self.assertTrue(result["needs_review"])


if __name__ == "__main__":
    unittest.main()
