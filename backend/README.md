# NotaCerdas FastAPI Backend 1.5.0

Backend REST API untuk autentikasi, transaksi, dashboard, sinkronisasi offline, deteksi area nota dengan YOLO ONNX, OCR Tesseract fallback, dan Multinomial Naive Bayes.

## Menjalankan di Windows

Dari root proyek, jalankan `backend/run_windows.bat`. Script menyiapkan virtual environment Python, `.env`, secret JWT lokal, dependency, batas thread CPU, dan menjalankan satu worker FastAPI tanpa auto-reload agar lebih hemat RAM.

- Swagger: `http://127.0.0.1:8000/docs`
- Health: `http://127.0.0.1:8000/health`

## Endpoint penting

| Method | Endpoint | Fungsi |
|---|---|---|
| POST | `/api/auth/register` | Registrasi akun |
| POST | `/api/auth/login` | Login dan JWT |
| GET | `/api/auth/me` | Profil pengguna |
| GET | `/api/categories` | Daftar kategori |
| GET | `/api/dashboard?month=YYYY-MM` | Ringkasan pengeluaran |
| GET/POST | `/api/transactions` | Daftar/tambah transaksi |
| PUT/DELETE | `/api/transactions/{id}` | Ubah/hapus transaksi |
| POST | `/api/classify-text` | Klasifikasi teks |
| POST | `/api/scan-receipt/detect` | YOLO ONNX deteksi dan crop area nota |
| POST | `/api/scan-receipt/render-pdf` | Ekstrak teks PDF atau render satu halaman ke JPEG |
| POST | `/api/scan-receipt` | Pipeline YOLO (jika tersedia) + Tesseract OCR |

Endpoint selain register, login, root, dan health memerlukan `Authorization: Bearer <token>`.

## YOLO ONNX

Letakkan model terlatih di `backend/models/receipt_detector.onnx`. Runtime memakai ONNX Runtime CPU, satu worker, dan batas thread 2. Jika model tidak tersedia atau inferensi gagal, backend mengembalikan mode fallback secara eksplisit. Jangan menyebut YOLO aktif jika `detector_mode` bukan `yolo_receipt_crop`.

Model belum disertakan karena notebook training yang diunggah tidak menemukan gambar dan anotasi YOLO. Lihat `ml/notebooks/NotaCerdas_Hybrid_LowSpec_Integrated.ipynb`.

## PDF

PDF dibatasi maksimal 8 MB dan tepat satu halaman. PDF digital diekstrak teksnya dan tetap dirender menjadi gambar preview. PDF hasil scan dirender menjadi JPEG untuk YOLO/ML Kit. Batas satu halaman disengaja untuk menjaga penggunaan memori.

## Database dan keamanan

Database server SQLite berada di `backend/notacerdas.db`. Tabel dan sembilan kategori default dibuat saat startup. Password di-hash dengan Argon2; transaksi dibatasi berdasarkan pengguna dari JWT. `.env`, database runtime, dan secret tidak boleh di-commit.

## Tests

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
.\.venv\Scripts\python.exe test_api.py
```

Training stack Ultralytics/PyTorch dipisah dari backend runtime. Jangan memasang `requirements-yolo-training.txt` pada backend server low-spec hanya untuk menjalankan model ONNX.
