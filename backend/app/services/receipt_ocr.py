from __future__ import annotations

import logging
import re
import time
from datetime import date
from io import BytesIO
from typing import Any

import numpy as np
from PIL import Image, ImageOps
import pytesseract
from pytesseract import TesseractError, TesseractNotFoundError

from app.core.config import settings
from app.services.classifier import canonicalize_merchant_name, classify_text
from app.services.receipt_detector import detect_receipt_region

logger = logging.getLogger(__name__)
_TESSERACT_LANGUAGE_CACHE: str | None = None

RECEIPT_MARKERS = (
    "total", "subtotal", "kasir", "cashier", "qty", "struk", "receipt",
    "invoice", "tunai", "kembali", "terima kasih", "thank you", "item",
)

# Hanya label total pembayaran yang eksplisit. "subtotal" sengaja tidak masuk.
TOTAL_LABELS: tuple[tuple[re.Pattern[str], int], ...] = (
    (re.compile(r"\bgrand\s+total\b", re.I), 100),
    (re.compile(r"\btotal\s+(?:belanja|bayar|pembayaran|transaksi)\b", re.I), 95),
    (re.compile(r"\bjumlah\s+(?:yang\s+)?(?:harus\s+)?dibayar\b", re.I), 95),
    (re.compile(r"\bharus\s+dibayar\b", re.I), 95),
    (re.compile(r"\bamount\s+due\b", re.I), 95),
    (re.compile(r"\bjumlah\s+bayar\b", re.I), 90),
    (re.compile(r"\bnett(?:o)?\b", re.I), 85),
    (re.compile(r"^\s*total\b", re.I), 80),
)
NEGATIVE_AMOUNT_LABEL = re.compile(
    r"\b(?:sub\s*total|subtotal|tunai|cash|paid|bayar\s+cash|kembali|change|"
    r"diskon|discount|hemat|ppn|pajak|deposit|uang\s+muka)\b",
    re.I,
)
PAYMENT_TAIL = re.compile(
    r"\b(?:tunai|cash|paid|kembali|change|diskon|discount|hemat|ppn|pajak|"
    r"debit|kredit|card|e-money|uang\s+muka)\b",
    re.I,
)
AMOUNT_PATTERN = re.compile(
    r"(?<!\d)(?:rp\.?\s*)?"
    r"(\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{2})?|\d{4,}(?:[.,]\d{2})?|\d{1,3}[.,]\d{2})"
    r"(?!\d)",
    re.I,
)
SUBTOTAL_LABEL = re.compile(r"\b(?:sub\s*total|subtotal|jumlah\s+barang)\b", re.I)
DISCOUNT_LABEL = re.compile(r"\b(?:diskon|discount|potongan)\b", re.I)
TAX_LABEL = re.compile(r"\b(?:ppn|pajak|tax|service\s+charge)\b", re.I)
SUMMARY_LINE = re.compile(
    r"\b(?:sub\s*total|subtotal|grand\s+total|total|tunai|cash|paid|kembali|change|"
    r"diskon|discount|potongan|ppn|pajak|tax|service\s+charge|deposit|uang\s+muka|"
    r"no\s*telp|telepon|phone|tanggal|date|jam|time|kasir|cashier)\b",
    re.I,
)


def _open_base_image(image_bytes: bytes) -> Image.Image:
    """Open, orient and bound the image while retaining its original colour."""
    with Image.open(BytesIO(image_bytes)) as source:
        image = ImageOps.exif_transpose(source).convert("RGB")
    image.thumbnail((2200, 3200), Image.Resampling.LANCZOS)
    return image


def _prepare_image(image_bytes: bytes) -> Image.Image:
    """Compatibility helper returning the light, non-destructive OCR variant."""
    image = _open_base_image(image_bytes)
    return ImageOps.autocontrast(ImageOps.grayscale(image), cutoff=1)


