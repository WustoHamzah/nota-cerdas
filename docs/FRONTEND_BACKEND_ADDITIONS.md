# Penambahan NotaCerdas 1.5.0 tanpa mengubah UI

## Frontend Flutter

Tidak ada perubahan pada layout, warna, navigasi, komponen visual, atau susunan halaman. Widget scan yang sudah ada dipertahankan identik; tombol kamera dan file tetap di posisi yang sama.

Perubahan fungsional di balik UI:

1. Tombol kamera tetap membuka kamera Android.
2. Tombol `Pilih Gambar` yang sudah ada menerima JPG/JPEG/PNG/WEBP dan PDF satu halaman. Tidak ada tombol PDF baru.
3. Saat online, Flutter meminta crop area nota dari endpoint YOLO Python.
4. Google ML Kit membaca crop pada perangkat. Saat offline atau YOLO tidak tersedia, ML Kit membaca gambar penuh.
5. Multinomial Naive Bayes lokal tetap memberi saran kategori.
6. PDF digital menggunakan teks hasil ekstraksi; PDF scan menggunakan preview halaman yang dirender backend lalu diproses melalui YOLO/ML Kit.
7. Hasil scan dan metadata deteksi diteruskan ke editor transaksi yang sudah ada.
8. Android/iOS/macOS menyimpan transaksi, kategori, scan_details, dan file scan ke SQLite. Data SharedPreferences lama dimigrasikan saat pertama kali dibaca.

## Backend Python FastAPI

1. `POST /api/scan-receipt/detect`: YOLO ONNX Runtime CPU, crop JPEG base64, confidence, bbox, detector mode.
2. `POST /api/scan-receipt/render-pdf`: ekstraksi teks PDF digital dan render preview PDF scan, tepat satu halaman.
3. `POST /api/scan-receipt`: pipeline Tesseract server tetap tersedia sebagai fallback.
4. Health endpoint menampilkan ketersediaan bobot dan status runtime YOLO.
5. Backend dijalankan satu worker dengan thread CPU dibatasi dua.
6. Training Ultralytics/PyTorch dipisah dari dependency runtime.

## Fitur distribusi

- CI GitHub Actions menjalankan test backend, analyze/test Flutter, build APK debug.
- Workflow release manual menghasilkan AAB bertanda tangan dari GitHub Secrets.

## Batasan

- Bobot YOLO ONNX belum ada. Endpoint dan runtime sudah disiapkan, tetapi inferensi YOLO nyata menunggu dataset beranotasi dan hasil training.
- PDF satu halaman; dokumen multi-halaman belum didukung.
- Build APK belum dijalankan di lingkungan penyusunan karena Flutter SDK tidak tersedia.
- Dua halaman Notion belum diverifikasi karena koneksi Notion belum tersedia.
