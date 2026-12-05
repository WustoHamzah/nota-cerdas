"""Tes integrasi API dan unit test layanan NotaCerdas dengan database sementara."""
import os
import tempfile
from datetime import date, timedelta
from io import BytesIO
from pathlib import Path

from PIL import Image

TMP = Path(tempfile.mkdtemp(prefix="notacerdas_api_test_"))
os.environ["DATABASE_URL"] = f"sqlite:///{(TMP / 'test.db').as_posix()}"
os.environ["JWT_SECRET_KEY"] = "test-secret-notacerdas-0123456789"
os.environ["CORS_ORIGINS"] = "*"

from fastapi.testclient import TestClient  # noqa: E402
from app.main import app  # noqa: E402
from app.services.classifier import classify_text, normalize_text  # noqa: E402
from app.services.receipt_ocr import _extract_total, _parse_amount  # noqa: E402


def main() -> None:
    checks: list[str] = []
    with TestClient(app) as client:
        assert client.get("/health").status_code == 200
        assert client.get("/api/transactions").status_code == 401
        checks.append("health + security configuration + protected endpoints")

        registration = client.post(
            "/api/auth/register",
            json={"name": "Pengguna Uji", "email": "uji@notacerdas-example.com", "password": "password123"},
        )
        assert registration.status_code == 201, registration.text
        token = registration.json()["access_token"]
        headers = {"Authorization": f"Bearer {token}"}
        checks.append("register + JWT")

        # Rate limit sederhana per kombinasi IP dan email.
        for _ in range(10):
            failed_login = client.post(
                "/api/auth/login",
                json={"email": "bruteforce@notacerdas-example.com", "password": "wrong-password"},
            )
            assert failed_login.status_code == 401
        limited_login = client.post(
            "/api/auth/login",
            json={"email": "bruteforce@notacerdas-example.com", "password": "wrong-password"},
        )
        assert limited_login.status_code == 429
        checks.append("login attempt throttling")

        assert client.get("/api/auth/me", headers=headers).status_code == 200
        categories = client.get("/api/categories", headers=headers).json()
        assert len(categories) >= 9
        checks.append("profile + categories")

        category_id = categories[0]["id"]
        payload = {
            "category_id": category_id,
            "merchant_name": "Warteg Uji",
            "description": "Nasi ayam",
            "purchased_at": date.today().isoformat(),
            "total_rupiah": 25000,
            "source": "manual",
            "client_id": "test-local-transaction-001",
        }
        created = client.post("/api/transactions", json=payload, headers=headers)
        assert created.status_code == 201, created.text
        transaction_id = created.json()["id"]
        duplicate = client.post("/api/transactions", json=payload, headers=headers)
        assert duplicate.status_code == 201 and duplicate.json()["id"] == transaction_id
        checks.append("create + idempotency")

        listing = client.get("/api/transactions", headers=headers)
        assert listing.status_code == 200 and len(listing.json()) == 1
        page = client.get("/api/transactions?limit=1&offset=0", headers=headers)
        assert page.status_code == 200 and len(page.json()) == 1
        updated = client.put(
            f"/api/transactions/{transaction_id}",
            json={**payload, "total_rupiah": 30000},
            headers=headers,
        )
        assert updated.status_code == 200 and updated.json()["total_rupiah"] == 30000
        dashboard = client.get(
            f"/api/dashboard?month={date.today().strftime('%Y-%m')}", headers=headers
        )
        assert dashboard.status_code == 200 and dashboard.json()["total_pengeluaran"] == 30000
        checks.append("list + pagination + update + dashboard")

        future_payload = {**payload, "client_id": "future-date-test-001", "purchased_at": (date.today() + timedelta(days=1)).isoformat()}
        assert client.post("/api/transactions", json=future_payload, headers=headers).status_code == 422
        long_payload = {**payload, "client_id": "long-description-001", "description": "x" * 5001}
        assert client.post("/api/transactions", json=long_payload, headers=headers).status_code == 422
        checks.append("validation: future date + description length")

        classified = client.post(
            "/api/classify-text",
            json={"merchant_name": "Warteg", "description": "nasi ayam"},
            headers=headers,
        )
        assert classified.status_code == 200
        assert classified.json()["suggested_category"] == "Makanan & Minuman"
        checks.append("Multinomial Naive Bayes API classifier")

        deleted = client.delete(f"/api/transactions/{transaction_id}", headers=headers)
        assert deleted.status_code == 200
        assert client.get("/api/transactions", headers=headers).json() == []
        checks.append("delete transaction")

        image_buffer = BytesIO()
        Image.new("RGB", (320, 480), "white").save(image_buffer, format="PNG")
        scan = client.post(
            "/api/scan-receipt",
            headers=headers,
            files={"file": ("receipt-test.png", image_buffer.getvalue(), "image/png")},
        )
        assert scan.status_code == 200, scan.text
        assert scan.json()["needs_review"] is True
        assert scan.json()["total_consistent"] is False
        assert "ocr_confidence" in scan.json()
        assert "ocr_variant" in scan.json()
        invalid_scan = client.post(
            "/api/scan-receipt",
            headers=headers,
            files={"file": ("receipt.txt", b"not an image", "text/plain")},
        )
        assert invalid_scan.status_code == 415
        checks.append("receipt scan endpoint + invalid file validation")

        # Hybrid YOLO endpoint must clearly report fallback when trained weights are absent.
        detect_image = BytesIO()
        Image.new("RGB", (320, 480), "white").save(detect_image, format="PNG")
        detected = client.post(
            "/api/scan-receipt/detect",
            headers=headers,
            files={"file": ("receipt-detect.png", detect_image.getvalue(), "image/png")},
        )
        assert detected.status_code == 200, detected.text
        assert detected.json()["detector_mode"] in {
            "not_configured_full_image", "no_receipt_detected_full_image",
            "yolo_error_full_image", "invalid_detection_full_image",
        }
        assert "crop_image_base64" in detected.json()
        checks.append("YOLO crop endpoint + explicit no-model fallback")

        # Digital PDF: selectable text is returned and a compact preview is rendered.
        import fitz
        pdf_doc = fitz.open()
        pdf_page = pdf_doc.new_page(width=300, height=500)
        pdf_page.insert_textbox(
            fitz.Rect(20, 20, 280, 160),
            "TOKO UJI NOTA\nTOTAL 25000\nTERIMA KASIH",
            fontsize=12,
        )
        pdf_bytes = pdf_doc.tobytes()
        pdf_doc.close()
        rendered_pdf = client.post(
            "/api/scan-receipt/render-pdf",
            headers=headers,
            files={"file": ("receipt.pdf", pdf_bytes, "application/pdf")},
        )
        assert rendered_pdf.status_code == 200, rendered_pdf.text
        assert rendered_pdf.json()["is_text_pdf"] is True
        assert "TOTAL 25000" in rendered_pdf.json()["raw_text"]
        assert rendered_pdf.json()["image_base64"]
        checks.append("PDF selectable text + image preview")

        other = client.post(
            "/api/auth/register",
            json={"name": "Akun Lain", "email": "lain@notacerdas-example.com", "password": "password123"},
        )
        other_headers = {"Authorization": f"Bearer {other.json()['access_token']}"}
        assert client.get("/api/transactions", headers=other_headers).json() == []
        checks.append("user data isolation")

    # Pengujian parser nominal dan label total tanpa membutuhkan binary Tesseract.
    assert _parse_amount("45.500,00") == 45500
    assert _parse_amount("1.234.567,00") == 1234567
    assert _extract_total("SUBTOTAL 30.000\nTOTAL 25.500\nTUNAI 50.000\nKEMBALI 24.500") == 25500
    assert _extract_total("TOTAL\n25.500\nTUNAI\n50.000") == 25500
    assert _extract_total("SUBTOTAL 25.500\nTUNAI 50.000") == 0
    assert _extract_total("TOTAL BAYAR 25.500 TUNAI 50.000") == 25500
    checks.append("OCR amount parser: total, subtotal, cash, change, decimal")

    # Regresi substring classifier dari laporan audit.
    assert classify_text("Internasional", "")["suggested_category"] == "Lainnya"
    assert classify_text("Fotokopi", "")["suggested_category"] == "Lainnya"
    assert classify_text("Tolak Angin", "obat masuk angin")["suggested_category"] == "Kesehatan"
    assert classify_text("Hair Salon", "potong rambut")["suggested_category"] == "Lainnya"
    assert classify_text("Business", "")["suggested_category"] == "Lainnya"
    assert classify_text("Aqua", "air mineral")["suggested_category"] == "Makanan & Minuman"
    assert classify_text("Uniqlo", "kaos")["suggested_category"] == "Belanja"
    assert classify_text("Steam", "game komputer")["suggested_category"] == "Hiburan"
    assert classify_text("SPP", "sekolah bulanan")["suggested_category"] == "Pendidikan"
    assert classify_text("Gas LPG", "isi ulang")["suggested_category"] == "Rumah Tangga"
    assert classify_text("Gramedia", "alat tulis")["suggested_category"] == "Belanja"
    assert classify_text("Indomaret", "nasi ayam, susu, roti")["suggested_category"] == "Belanja"
    assert classify_text("McDonald's", "alat tulis kuliah")["suggested_category"] == "Makanan & Minuman"
    assert classify_text("Grab", "perjalanan mobil")["suggested_category"] == "Transportasi"
    assert classify_text("GrabFood", "nasi goreng")["suggested_category"] == "Makanan & Minuman"
    assert classify_text("Ruparupa", "rak penyimpanan")["suggested_category"] == "Belanja"
    assert classify_text("Ace Hardware", "obeng dan lampu")["suggested_category"] == "Belanja"
    assert normalize_text("McDonald’s Café & Roti") == "mcdonalds cafe and roti"
    checks.append("merchant-first classifier + normalization + brand regressions")

    print(f"LULUS: {len(checks)} kelompok pemeriksaan")
    for check in checks:
        print(f"[OK] {check}")


if __name__ == "__main__":
    main()
