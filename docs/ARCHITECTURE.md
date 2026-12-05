# NotaCerdas hybrid architecture

## Runtime flow

```text
Flutter Android
  ├─ Camera / image / one-page PDF selection
  ├─ Online: FastAPI YOLO detect → crop JPEG
  ├─ Offline or no YOLO weights: original image fallback
  ├─ Google ML Kit OCR on-device
  ├─ Local receipt parser
  ├─ Local Multinomial Naive Bayes JSON classifier
  ├─ User review/correction
  ├─ SQLite local transactions + scan_details + image file
  └─ SyncService → FastAPI when online

FastAPI
  ├─ JWT auth, account, categories, transaction CRUD, dashboard
  ├─ POST /api/scan-receipt/detect → YOLO ONNX CPU crop
  ├─ POST /api/scan-receipt/render-pdf → text extraction + compact page preview
  ├─ POST /api/scan-receipt → YOLO crop + Tesseract fallback pipeline
  ├─ Python Multinomial Naive Bayes
  └─ SQLite server database
```

## YOLO runtime

The detector prefers `backend/models/receipt_detector.onnx` and ONNX Runtime CPU with two threads. A `.pt` model is supported only as a development fallback when Ultralytics is installed. If no trained weights exist, detector mode is `not_configured_full_image`; this is not reported as successful YOLO inference.

## OCR and classifier

Android OCR is Google ML Kit on-device. YOLO is a remote crop service when the backend is reachable. If the backend is unavailable, ML Kit reads the original full image. Tesseract remains a server fallback for desktop/web and difficult local OCR. Multinomial Naive Bayes runs locally from `assets/models/expense_nb_model.json`; backend has the same classifier implementation/model format.

## Local persistence

Android/iOS/macOS use SQLite (`transactions`, `scan_details`, `categories`, `store_meta`) for local data. On first access, legacy SharedPreferences transaction JSON is migrated per user. Session and token storage remain separate. Web/Windows use the existing SharedPreferences fallback.

`transactions` stores a JSON payload plus indexed user/date/sync fields to preserve the existing sync contract. `scan_details` stores image path, OCR text, detector confidence/mode, and source file type. The local image is stored in the application database directory.

## Offline-first behavior

Transactions are written locally with `local_id`, `client_id`, `local_revision`, and `sync_status`. Synchronization sends pending mutations to FastAPI. `client_id` makes create requests idempotent. Local revision prevents stale responses overwriting newer edits. Scan images and metadata remain local; the current server transaction API does not upload or retain receipt images.

## Boundaries

- PDF is limited to one page to control memory on low-spec devices.
- YOLO needs a trained ONNX file. It is not bundled until annotated receipt images are available.
- Training is a separate Colab workflow; runtime backend does not install PyTorch/Ultralytics by default.
- The Flutter UI layout is preserved. The existing state management is retained; full BLoC/Clean Architecture migration is not part of this patch.
