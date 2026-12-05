import json
import sys
import unittest
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parents[1]
ROOT = BACKEND_DIR.parent
sys.path.insert(0, str(BACKEND_DIR))

from app.services.classifier import canonicalize_merchant_name, classify_text, normalize_text  # noqa: E402


class ClassifierGoldenTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        golden_path = ROOT / "test" / "golden" / "classifier_cases.json"
        cls.cases = json.loads(golden_path.read_text(encoding="utf-8"))

    def test_golden_categories_match(self):
        self.assertGreaterEqual(len(self.cases), 60)
        failures = []
        for index, case in enumerate(self.cases, start=1):
            result = classify_text(case["merchant_name"], case["description"])
            if result["suggested_category"] != case["expected_category"]:
                failures.append(
                    f"#{index} {case['case']}: expected={case['expected_category']} "
                    f"got={result['suggested_category']}"
                )
        self.assertFalse(failures, "\n".join(failures))

    def test_normalization_removes_apostrophe_accents_and_folds_ampersand(self):
        self.assertEqual(normalize_text("McDonald’s Café & Roti"), "mcdonalds cafe and roti")

    def test_common_ocr_merchant_alias_is_canonicalized(self):
        self.assertEqual(canonicalize_merchant_name("Attamart NN"), "Alfamart")
        result = classify_text("Attamart NN", "pulsa, minuman, snack")
        self.assertEqual(result["suggested_category"], "Belanja")
        self.assertEqual(result["classifier_mode"], "merchant_brand_rules_v2")

    def test_merchant_brand_precedes_receipt_item_description(self):
        result = classify_text("INDOMARET", "nasi ayam, susu, roti dan air mineral")
        self.assertEqual(result["suggested_category"], "Belanja")
        self.assertEqual(result["classifier_mode"], "merchant_brand_rules_v2")
        self.assertGreaterEqual(result["category_confidence"], 0.95)


if __name__ == "__main__":
    unittest.main()
