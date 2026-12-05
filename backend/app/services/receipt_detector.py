"""Low-memory receipt detector.

The production path uses a trained YOLO ONNX model through ONNX Runtime CPU.
A .pt model is supported only as a development fallback when the optional
Ultralytics stack is installed. Missing weights always produce an explicit
full-image fallback; the service never claims YOLO was used when it was not.
"""
from __future__ import annotations

import logging
import threading
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image

from app.core.config import settings

logger = logging.getLogger(__name__)
PROJECT_ROOT = Path(__file__).resolve().parents[3]
_MODEL: Any = None
_MODEL_KIND: str | None = None
_MODEL_LOAD_ATTEMPTED = False
_MODEL_LOCK = threading.Lock()
_INFERENCE_LOCK = threading.Lock()


@dataclass(frozen=True)
class ReceiptDetection:
    image: Image.Image
    mode: str
    detected: bool
    confidence: float
    bbox: tuple[int, int, int, int]


def _model_path() -> Path:
    configured = Path(settings.yolo_model_path)
    return configured if configured.is_absolute() else (PROJECT_ROOT / configured).resolve()


def reset_model_cache() -> None:
    """Test/development helper to reload a model after replacing its file."""
    global _MODEL, _MODEL_KIND, _MODEL_LOAD_ATTEMPTED
    with _MODEL_LOCK:
        _MODEL = None
        _MODEL_KIND = None
        _MODEL_LOAD_ATTEMPTED = False


def model_status() -> dict[str, Any]:
    path = _model_path()
    return {
        "configured_path": str(path),
        "weights_present": path.is_file(),
        "loaded": _MODEL is not None,
        "runtime": _MODEL_KIND,
        "mode": (
            "yolo_loaded" if _MODEL is not None
            else "weights_available_not_loaded" if path.is_file()
            else "full_image_fallback"
        ),
    }


def _load_model():
    global _MODEL, _MODEL_KIND, _MODEL_LOAD_ATTEMPTED
    if _MODEL_LOAD_ATTEMPTED:
        return _MODEL
    with _MODEL_LOCK:
        if _MODEL_LOAD_ATTEMPTED:
            return _MODEL
        _MODEL_LOAD_ATTEMPTED = True
        path = _model_path()
        if not path.is_file():
            logger.warning("YOLO weights belum tersedia: %s", path)
            return None
        try:
            thread_count = max(1, min(int(settings.yolo_cpu_threads), 4))
            if path.suffix.lower() == ".onnx":
                import onnxruntime as ort

                options = ort.SessionOptions()
                options.intra_op_num_threads = thread_count
                options.inter_op_num_threads = 1
                options.execution_mode = ort.ExecutionMode.ORT_SEQUENTIAL
                options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
                _MODEL = ort.InferenceSession(
                    str(path),
                    sess_options=options,
                    providers=["CPUExecutionProvider"],
                )
                _MODEL_KIND = "onnx"
            elif path.suffix.lower() == ".pt":
                import torch
                from ultralytics import YOLO

                torch.set_num_threads(thread_count)
                try:
                    torch.set_num_interop_threads(1)
                except RuntimeError:
                    pass
                _MODEL = YOLO(str(path))
                _MODEL_KIND = "ultralytics"
            else:
                logger.error("Format bobot YOLO tidak didukung: %s", path.suffix)
        except Exception:
            logger.exception("Gagal memuat model YOLO. OCR akan memakai gambar penuh.")
            _MODEL = None
            _MODEL_KIND = None
        return _MODEL


def _letterbox(image: Image.Image, size: int) -> tuple[np.ndarray, float, int, int]:
    rgb = image.convert("RGB")
    width, height = rgb.size
    ratio = min(size / max(1, width), size / max(1, height))
    resized_width = max(1, int(round(width * ratio)))
    resized_height = max(1, int(round(height * ratio)))
    resized = rgb.resize((resized_width, resized_height), Image.Resampling.BILINEAR)
    canvas = np.full((size, size, 3), 114, dtype=np.uint8)
    left = int(round((size - resized_width) / 2 - 0.1))
    top = int(round((size - resized_height) / 2 - 0.1))
    canvas[top:top + resized_height, left:left + resized_width] = np.asarray(resized)
    tensor = canvas.astype(np.float32).transpose(2, 0, 1)[None, ...] / 255.0
    return tensor, ratio, left, top


