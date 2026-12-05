# YOLO receipt detector training

The runtime detector uses a trained ONNX model at `backend/models/receipt_detector.onnx` through ONNX Runtime CPU. The application must not claim YOLO is active until a real model file exists and inference returns `yolo_receipt_crop`.

## Dataset required

Prepare one-class receipt detection data in YOLO format:

```text
receipt_dataset/
  data.yaml
  images/train/*.jpg
  images/val/*.jpg
  images/test/*.jpg
  labels/train/*.txt
  labels/val/*.txt
  labels/test/*.txt
```

Each label line: `0 x_center y_center width height`, normalized to 0..1. Class 0 is `receipt`. Keep train/val/test separated by original photo/source to avoid near-duplicate leakage.

## Recommended workflow for low-spec laptops

Use `ml/notebooks/NotaCerdas_Hybrid_LowSpec_Integrated.ipynb` in Google Colab with GPU enabled. Defaults: YOLO11n, image size 512, batch 4, 80 epochs maximum, patience 20, workers 2. If no GPU is available, YOLO training is skipped by default. Do not train the detector on a low-spec laptop unless explicitly overriding the notebook guard.

The notebook exports:

- `assets/models/expense_nb_model.json` only when all nine app categories are represented.
- `backend/models/receipt_detector.onnx` for FastAPI ONNX Runtime CPU.
- `ml/yolo/weights/best.pt` for reproducibility/training continuation.

## Separate training environment

The backend runtime does not install Ultralytics or PyTorch. If you train locally, use a separate venv and `backend/requirements-yolo-training.txt`. Do not install the training stack into the production runtime just to serve ONNX inference.
