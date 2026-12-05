from __future__ import annotations

import json
import math
import re
from collections import Counter
from pathlib import Path


CATEGORY_ORDER = [
    "Makanan & Minuman",
    "Transportasi",
    "Belanja",
    "Kesehatan",
    "Tagihan & Utilitas",
    "Hiburan",
    "Pendidikan",
    "Rumah Tangga",
    "Lainnya",
]
TOKEN_RE = re.compile(r"[a-z0-9]+")
MODEL_PATH = Path(__file__).resolve().parents[3] / "assets" / "models" / "expense_nb_model.json"

# Aturan merek diterapkan HANYA pada nama merchant. Deskripsi barang tidak
# boleh mengalahkan identitas toko (contoh: Indomaret menjual makanan, tetapi
# transaksi tetap dikelompokkan sebagai Belanja).
MERCHANT_BRAND_RULES: dict[str, tuple[str, ...]] = {
    "Makanan & Minuman": (
        "kfc", "starbucks", "mcdonalds", "mc donalds", "mixue", "chatime",
        "jco", "grabfood", "gofood", "hokben", "solaria", "richeese factory",
        "burger king", "pizza hut", "kopi kenangan", "fore coffee",
        "mie gacoan", "yoshinoya", "aqua",
    ),
    "Transportasi": (
        "grab", "gojek", "maxim", "bluebird", "pertamina", "shell",
        "transjakarta", "kai", "damri", "mypertamina", "grab bike",
        "grabcar", "go ride", "go car",
    ),
    "Belanja": (
        "indomaret", "indomarft", "indomarf", "alfamart", "alfamidi",
        "superindo", "hypermart", "tokopedia", "shopee", "lazada", "blibli",
        "uniqlo", "zara", "ruparupa", "ace hardware", "ace",
        "gramedia", "electronic city", "matahari", "sociolla",
    ),
    "Kesehatan": (
        "kimia farma", "guardian", "watsons", "halodoc", "alodokter",
        "apotek", "apotik", "rumah sakit", "klinik", "tolak angin",
    ),
    "Tagihan & Utilitas": (
        "pln", "pdam", "indihome", "telkom", "telkomsel", "biznet",
        "myrepublik", "xl center", "axis center",
    ),
    "Hiburan": (
        "xxi", "cgv", "netflix", "spotify", "youtube premium", "steam",
        "playstation", "disney plus", "vidio", "viu",
    ),
    "Pendidikan": (
        "ruangguru", "zenius", "udemy", "coursera", "skill academy",
        "gramedia digital education",
    ),
    "Rumah Tangga": (
        "ikea", "informa", "depo bangunan", "mitra10", "mr diy",
    ),
    "Lainnya": (
        "fotokopi", "notaris", "kantor pos", "jasa ekspedisi", "hair salon", "salon kecantikan",
    ),
}

RULES: dict[str, tuple[str, ...]] = {
    "Makanan & Minuman": (
        "warteg", "restoran", "restaurant", "rumah makan", "cafe", "kafe",
        "coffee", "kopi", "bakso", "mie", "mi ayam", "nasi", "ayam geprek",
        "pizza", "burger", "sate", "soto", "martabak", "roti", "minuman",
        "makanan", "food", "drink", "gofood", "grabfood", "kfc", "starbucks",
        "mcdonalds", "mixue", "chatime", "jco", "air mineral", "es teh",
    ),
    "Transportasi": (
        "pertamina", "spbu", "bensin", "bbm", "shell", "pertamax", "solar",
        "parkir", "tol", "gojek", "grabbike", "goride", "angkot", "bus",
        "kereta", "travel", "tiket pesawat", "transport", "bengkel", "ojek",
        "taksi", "krl", "commuter line", "e toll", "grabcar", "bluebird",
    ),
    "Belanja": (
        "indomaret", "alfamart", "alfamidi", "superindo", "hypermart",
        "tokopedia", "shopee", "lazada", "blibli", "marketplace", "uniqlo",
        "zara", "minimarket", "supermarket", "pakaian", "sepatu", "elektronik",
        "gramedia", "electronic city", "ruparupa", "ace hardware",
    ),
    "Kesehatan": (
        "apotek", "apotik", "kimia farma", "guardian", "watsons", "rumah sakit",
        "klinik", "dokter", "laboratorium", "obat", "medical", "kesehatan",
        "vitamin", "tolak angin", "resep dokter",
    ),
    "Tagihan & Utilitas": (
        "pln", "listrik", "pdam", "indihome", "telkom", "pulsa", "paket data",
        "token listrik", "tagihan", "iuran bpjs", "wifi", "wi fi", "internet",
        "pascabayar", "operator seluler",
    ),
    "Hiburan": (
        "bioskop", "cinema", "xxi", "cgv", "netflix", "spotify", "youtube premium",
        "game", "steam", "playstation", "konser", "rekreasi", "tiket wisata",
        "hiburan", "karaoke", "disney plus", "billiard", "bowling",
    ),
    "Pendidikan": (
        "sekolah", "kampus", "universitas", "kuliah", "spp", "kursus", "bimbel",
        "buku pelajaran", "alat tulis sekolah", "pendidikan", "perpustakaan",
        "sertifikasi", "les", "praktikum", "ujian",
    ),
    "Rumah Tangga": (
        "toko bangunan", "material bangunan", "furniture", "mebel", "perabot",
        "gas elpiji", "gas lpg", "detergen", "sabun cuci", "peralatan rumah",
        "kebersihan rumah", "perlengkapan rumah", "peralatan dapur",
    ),
    "Lainnya": (
        "fotokopi", "materai", "notaris", "donasi", "sedekah", "biaya admin bank",
        "administrasi bank", "transfer antarbank", "biaya pos", "pengurusan surat",
        "salon", "hair salon",
    ),
}

