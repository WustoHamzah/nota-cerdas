import sys
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

BACKEND_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND_DIR))

from app.services import receipt_detector  # noqa: E402


class _Input:
    name = "images"


class _FakeOnnxSession:
    def __init__(self, output):
        self.output = output

    def get_inputs(self):
        return [_Input()]

    def run(self, _outputs, _feed):
        return [self.output]


class ReceiptDetectorTests(unittest.TestCase):
    def tearDown(self):
        receipt_detector._MODEL = None
        receipt_detector._MODEL_KIND = None
        receipt_detector._MODEL_LOAD_ATTEMPTED = False

    def test_missing_model_is_explicit_full_image_fallback(self):
        receipt_detector._MODEL = None
        receipt_detector._MODEL_KIND = None
        receipt_detector._MODEL_LOAD_ATTEMPTED = True
        image = Image.new("RGB", (640, 900), "white")
        result = receipt_detector.detect_receipt(image)
        self.assertFalse(result.detected)
        self.assertEqual(result.mode, "not_configured_full_image")
        self.assertEqual(result.bbox, (0, 0, 640, 900))
        self.assertEqual(result.image.size, image.size)

    def test_onnx_nms_output_crops_receipt_and_reports_confidence(self):
        receipt_detector._MODEL = _FakeOnnxSession(
            np.array([[[120, 90, 400, 450, 0.91, 0]]], dtype=np.float32)
        )
        receipt_detector._MODEL_KIND = "onnx"
        receipt_detector._MODEL_LOAD_ATTEMPTED = True
        image = Image.new("RGB", (640, 900), "white")
        result = receipt_detector.detect_receipt(image)
        self.assertTrue(result.detected)
        self.assertEqual(result.mode, "yolo_receipt_crop")
        self.assertGreaterEqual(result.confidence, 0.90)
        self.assertLess(result.image.width, image.width)
        self.assertLess(result.image.height, image.height)

    def test_onnx_raw_one_class_head_is_decoded(self):
        # Raw YOLO output [channels, candidates] with one receipt candidate.
        raw = np.zeros((1, 5, 64), dtype=np.float32)
        raw[0, :, 0] = [256, 256, 240, 320, 0.93]
        receipt_detector._MODEL = _FakeOnnxSession(raw)
        receipt_detector._MODEL_KIND = "onnx"
        receipt_detector._MODEL_LOAD_ATTEMPTED = True
        image = Image.new("RGB", (640, 900), "white")
        result = receipt_detector.detect_receipt(image)
        self.assertTrue(result.detected)
        self.assertEqual(result.mode, "yolo_receipt_crop")
        self.assertGreaterEqual(result.confidence, 0.92)


if __name__ == "__main__":
    unittest.main()