def _estimate_skew_angle(image: Image.Image) -> float:
    """Estimate small receipt skew using a downscaled horizontal projection profile.

    The estimator is deliberately bounded to +/- 5 degrees. It works on a small
    thumbnail so it does not add a large memory or CPU cost to each scan.
    """
    sample = ImageOps.grayscale(image).copy()
    sample.thumbnail((900, 1200), Image.Resampling.BILINEAR)
    pixels = np.asarray(sample, dtype=np.uint8)
    if pixels.size == 0 or float(pixels.std()) < 3.0:
        return 0.0

    best_angle = 0.0
    best_score = -1.0
    for step in range(-10, 11):
        angle = step * 0.5
        rotated = sample.rotate(
            angle,
            resample=Image.Resampling.BILINEAR,
            expand=False,
            fillcolor=255,
        )
        array = np.asarray(rotated, dtype=np.uint8)
        ink = array < 170
        row_projection = ink.sum(axis=1).astype(np.float64)
        score = float(row_projection.var())
        if score > best_score:
            best_score = score
            best_angle = angle

    return best_angle


def _prepare_image_variants(image: Image.Image) -> list[tuple[str, Image.Image]]:
    """Build original, light-preprocess and optional deskew variants."""
    variants: list[tuple[str, Image.Image]] = [("original", image)]
    light = ImageOps.autocontrast(ImageOps.grayscale(image), cutoff=1)
    variants.append(("grayscale_autocontrast", light))

    skew_angle = _estimate_skew_angle(light)
    if abs(skew_angle) >= 0.5:
        deskewed = light.rotate(
            skew_angle,
            resample=Image.Resampling.BICUBIC,
            expand=True,
            fillcolor=255,
        )
        deskewed.thumbnail((2400, 3400), Image.Resampling.LANCZOS)
        variants.append(("deskew", deskewed))

    return variants


def _tesseract_language() -> str:
    global _TESSERACT_LANGUAGE_CACHE
    if _TESSERACT_LANGUAGE_CACHE is not None:
        return _TESSERACT_LANGUAGE_CACHE
    try:
        available = set(pytesseract.get_languages(config=""))
    except (TesseractNotFoundError, TesseractError, RuntimeError, OSError):
        _TESSERACT_LANGUAGE_CACHE = "eng"
        return _TESSERACT_LANGUAGE_CACHE
    if {"ind", "eng"}.issubset(available):
        _TESSERACT_LANGUAGE_CACHE = "ind+eng"
    elif "ind" in available:
        _TESSERACT_LANGUAGE_CACHE = "ind"
    else:
        _TESSERACT_LANGUAGE_CACHE = "eng"
    return _TESSERACT_LANGUAGE_CACHE


def _run_ocr_with_meta(
    image: Image.Image,
    *,
    timeout_seconds: float | None = None,
) -> tuple[str, float]:
    """Run one Tesseract pass and return reconstructed lines plus mean word confidence."""
    try:
        timeout = float(timeout_seconds or settings.ocr_timeout_seconds)
        data = pytesseract.image_to_data(
            image,
            lang=_tesseract_language(),
            config="--oem 3 --psm 6",
            output_type=pytesseract.Output.DICT,
            timeout=max(0.25, timeout),
        )
    except (TesseractNotFoundError, TesseractError, RuntimeError, OSError):
        logger.warning("Tesseract tidak tersedia atau gagal memproses gambar.", exc_info=True)
        return "", 0.0

    line_words: dict[tuple[int, int, int, int], list[str]] = {}
    confidences: list[float] = []
    words = data.get("text", [])
    confs = data.get("conf", [])
    for index, raw_word in enumerate(words):
        word = str(raw_word or "").strip()
        if not word:
            continue
        try:
            confidence = float(confs[index])
        except (IndexError, TypeError, ValueError):
            confidence = -1.0
        if confidence >= 0:
            confidences.append(confidence)

        def _number(key: str) -> int:
            try:
                return int(data.get(key, [0] * len(words))[index])
            except (IndexError, TypeError, ValueError):
                return 0

        line_key = (
            _number("page_num"),
            _number("block_num"),
            _number("par_num"),
            _number("line_num"),
        )
        line_words.setdefault(line_key, []).append(word)

    text = "\n".join(" ".join(parts) for parts in line_words.values())
    mean_confidence = sum(confidences) / len(confidences) if confidences else 0.0
    return text.strip(), round(mean_confidence, 2)


