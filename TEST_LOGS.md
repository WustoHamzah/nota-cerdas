# Test log NotaCerdas 1.5.0

## Backend Python

- `python -m compileall -q backend/app`: passed.
- `python -m unittest discover -s backend/tests -v`: 11 tests passed.
- `python backend/test_api.py`: 15 check groups passed.

Coverage added in this patch:
- Explicit YOLO no-model fallback.
- ONNX NMS output parsing using a fake session and receipt crop.
- Authenticated YOLO detection endpoint fallback response.
- One-page digital PDF text extraction and JPEG preview.

## Not run in this environment

- Flutter pub get/analyze/test/build APK: Flutter SDK unavailable.
- Real ONNX model inference: model not present.
- Physical Android camera/gallery/PDF smoke test: device not attached.