_SPECIAL_FOLD = str.maketrans({
    "à": "a", "á": "a", "â": "a", "ã": "a", "ä": "a", "å": "a",
    "ā": "a", "ă": "a", "ą": "a", "æ": "ae",
    "ç": "c", "ć": "c", "ĉ": "c", "ċ": "c", "č": "c",
    "ď": "d", "đ": "d", "ð": "d",
    "è": "e", "é": "e", "ê": "e", "ë": "e", "ē": "e",
    "ĕ": "e", "ė": "e", "ę": "e", "ě": "e",
    "ì": "i", "í": "i", "î": "i", "ï": "i", "ĩ": "i",
    "ī": "i", "ĭ": "i", "į": "i", "ı": "i",
    "ñ": "n", "ń": "n", "ņ": "n", "ň": "n",
    "ò": "o", "ó": "o", "ô": "o", "õ": "o", "ö": "o",
    "ø": "o", "ō": "o", "ŏ": "o", "ő": "o", "œ": "oe",
    "ŕ": "r", "ŗ": "r", "ř": "r",
    "ś": "s", "ŝ": "s", "ş": "s", "š": "s", "ß": "ss",
    "ţ": "t", "ť": "t", "ŧ": "t", "þ": "th",
    "ù": "u", "ú": "u", "û": "u", "ü": "u", "ũ": "u",
    "ū": "u", "ŭ": "u", "ů": "u", "ű": "u", "ų": "u",
    "ŵ": "w", "ý": "y", "ÿ": "y", "ŷ": "y",
    "ź": "z", "ż": "z", "ž": "z",
})
_APOSTROPHES = str.maketrans("", "", "'’‘ʼ＇`´")


def normalize_text(text: str | None) -> str:
    """Normalize text identically to lib/local_classifier.dart."""
    value = (text or "").lower().replace("&", " and ")
    value = value.translate(_APOSTROPHES)
    value = value.translate(_SPECIAL_FOLD)
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9]+", " ", value)).strip()



MERCHANT_OCR_ALIASES: dict[str, tuple[str, ...]] = {
    "Alfamart": (
        "alfamart", "attamart", "attamart nn", "attamart n n",
        "attamart minimarket", "attamart mini market", "attamartt",
        "attamartt nn", "alfamart nn", "alfamart n n", "alfamartt",
        "alfamartt nn", "alfamart minimarket", "alfamart mini market",
        "alfamart ritel",
    ),
    "Indomaret": (
        "indomaret", "indomarft", "indomarf", "indomaref", "indomarett",
        "indomaret point", "indomaret fresh",
    ),
    "Alfamidi": ("alfamidi", "alfamidy", "alfamidi supermarket"),
    "Superindo": ("superindo", "super ind0", "superindo supermarket"),
    "Hypermart": ("hypermart", "hyper mart", "hyperm art"),
}


