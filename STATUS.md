# Status NotaCerdas 1.5.0

## Tujuan patch

Mempertahankan UI Flutter yang ada sambil mengintegrasikan alur hybrid YOLO Python + OCR ML Kit lokal + Multinomial Naive Bayes lokal, pemindaian PDF, SQLite lokal, dan CI/CD Android.

## Perubahan yang masuk paket

- Backend FastAPI: endpoint YOLO detect/crop, PDF render/text extraction, ONNX Runtime CPU, health status model.
- Flutter: file picker menerima image/PDF lewat kontrol yang sama, kamera tetap memakai kamera, ML Kit membaca crop YOLO atau gambar penuh ketika offline. Widget scan visual identik dengan sumber; tidak ada perubahan layout/style.
- Local persistence: SQLite Android/iOS/macOS untuk transactions, scan_details, categories, metadata, dan migrasi dari SharedPreferences lama. Windows/Web memakai SharedPreferences fallback.
- Scan image: salinan lokal disimpan pada folder aplikasi; metadata deteksi dan OCR ikut transaksi.
- Low-spec: satu worker FastAPI, thread CPU 2, ONNX CPU, Gradle heap 1.5 GB, dua worker Gradle.
- GitHub Actions: CI test/analyze/build debug APK dan workflow release AAB bertanda tangan.
- Notebook: salinan low-spec memperbaiki macro F1 sembilan label, guard model NB sembilan kategori, training YOLO GPU-only default, dan export ONNX.

## Hasil verifikasi yang dijalankan pada lingkungan ini

- Python compileall: lulus.
- Backend unit tests: 11/11 lulus.
- Backend API integration: 15 kelompok pemeriksaan lulus.
- ONNX detector: diuji dengan fake ONNX session untuk memverifikasi parsing output dan crop; belum diuji dengan model terlatih nyata.
- PDF: endpoint diuji dengan PDF digital satu halaman; hasil teks dan preview JPEG tersedia.

## Belum dapat diverifikasi

- Flutter `pub get`, `flutter analyze`, `flutter test`, dan build APK karena Flutter SDK tidak tersedia di lingkungan penyusunan.
- Model YOLO ONNX nyata belum tersedia.
- Pemindaian kamera/galeri/PDF pada perangkat Android nyata belum diuji.
- Notion pages belum dapat dibaca karena koneksi Notion belum tersedia pada sesi ini.

## Status model training dari notebook pengguna

Notebook output menemukan 0 gambar, 0 `data.yaml`, dan 0 ZIP dataset YOLO. CSV NB berisi 160 baris dan empat kategori saja. Karena lima kategori belum ada, JSON hasil notebook tidak menggantikan model aplikasi sembilan kategori yang sudah ada.
