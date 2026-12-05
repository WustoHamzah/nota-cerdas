"""Train the shared NotaCerdas Multinomial Naive Bayes model.

Run from the repository root:
    python backend/train_classifier.py

The corpus intentionally labels synthetic augmentation. Its grouped validation
score is a development diagnostic, not a real-world accuracy claim.
"""
from __future__ import annotations

import csv
import json
import math
import random
from collections import Counter, defaultdict
from pathlib import Path

from app.services.classifier import normalize_text

ROOT = Path(__file__).resolve().parents[1]
DATASET = ROOT / "backend" / "data" / "expense_training.csv"
OUTPUT = ROOT / "assets" / "models" / "expense_nb_model.json"
TOKENIZER_VERSION = "notacerdas_normalized_ascii_unigrams_bigrams_v2"
RANDOM_SEED = 20261129


def tokenize(text: str) -> list[str]:
    words = normalize_text(text).split()
    return words + [f"{words[i]}_{words[i + 1]}" for i in range(len(words) - 1)]


def load_rows() -> list[dict[str, str]]:
    with DATASET.open("r", encoding="utf-8-sig", newline="") as handle:
        reader = csv.DictReader(handle)
        rows = []
        for row in reader:
            text = (row.get("text") or "").strip()
            category = (row.get("category") or "").strip()
            if not text or not category:
                continue
            group = (row.get("merchant_group") or "").strip()
            if not group:
                group = " ".join(normalize_text(text).split()[:2])
            rows.append({
                "text": text,
                "category": category,
                "merchant_group": normalize_text(group),
                "source": (row.get("source") or "legacy_unlabelled_source").strip(),
            })
    if not rows:
        raise SystemExit(f"Dataset kosong: {DATASET}")
    return rows


def split_by_merchant_group(
    rows: list[dict[str, str]],
    validation_fraction: float = 0.20,
) -> tuple[list[dict[str, str]], list[dict[str, str]], set[str], set[str]]:
    rng = random.Random(RANDOM_SEED)
    by_category: dict[str, dict[str, list[dict[str, str]]]] = defaultdict(lambda: defaultdict(list))
    for row in rows:
        by_category[row["category"]][row["merchant_group"]].append(row)

    train_rows: list[dict[str, str]] = []
    validation_rows: list[dict[str, str]] = []
    train_groups: set[str] = set()
    validation_groups: set[str] = set()

    for category in sorted(by_category):
        groups = sorted(by_category[category])
        rng.shuffle(groups)
        if len(groups) < 2:
            raise SystemExit(
                f"Kategori {category} hanya memiliki {len(groups)} merchant group; "
                "minimal 2 group dibutuhkan untuk validasi."
            )
        validation_count = max(1, round(len(groups) * validation_fraction))
        validation_count = min(validation_count, len(groups) - 1)
        held_out = set(groups[:validation_count])
        for group, group_rows in by_category[category].items():
            if group in held_out:
                validation_rows.extend(group_rows)
                validation_groups.add(f"{category}::{group}")
            else:
                train_rows.extend(group_rows)
                train_groups.add(f"{category}::{group}")

    if train_groups & validation_groups:
        raise AssertionError("Kebocoran merchant group pada split.")
    return train_rows, validation_rows, train_groups, validation_groups


def build_model(
    train_rows: list[dict[str, str]],
    validation_rows: list[dict[str, str]],
    train_groups: set[str],
    validation_groups: set[str],
) -> dict:
    classes = sorted({row["category"] for row in train_rows})
    vocabulary = sorted({
        token
        for row in train_rows
        for token in tokenize(row["text"])
    })
    token_index = {token: index for index, token in enumerate(vocabulary)}
    class_counts = Counter(row["category"] for row in train_rows)
    feature_counts = {category: Counter() for category in classes}
    token_totals = Counter()

    for row in train_rows:
        counts = Counter(tokenize(row["text"]))
        category = row["category"]
        for token, count in counts.items():
            index = token_index.get(token)
            if index is not None:
                feature_counts[category][index] += count
                token_totals[category] += count

    alpha = 1.0
    class_log_prior = [
        math.log(class_counts[category] / len(train_rows))
        for category in classes
    ]
    feature_log_prob: list[list[float]] = []
    for category in classes:
        denominator = token_totals[category] + alpha * len(vocabulary)
        feature_log_prob.append([
            math.log((feature_counts[category][index] + alpha) / denominator)
            for index in range(len(vocabulary))
        ])

    def predict(text: str) -> str:
        counts = Counter(tokenize(text))
        known = [
            (token_index[token], count)
            for token, count in counts.items()
            if token in token_index
        ]
        if not known:
            return "Lainnya" if "Lainnya" in classes else classes[0]
        scores = [
            class_log_prior[class_index]
            + sum(
                count * feature_log_prob[class_index][index]
                for index, count in known
            )
            for class_index in range(len(classes))
        ]
        return classes[max(range(len(scores)), key=scores.__getitem__)]

    correct = sum(
        predict(row["text"]) == row["category"]
        for row in validation_rows
    )
    accuracy = correct / max(1, len(validation_rows))

    source_counts = Counter(row["source"] for row in train_rows)
    return {
        "model_version": "multinomial_nb_v1",
        "tokenizer": TOKENIZER_VERSION,
        "normalization_version": "notacerdas_norm_v2",
        "classes": classes,
        "vocabulary": token_index,
        "class_log_prior": class_log_prior,
        "feature_log_prob": feature_log_prob,
        "alpha": alpha,
        "training_samples": len(train_rows),
        "validation_samples": len(validation_rows),
        "training_groups": len(train_groups),
        "validation_groups": len(validation_groups),
        "validation_accuracy": round(accuracy, 4),
        "training_source_counts": dict(source_counts),
        "training_note": (
            "Corpus berisi data kurasi awal dan augmentasi sintetis yang diberi label. "
            "Validasi dikelompokkan berdasarkan merchant; skor ini bukan benchmark "
            "independen dunia nyata."
        ),
    }


def main() -> None:
    rows = load_rows()
    counts = Counter(row["category"] for row in rows)
    underfilled = {category: count for category, count in counts.items() if count < 100}
    if underfilled:
        raise SystemExit(
            "Minimal 100 contoh per kategori belum terpenuhi: "
            + ", ".join(f"{key}={value}" for key, value in sorted(underfilled.items()))
        )

    train_rows, validation_rows, train_groups, validation_groups = split_by_merchant_group(rows)
    model = build_model(train_rows, validation_rows, train_groups, validation_groups)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(
        json.dumps(model, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )

    print(f"Model: {OUTPUT}")
    print(f"Dataset: {len(rows)} rows | per category: {dict(sorted(counts.items()))}")
    print(
        f"Train: {model['training_samples']} rows / {model['training_groups']} merchant groups"
    )
    print(
        f"Validation: {model['validation_samples']} rows / {model['validation_groups']} merchant groups"
    )
    print(f"Vocabulary: {len(model['vocabulary'])}")
    print(f"Grouped validation accuracy: {model['validation_accuracy']:.1%}")
    print(f"Training sources: {model['training_source_counts']}")
    print("Catatan: evaluasi independen sintetis/nyata harus dilaporkan terpisah.")


if __name__ == "__main__":
    main()
