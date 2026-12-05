"""Train a one-class YOLO receipt detector and optionally export ONNX.

Training should normally run in Google Colab GPU, not on a low-spec laptop.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import shutil


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default="ml/yolo/data.yaml")
    parser.add_argument("--weights", default="yolo11n.pt")
    parser.add_argument("--epochs", type=int, default=80)
    parser.add_argument("--imgsz", type=int, default=512)
    parser.add_argument("--batch", type=int, default=4)
    parser.add_argument("--device", default="")
    parser.add_argument("--allow-cpu", action="store_true")
    parser.add_argument("--export-onnx", action="store_true")
    parser.add_argument("--export-tflite", action="store_true")
    args = parser.parse_args()

    data_path = Path(args.data)
    if not data_path.is_file():
        raise SystemExit(
            f"Dataset config tidak ditemukan: {data_path}. Siapkan dataset YOLO beranotasi dan data.yaml terlebih dahulu."
        )

    try:
        import torch
        from ultralytics import YOLO
    except ImportError as error:
        raise SystemExit("Ultralytics/PyTorch belum terpasang. Gunakan environment training terpisah.") from error

    has_gpu = torch.cuda.is_available()
    if not has_gpu and not args.allow_cpu:
        raise SystemExit(
            "GPU tidak tersedia. Untuk menjaga laptop rendah spesifikasi, training dihentikan. "
            "Gunakan Google Colab GPU atau tambahkan --allow-cpu secara sadar."
        )

    device = args.device.strip() or (0 if has_gpu else "cpu")
    batch = args.batch if has_gpu else min(args.batch, 2)
    torch.set_num_threads(2)

    model = YOLO(args.weights)
    model.train(
        data=str(data_path),
        epochs=args.epochs,
        imgsz=args.imgsz,
        batch=batch,
        device=device,
        workers=2,
        cache=False,
        patience=20,
        pretrained=True,
        optimizer="AdamW",
        cos_lr=True,
        fliplr=0.0,
        flipud=0.0,
        project="ml/yolo/runs/detect",
        name="receipt_detector",
        exist_ok=True,
        plots=True,
        verbose=True,
    )

    best = Path(model.trainer.best)
    if not best.exists():
        raise SystemExit("Training selesai tetapi best.pt tidak ditemukan.")
    print(f"Best weights: {best}")

    best_model = YOLO(str(best))
    if args.export_onnx:
        try:
            exported = best_model.export(format="onnx", imgsz=args.imgsz, opset=12,
                                          simplify=False, dynamic=False, nms=True)
        except Exception as exc:
            print("Export ONNX dengan NMS gagal, mencoba raw output:", repr(exc))
            exported = best_model.export(format="onnx", imgsz=args.imgsz, opset=12,
                                         simplify=False, dynamic=False, nms=False)
        exported_path = Path(exported)
        target = Path("backend/models/receipt_detector.onnx")
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(exported_path, target)
        print(f"ONNX runtime model: {target}")

    if args.export_tflite:
        exported = best_model.export(format="tflite", imgsz=args.imgsz)
        print(f"TFLite export: {exported}")
        print("TFLite belum menjadi runtime utama hybrid C; perlu adapter khusus sebelum digunakan di Flutter.")


if __name__ == "__main__":
    main()
