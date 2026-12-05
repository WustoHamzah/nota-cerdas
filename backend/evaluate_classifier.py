"""Evaluate the trained classifier on a separate, non-training CSV.

The bundled evaluation corpus is synthetic and must not be presented as a
real-world production benchmark.
"""
from __future__ import annotations

import csv
from collections import Counter
from datetime import date
from pathlib import Path

from app.services.classifier import CATEGORY_ORDER, classify_text

ROOT = Path(__file__).resolve().parents[1]
DATASET = ROOT / "backend" / "data" / "expense_independent_test.csv"
REPORT = ROOT / "backend" / "reports" / "classifier_eval.md"


def main() -> None:
    with DATASET.open("r", encoding="utf-8-sig", newline="") as handle:
        rows = list(csv.DictReader(handle))
    if not rows:
        raise SystemExit(f"Dataset evaluasi kosong: {DATASET}")

    actual = []
    predicted = []
    for row in rows:
        result = classify_text(row.get("merchant_name"), row.get("description") or row["text"])
        actual.append(row["category"])
        predicted.append(result["suggested_category"])

    labels = sorted(set(actual) | set(predicted), key=lambda value: (
        CATEGORY_ORDER.index(value) if value in CATEGORY_ORDER else 999, value
    ))
    confusion = {label: Counter() for label in labels}
    for expected, got in zip(actual, predicted):
        confusion[expected][got] += 1

    per_class = {}
    f1_values = []
    for label in labels:
        tp = confusion[label][label]
        fp = sum(confusion[other][label] for other in labels if other != label)
        fn = sum(confusion[label][other] for other in labels if other != label)
        precision = tp / (tp + fp) if tp + fp else 0.0
        recall = tp / (tp + fn) if tp + fn else 0.0
        f1 = 2 * precision * recall / (precision + recall) if precision + recall else 0.0
        per_class[label] = (precision, recall, f1, sum(confusion[label].values()))
        f1_values.append(f1)

    correct = sum(expected == got for expected, got in zip(actual, predicted))
    accuracy = correct / len(rows)
    macro_f1 = sum(f1_values) / len(f1_values)

    lines = [
        "# Evaluasi Klasifikasi NotaCerdas",
        "",
        f"- Tanggal evaluasi: {date.today().isoformat()}",
        f"- Sumber: `{DATASET.relative_to(ROOT)}`",
        f"- Jumlah sampel: {len(rows)}",
        "- Jenis data: **sintetis**, dibuat terpisah dari data latih; bukan transaksi nyata.",
        "- Data ini tidak boleh dipakai untuk mengklaim akurasi produksi atau generalisasi ke seluruh merchant.",
        f"- Akurasi pada set sintetis: **{accuracy:.2%}** ({correct}/{len(rows)}).",
        f"- Macro F1 pada set sintetis: **{macro_f1:.4f}**.",
        "",
        "## Metrik per kategori",
        "",
        "| Kategori | Sampel | Precision | Recall | F1 |",
        "|---|---:|---:|---:|---:|",
    ]
    for label in labels:
        precision, recall, f1, support = per_class[label]
        lines.append(f"| {label} | {support} | {precision:.3f} | {recall:.3f} | {f1:.3f} |")

    lines.extend([
        "",
        "## Confusion matrix",
        "",
        "Baris = kategori sebenarnya; kolom = prediksi.",
        "",
        "| Aktual / Prediksi | " + " | ".join(labels) + " |",
        "|---|" + "|".join(["---:"] * len(labels)) + "|",
    ])
    for label in labels:
        lines.append(
            "| " + label + " | " + " | ".join(str(confusion[label][target]) for target in labels) + " |"
        )

    lines.extend([
        "",
        "## Batas interpretasi",
        "",
        "Set uji ini berisi 225 contoh sintetis (25 per kategori) yang tidak digunakan dalam pelatihan. "
        "Walaupun dipisahkan dari data latih, distribusinya tetap disusun oleh pengembang dan belum "
        "mewakili variasi struk, merchant, kesalahan OCR, maupun perilaku belanja nyata. "
        "Kriteria evaluasi produksi baru dapat dinyatakan terpenuhi setelah tersedia minimal 200 "
        "transaksi nyata yang dianotasi independen dan tidak digunakan untuk melatih model.",
        "",
        "Aturan merek dijalankan pada nama merchant sebelum Naive Bayes. Nama toko yang dikenal "
        "karena itu dapat menghasilkan prediksi deterministik dan tidak mengukur kemampuan generalisasi NB.",
        "",
    ])
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text("\n".join(lines), encoding="utf-8")
    print(f"Report: {REPORT}")
    print(f"Samples: {len(rows)} | Accuracy: {accuracy:.2%} | Macro F1: {macro_f1:.4f}")
    print("WARNING: synthetic holdout only; not a real-world production benchmark.")


if __name__ == "__main__":
    main()