def canonicalize_merchant_name(merchant_name: str | None) -> str:
    """Correct common OCR variants of Indonesian retail merchant names."""
    cleaned = re.sub(r"\s+", " ", (merchant_name or "").strip())
    normalized = normalize_text(cleaned)
    if not normalized:
        return ""

    # Abaikan awalan generik yang kadang ikut terbaca sebagai nama toko.
    for prefix in ("toko", "minimarket", "market"):
        if normalized.startswith(prefix + " "):
            normalized = normalized[len(prefix) + 1 :].strip()
            break

    for canonical, aliases in MERCHANT_OCR_ALIASES.items():
        for alias in aliases:
            candidate = normalize_text(alias)
            if normalized == candidate or normalized.startswith(candidate + " "):
                return canonical
    return cleaned[:200]


def _tokens(text: str) -> list[str]:
    words = TOKEN_RE.findall(normalize_text(text))
    return words + [f"{words[index]}_{words[index + 1]}" for index in range(len(words) - 1)]


def _contains_phrase(text: str, phrase: str) -> bool:
    normalized_text = normalize_text(text)
    normalized_phrase = normalize_text(phrase)
    return bool(normalized_phrase) and f" {normalized_phrase} " in f" {normalized_text} "


def _load_model() -> dict | None:
    try:
        model = json.loads(MODEL_PATH.read_text(encoding="utf-8"))
        if model.get("model_version") != "multinomial_nb_v1":
            return None
        if not model.get("classes") or not model.get("vocabulary"):
            return None
        return model
    except (OSError, ValueError, TypeError):
        return None


_MODEL = _load_model()


def _merchant_brand_classify(merchant_name: str) -> dict | None:
    """Return a deterministic category when the merchant name matches a known brand."""
    for category, brands in MERCHANT_BRAND_RULES.items():
        for brand in brands:
            if _contains_phrase(merchant_name, brand):
                return {
                    "suggested_category": category,
                    "category_confidence": 0.97,
                    "classifier_mode": "merchant_brand_rules_v2",
                }
    return None


def _rule_classify(merchant_name: str, description: str) -> dict:
    merchant_tokens = set(TOKEN_RE.findall(normalize_text(merchant_name)))
    full_text = normalize_text(f"{merchant_name or ''} {description or ''}")
    padded = f" {full_text} "
    scores: dict[str, int] = {}

    for category, phrases in RULES.items():
        score = 0
        for phrase in phrases:
            candidate = normalize_text(phrase)
            if candidate and f" {candidate} " in padded:
                score += 3 if len(candidate.split()) == 1 and candidate in merchant_tokens else 2
        if score:
            scores[category] = score

    if not scores:
        return {
            "suggested_category": "Lainnya",
            "category_confidence": 0.20,
            "classifier_mode": "rule_fallback_v3",
        }

    ranked = sorted(scores.items(), key=lambda item: (-item[1], CATEGORY_ORDER.index(item[0])))
    best_category, best_score = ranked[0]
    second_score = ranked[1][1] if len(ranked) > 1 else 0
    confidence = min(0.90, 0.50 + best_score * 0.08)
    if second_score and best_score - second_score <= 1:
        confidence = min(confidence, 0.58)
    return {
        "suggested_category": best_category,
        "category_confidence": round(confidence, 2),
        "classifier_mode": "rule_fallback_v3",
    }


def classify_text(merchant_name: str | None, description: str | None) -> dict:
    """Classify expenses: merchant identity first, then shared Multinomial NB."""
    merchant = canonicalize_merchant_name(merchant_name)
    details = description or ""

    # A known store must not be reclassified because its receipt lists products
    # from another spending category (e.g. food sold by a convenience store).
    brand_match = _merchant_brand_classify(merchant)
    if brand_match is not None:
        return brand_match

    model = _MODEL
    if model is None:
        return _rule_classify(merchant, details)

    vocabulary: dict[str, int] = model["vocabulary"]
    counts = Counter(_tokens(f"{merchant} {details}"))
    known = [(vocabulary[token], count) for token, count in counts.items() if token in vocabulary]
    if not known:
        return _rule_classify(merchant, details)

    classes: list[str] = model["classes"]
    priors: list[float] = model["class_log_prior"]
    feature_log_prob: list[list[float]] = model["feature_log_prob"]
    scores = [
        priors[class_index]
        + sum(count * feature_log_prob[class_index][token_index] for token_index, count in known)
        for class_index in range(len(classes))
    ]
    max_score = max(scores)
    exp_scores = [math.exp(score - max_score) for score in scores]
    denominator = sum(exp_scores) or 1.0
    probabilities = [score / denominator for score in exp_scores]
    best_index = max(range(len(probabilities)), key=probabilities.__getitem__)

    return {
        "suggested_category": classes[best_index],
        "category_confidence": round(float(probabilities[best_index]), 4),
        "classifier_mode": model["model_version"],
    }