def _run_ocr(image: Image.Image) -> str:
    """Backward-compatible text-only OCR helper."""
    return _run_ocr_with_meta(image)[0]


def _parse_amount(token: str) -> int:
    value = re.sub(r"(?i)rp\.?\s*|idr\s*|[^0-9.,]", "", token)
    if not value:
        return 0

    if "." in value and "," in value:
        if value.rfind(",") > value.rfind("."):
            value = value.rsplit(",", 1)[0].replace(".", "")
        else:
            value = value.rsplit(".", 1)[0].replace(",", "")
    elif "." in value or "," in value:
        separator = "." if "." in value else ","
        parts = value.split(separator)
        if len(parts) > 1 and len(parts[-1]) == 2:
            value = "".join(parts[:-1]) or "0"
        elif len(parts) > 1 and all(len(part) == 3 for part in parts[1:]):
            value = "".join(parts)
        else:
            value = "".join(parts[:-1]) or "0"

    digits = re.sub(r"\D", "", value)
    try:
        amount = int(digits) if digits else 0
    except ValueError:
        return 0
    return amount if 0 < amount <= 10**12 else 0


def _line_total_priority(line: str) -> tuple[int, re.Match[str] | None]:
    negative = NEGATIVE_AMOUNT_LABEL.search(line)
    for pattern, priority in TOTAL_LABELS:
        match = pattern.search(line)
        if match:
            if negative and negative.start() <= match.start():
                return 0, None
            return priority, match
    return 0, None


def _amounts_after_label(line: str, label_match: re.Match[str]) -> list[int]:
    tail = line[label_match.end():]
    payment_tail = PAYMENT_TAIL.search(tail)
    if payment_tail:
        tail = tail[:payment_tail.start()]
    return [
        amount
        for match in AMOUNT_PATTERN.finditer(tail)
        if (amount := _parse_amount(match.group(1))) > 0
    ]


def _amount_after_pattern(lines: list[str], pattern: re.Pattern[str]) -> int | None:
    for index, line in enumerate(lines):
        match = pattern.search(line)
        if not match:
            continue
        amounts = [
            _parse_amount(item.group(1))
            for item in AMOUNT_PATTERN.finditer(line[match.end():])
        ]
        amounts = [amount for amount in amounts if amount > 0]
        if amounts:
            return amounts[-1]
        if index + 1 < len(lines) and not SUMMARY_LINE.search(lines[index + 1]):
            next_amounts = [
                _parse_amount(item.group(1))
                for item in AMOUNT_PATTERN.finditer(lines[index + 1])
            ]
            next_amounts = [amount for amount in next_amounts if amount > 0]
            if len(next_amounts) == 1:
                return next_amounts[0]
    return None


def _extract_total(text: str) -> int:
    """Extract an explicitly labelled final total; never choose the largest amount."""
    lines = [re.sub(r"\s+", " ", line).strip() for line in text.splitlines() if line.strip()]
    candidates: list[tuple[int, int, int]] = []

    for index, line in enumerate(lines):
        priority, match = _line_total_priority(line)
        if not match:
            continue
        amounts = _amounts_after_label(line, match)
        if amounts:
            candidates.append((priority, index, amounts[-1]))
            continue
        if index + 1 < len(lines):
            next_line = lines[index + 1]
            if NEGATIVE_AMOUNT_LABEL.search(next_line):
                continue
            if SUMMARY_LINE.search(next_line):
                continue
            next_amounts = [
                _parse_amount(item.group(1))
                for item in AMOUNT_PATTERN.finditer(next_line)
            ]
            next_amounts = [amount for amount in next_amounts if amount > 0]
            if len(next_amounts) == 1:
                candidates.append((priority - 5, index, next_amounts[0]))

    if not candidates:
        return 0
    candidates.sort(key=lambda item: (item[0], -item[1]), reverse=True)
    return candidates[0][2]