def _best_onnx_box(session: Any, image: Image.Image):
    """Decode common Ultralytics ONNX outputs (NMS [N,6] or raw YOLO head)."""
    size = max(320, min(int(settings.yolo_image_size), 640))
    tensor, ratio, pad_x, pad_y = _letterbox(image, size)
    input_name = session.get_inputs()[0].name
    with _INFERENCE_LOCK:
        outputs = session.run(None, {input_name: tensor})
    if not outputs:
        return None
    rows = np.asarray(outputs[0])
    if rows.ndim == 3:
        rows = rows[0]
    if rows.ndim != 2 or rows.size == 0:
        return None

    # Raw YOLO heads are commonly [channels, candidates]; transpose before
    # distinguishing them from NMS output [candidates, 6].
    if rows.shape[0] <= 8 and rows.shape[1] > max(32, rows.shape[0] * 4):
        rows = rows.T

    # Export with nms=True: [x1, y1, x2, y2, confidence, class_id].
    if rows.shape[1] >= 6:
        candidates = rows
        scores = candidates[:, 4].astype(np.float32)
        class_ids = candidates[:, 5].astype(np.int32)
        valid = np.where((scores >= float(settings.yolo_confidence)) & (class_ids == 0))[0]
        if valid.size == 0:
            return None
        best = int(valid[np.argmax(scores[valid])])
        x1, y1, x2, y2 = [float(v) for v in candidates[best, :4]]
        confidence = float(scores[best])
    else:
        # Raw one-class YOLO head: [cx, cy, width, height, class_score, ...].
        if rows.shape[0] <= 8 and rows.shape[1] > rows.shape[0]:
            rows = rows.T
        if rows.shape[1] < 5:
            return None
        scores = rows[:, 4:].max(axis=1).astype(np.float32)
        valid = np.where(scores >= float(settings.yolo_confidence))[0]
        if valid.size == 0:
            return None
        best = int(valid[np.argmax(scores[valid])])
        cx, cy, box_w, box_h = [float(v) for v in rows[best, :4]]
        x1, y1 = cx - box_w / 2, cy - box_h / 2
        x2, y2 = cx + box_w / 2, cy + box_h / 2
        confidence = float(scores[best])

    # Some exports normalize coordinates; standard Ultralytics exports use pixels.
    if max(abs(x1), abs(y1), abs(x2), abs(y2)) <= 1.5:
        x1, x2, y1, y2 = x1 * size, x2 * size, y1 * size, y2 * size

    width, height = image.size
    x1 = (x1 - pad_x) / ratio
    x2 = (x2 - pad_x) / ratio
    y1 = (y1 - pad_y) / ratio
    y2 = (y2 - pad_y) / ratio
    left = max(0, min(int(round(x1)), width - 1))
    top = max(0, min(int(round(y1)), height - 1))
    right = max(left + 1, min(int(round(x2)), width))
    bottom = max(top + 1, min(int(round(y2)), height))
    if right - left < 40 or bottom - top < 40:
        return None
    return (left, top, right, bottom), max(0.0, min(confidence, 1.0))


def detect_receipt(image: Image.Image) -> ReceiptDetection:
    """Detect and crop the receipt. Fall back to the full image on any failure."""
    image = image.convert("RGB")
    full_box = (0, 0, image.width, image.height)
    model = _load_model()
    if model is None:
        mode = "not_configured_full_image" if not _model_path().is_file() else "yolo_runtime_unavailable_full_image"
        return ReceiptDetection(image, mode, False, 0.0, full_box)

    try:
        if _MODEL_KIND == "onnx":
            result = _best_onnx_box(model, image)
            if result is None:
                return ReceiptDetection(image, "no_receipt_detected_full_image", False, 0.0, full_box)
            bbox, confidence = result
        else:
            size = max(320, min(int(settings.yolo_image_size), 640))
            with _INFERENCE_LOCK:
                prediction = model.predict(
                    source=image,
                    conf=float(settings.yolo_confidence),
                    imgsz=size,
                    device="cpu",
                    max_det=5,
                    half=False,
                    verbose=False,
                )[0]
            boxes = getattr(prediction, "boxes", None)
            if boxes is None or len(boxes) == 0:
                return ReceiptDetection(image, "no_receipt_detected_full_image", False, 0.0, full_box)
            best_index = int(boxes.conf.argmax().item())
            bbox = tuple(int(round(v)) for v in boxes.xyxy[best_index].tolist())
            confidence = float(boxes.conf[best_index].item())

        left, top, right, bottom = bbox
        left = max(0, min(left, image.width - 1))
        top = max(0, min(top, image.height - 1))
        right = max(left + 1, min(right, image.width))
        bottom = max(top + 1, min(bottom, image.height))
        if right - left < 40 or bottom - top < 40:
            return ReceiptDetection(image, "invalid_detection_full_image", False, 0.0, full_box)
        return ReceiptDetection(
            image.crop((left, top, right, bottom)),
            "yolo_receipt_crop",
            True,
            confidence,
            (left, top, right, bottom),
        )
    except Exception:
        logger.exception("Inferensi YOLO gagal. OCR memakai gambar penuh.")
        return ReceiptDetection(image, "yolo_error_full_image", False, 0.0, full_box)


def detect_receipt_region(image: Image.Image) -> tuple[Image.Image, str]:
    """Backward-compatible adapter for the server-side Tesseract OCR service."""
    result = detect_receipt(image)
    return result.image, result.mode
