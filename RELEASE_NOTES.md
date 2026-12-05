# NotaCerdas 1.5.0

## Preserved
- Existing Flutter page layouts, colors, navigation, and transaction editor UI.
- The existing scan widget block is byte-identical to the source project; no visible UI layout/style was changed.
- Existing login, dashboard, history, reports, profile, classifier model, and sync contract.

## Added / improved
- Hybrid YOLO ONNX crop endpoint for FastAPI CPU runtime.
- Android local ML Kit OCR can read returned crop bytes or the original full image.
- Existing file picker accepts JPG/JPEG/PNG/WEBP/PDF without adding a new UI control.
- One-page PDF extraction and compact preview endpoint.
- SQLite local transaction/category/scan_details storage on Android/iOS/macOS with legacy SharedPreferences migration.
- Local scan image persistence and scan provenance metadata.
- Low-spec Gradle and Python runtime settings.
- GitHub Actions CI and signed AAB release workflow templates.
- Training notebook copy corrected for low-spec Colab workflow, nine-category model guard, and ONNX export.

## Not included / not yet available
- Trained YOLO ONNX weights. The uploaded notebook output confirms no annotated YOLO dataset was found.
- Production-quality nine-category NB retraining from the notebook CSV; it currently has only four categories.
- Notion-specific requirements verification; Notion content is not connected in this session.