def _extract_receipt_meta(text: str) -> dict[str, int | None]:
    lines = [re.sub(r"\s+", " ", line).strip() for line in text.splitlines() if line.strip()]
    subtotal = _amount_after_pattern(lines, SUBTOTAL_LABEL)
    discount = _amount_after_pattern(lines, DISCOUNT_LABEL)
    tax = _amount_after_pattern(lines, TAX_LABEL)

    item_amounts: list[int] = []
    for line in lines:
        if SUMMARY_LINE.search(line):
            continue
        if re.search(r"\b(?:20\d{2}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}:\d{2})\b", line):
            continue
        amounts = [
            _parse_amount(match.group(1))
            for match in AMOUNT_PATTERN.finditer(line)
        ]
        amounts = [amount for amount in amounts if amount > 0]
        if amounts:
            item_amounts.append(amounts[-1])

    items_sum = sum(item_amounts) if len(item_amounts) >= 2 else None
    return {
        "subtotal_rupiah": subtotal,
        "discount_rupiah": discount,
        "tax_rupiah": tax,
        "items_sum_rupiah": items_sum,
        "items_count": len(item_amounts),
    }


def _within_one_percent(left: int, right: int) -> bool:
    return abs(left - right) <= max(1, int(max(left, right) * 0.01))


def _total_is_consistent(total: int, meta: dict[str, Any]) -> bool:
    if total <= 0:
        return False

    subtotal = meta.get("subtotal_rupiah")
    discount = meta.get("discount_rupiah") or 0
    tax = meta.get("tax_rupiah") or 0
    expected_total: int | None = None
    if isinstance(subtotal, int) and subtotal > 0:
        expected_total = subtotal - discount + tax
        if expected_total > 0 and _within_one_percent(total, expected_total):
            return True
        if discount == 0 and tax == 0 and _within_one_percent(total, subtotal):
            return True

    items_sum = meta.get("items_sum_rupiah")
    if isinstance(items_sum, int) and items_sum > 0 and meta.get("items_count", 0) >= 2:
        if discount == 0 and tax == 0 and _within_one_percent(total, items_sum):
            return True
        if (
            isinstance(subtotal, int)
            and _within_one_percent(items_sum, subtotal)
            and expected_total is not None
            and expected_total > 0
            and _within_one_percent(total, expected_total)
        ):
            return True

    return False


def score_variant(
    text: str,
    total: int,
    meta: dict[str, Any],
    mean_word_confidence: float,
) -> float:
    """Score OCR alternatives using explicit total and arithmetic consistency."""
    score = 2.0 if total > 0 else -4.0
    consistent = _total_is_consistent(total, meta)
    if consistent:
        score += 3.0
    elif total > 0:
        score -= 3.0
    score += max(0.0, min(100.0, mean_word_confidence)) / 50.0
    score += min(int(meta.get("items_count") or 0), 5) * 0.05
    return score


def _extract_date(text: str) -> date | None:
    patterns = (
        re.compile(r"\b(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})\b"),
        re.compile(r"\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b"),
    )
    for index, pattern in enumerate(patterns):
        match = pattern.search(text)
        if not match:
            continue
        try:
            if index == 0:
                year, month, day = map(int, match.groups())
            else:
                day, month, year = map(int, match.groups())
                if year < 100:
                    year += 2000
            result = date(year, month, day)
            return result if result <= date.today() else None
        except ValueError:
            continue

    month_names = {
        "jan": 1, "januari": 1, "feb": 2, "februari": 2,
        "mar": 3, "maret": 3, "apr": 4, "april": 4,
        "mei": 5, "may": 5, "jun": 6, "juni": 6,
        "jul": 7, "juli": 7, "agu": 8, "agustus": 8,
        "sep": 9, "september": 9, "okt": 10, "oktober": 10,
        "nov": 11, "november": 11, "des": 12, "desember": 12,
    }
    match = re.search(r"\b(\d{1,2})\s+([A-Za-z]+)\s+(20\d{2})\b", text, re.I)
    if match:
        month = month_names.get(match.group(2).lower())
        if month:
            try:
                result = date(int(match.group(3)), month, int(match.group(1)))
                return result if result <= date.today() else None
            except ValueError:
                pass
    return None


def _extract_merchant(text: str) -> str:
    ignored = re.compile(
        r"\b(?:struk|receipt|invoice|nota|no\s*telp|telp|tanggal|date|"
        r"kasir|cashier|alamat|address|npwp|customer|terima kasih|thank you|total)\b",
        re.I,
    )
    for raw_line in text.splitlines()[:10]:
        line = re.sub(r"\s+", " ", raw_line).strip(" :-|")
        if len(line) < 3 or ignored.search(line):
            continue
        if sum(character.isalpha() for character in line) < 3:
            continue
        return canonicalize_merchant_name(line[:200])
    return ""


def process_receipt(image_bytes: bytes) -> dict:
    started = time.perf_counter()
    base_image = _open_base_image(image_bytes)
    detected_image, detector_mode = detect_receipt_region(base_image)
    variants = _prepare_image_variants(detected_image)

    # Batasi total waktu OCR agar beberapa varian tidak membuat request menggantung.
    total_budget = max(1.0, min(float(settings.ocr_timeout_seconds), 5.5))
    deadline = started + total_budget
    scored: list[tuple[float, int, str, str, float, dict[str, Any]]] = []

    for index, (variant_name, variant_image) in enumerate(variants):
        remaining = deadline - time.perf_counter()
        if remaining <= 0.25:
            break
        remaining_variants = max(1, len(variants) - index)
        timeout = max(0.25, remaining / remaining_variants)
        text, mean_confidence = _run_ocr_with_meta(
            variant_image,
            timeout_seconds=timeout,
        )
        text = text.strip()
        total = _extract_total(text)
        meta = _extract_receipt_meta(text)
        score = score_variant(text, total, meta, mean_confidence)
        scored.append((score, -index, variant_name, text, mean_confidence, meta))

    if not scored:
        raw_text, mean_confidence = "", 0.0
        variant_name = "ocr_unavailable"
        meta = _extract_receipt_meta("")
    else:
        _, _, variant_name, raw_text, mean_confidence, meta = max(
            scored,
            key=lambda item: (item[0], item[1]),
        )

    merchant = _extract_merchant(raw_text)
    purchased_at = _extract_date(raw_text)
    total = _extract_total(raw_text)
    total_consistent = _total_is_consistent(total, meta)

    lowered = raw_text.lower()
    marker_count = sum(1 for marker in RECEIPT_MARKERS if marker in lowered)
    has_receipt_content = len(raw_text) >= 20 and (
        marker_count > 0 or len(re.findall(r"\d", raw_text)) >= 6
    )

    classification = classify_text(merchant, raw_text)
    category_confidence = float(classification["category_confidence"])
    if not total_consistent or mean_confidence < 60:
        category_confidence = min(category_confidence, 0.50)

    needs_review = (
        not has_receipt_content
        or not merchant
        or purchased_at is None
        or total <= 0
        or not total_consistent
        or mean_confidence < 60
        or category_confidence < 0.35
    )

    return {
        "status": "success" if has_receipt_content else "needs_review",
        "receipt_detected": has_receipt_content,
        "merchant_name": merchant,
        "purchased_at": purchased_at.isoformat() if purchased_at else None,
        "total_rupiah": total,
        "subtotal_rupiah": meta.get("subtotal_rupiah"),
        "discount_rupiah": meta.get("discount_rupiah"),
        "tax_rupiah": meta.get("tax_rupiah"),
        "items_sum_rupiah": meta.get("items_sum_rupiah"),
        "suggested_category": classification["suggested_category"],
        "category_confidence": round(category_confidence, 4),
        "ocr_confidence": round(mean_confidence, 2),
        "total_consistent": total_consistent,
        "ocr_variant": variant_name,
        "needs_review": needs_review,
        "classifier_mode": classification["classifier_mode"],
        "detector_mode": detector_mode,
        "raw_ocr_text": raw_text[:12000],
    }
