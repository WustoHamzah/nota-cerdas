# NotaCerdas 1.5.0 — Hybrid AI, Flutter + FastAPI

NotaCerdas adalah aplikasi pencatatan pengeluaran dari input manual dan pemindaian nota. UI Flutter dari proyek sumber dipertahankan; pembaruan versi ini berfokus pada alur pemrosesan, penyimpanan, integrasi AI, dan build/distribusi.

## Fitur yang tersedia

- Landing page, registrasi, login, sesi JWT.
- Dashboard, riwayat, filter transaksi, laporan kategori.
- Input manual, edit, hapus, dan antrean sinkronisasi offline.
- Kamera Android dan pemilihan file gambar.
- Pemilihan PDF satu halaman melalui kontrol file yang sudah ada, tanpa menambah atau mengubah layout UI.
- YOLO pada Python FastAPI untuk deteksi dan crop area nota ketika backend dan bobot ONNX tersedia.
- Google ML Kit OCR lokal di Android; crop YOLO digunakan saat server tersedia, full-image OCR menjadi fallback offline.
- Tesseract server menjadi fallback untuk Windows/Web dan OCR lokal yang belum berhasil.
- Multinomial Naive Bayes lokal pada Flutter dan backend Python dengan JSON model yang sama.
- Review dan koreksi pengguna sebelum transaksi disimpan.
- SQLite lokal Android/iOS/macOS untuk transaksi, kategori, dan metadata scan; migrasi otomatis dari cache SharedPreferences lama. Web/Windows menggunakan SharedPreferences fallback.
- Sinkronisasi ke SQLite backend ketika jaringan tersedia.
- CI GitHub Actions untuk backend test, Flutter analyze/test, dan APK debug.

## UI dipertahankan

Widget layout halaman utama, dashboard, scan, riwayat, laporan, profil, login, dan registrasi tidak dirancang ulang. Perubahan frontend pada versi ini berupa logika pemilihan file, pemrosesan scan, penyimpanan lokal, dan komunikasi API. Tombol file yang sudah ada menerima gambar atau PDF; tidak ada tombol/halaman baru yang mengubah susunan UI.

## Arsitektur hybrid

```text
Flutter Android
  ├─ Camera / file picker (image + one-page PDF)
  ├─ Python API call: YOLO detect + crop (online only)
  ├─ Google ML Kit OCR (on-device)
  ├─ Receipt parser (merchant/date/total)
  ├─ Multinomial Naive Bayes JSON (on-device)
  ├─ Review and correction
  ├─ SQLite local store + scan_details
  └─ SyncService → FastAPI

FastAPI Python
  ├─ Auth, JWT, transaction CRUD, dashboard, sync
  ├─ YOLO ONNX Runtime CPU → receipt crop
  ├─ Tesseract OCR fallback
  ├─ Multinomial Naive Bayes classifier
  └─ SQLite server database
```

## Status model AI yang sebenarnya

### Naive Bayes

Model yang saat ini dipasang pada aplikasi adalah model sembilan kategori dari ZIP sumber kedua. Model ini dipertahankan agar tidak tertimpa kandidat notebook yang belum lengkap.

Notebook yang baru diunggah mencatat dataset CSV 160 baris dengan hanya empat kategori. Walaupun accuracy test yang tercatat 100%, lima kategori aplikasi tidak memiliki sampel. Macro F1 yang dihitung ulang dengan seluruh sembilan label adalah 0.4444 menurut classification report notebook. Karena itu JSON kandidat empat kelas tidak digunakan untuk menggantikan model aplikasi.

### YOLO

Backend sudah memiliki endpoint `POST /api/scan-receipt/detect`, adapter ONNX Runtime CPU, dan fallback eksplisit. Namun, notebook yang diunggah tidak menemukan gambar, `data.yaml`, atau ZIP dataset YOLO. Training YOLO dilewati, `best.pt` tidak dihasilkan, dan tidak ada `receipt_detector.onnx` dalam paket ini.

Agar YOLO aktif, siapkan dataset gambar nota beranotasi, jalankan notebook terintegrasi di Google Colab GPU, lalu salin `backend/models/receipt_detector.onnx` dari hasil export. Tanpa file tersebut, aplikasi tetap berfungsi dengan full-image OCR dan tidak mengklaim YOLO telah digunakan.

## Jalankan di Windows

Persyaratan: Python 3.11+, Flutter stable, Android SDK jika build Android.

1. Ekstrak ZIP.
2. Jalankan `backend/run_windows.bat`.
3. Jalankan `run_android_phone.bat` untuk HP Android pada Wi-Fi yang sama, atau `run_android_emulator.bat` untuk emulator.
4. Jalankan `flutter pub get` setelah dependency berubah.
5. API docs tersedia di `http://127.0.0.1:8000/docs`.

Untuk OCR Windows/Web, Tesseract perlu dipasang. OCR Android menggunakan ML Kit dan tidak membutuhkan Tesseract pada HP.

## Training model

Notebook:

- `ml/notebooks/NotaCerdas_Hybrid_LowSpec_Integrated.ipynb`: salinan yang diperbaiki untuk low-spec dan export ONNX.
- `ml/notebooks/NotaCerdas_Hybrid_Training_Original.ipynb`: notebook asli dari pengguna.

Jalankan training YOLO di Colab GPU, bukan laptop rendah spesifikasi. Default model adalah YOLO11n, imgsz 512, batch 4, workers 2. Training otomatis dilewati jika GPU tidak tersedia. Notebook hanya mengizinkan model NB menggantikan model aplikasi bila kesembilan kategori telah tersedia.

## CI/CD GitHub Actions

- `.github/workflows/ci.yml`: backend tests, Flutter analyze/test, build debug APK, upload artifact.
- `.github/workflows/release-android.yml`: manual build signed AAB menggunakan GitHub Secrets.
- Panduan: `docs/CI_CD_GITHUB_ACTIONS.md`.

CI build tidak otomatis meng-host backend. Backend harus dideploy terpisah dengan HTTPS; atur `API_BASE_URL` sesuai alamat server.

## Low-spec setup

Lihat `docs/LOW_SPEC_SETUP.md`. Backend berjalan satu worker dengan batas thread CPU 2. Training YOLO dipisahkan dari runtime aplikasi. Gradle Android dibatasi 1.5 GB heap dan dua worker.

## Fitur tambahan versi ini

**Frontend (tanpa perubahan layout):** pemilih file mendukung PDF satu halaman, YOLO crop → ML Kit OCR, fallback offline, penyimpanan scan image lokal, SQLite transaction store, dan metadata scan.

**Backend:** endpoint deteksi YOLO/crop, endpoint render/ekstrak PDF, ONNX Runtime CPU, health status model, batas ukuran file, satu halaman PDF, dan satu worker untuk laptop rendah spesifikasi.

## Batasan yang belum selesai

- Bobot YOLO ONNX belum tersedia karena dataset YOLO beranotasi belum ada.
- PDF dibatasi satu halaman per file.
- Akurasi OCR belum dapat diklaim tanpa ground truth dan pengukuran CER/WER.
- Kualitas Naive Bayes perlu diuji pada data transaksi nyata yang mencakup sembilan kategori dan merchant yang tidak muncul pada training.
- BLoC dan Clean Architecture penuh belum dimigrasikan; UI/state management lama tetap dipertahankan untuk menghindari redesign dan regresi tampilan.
- Materi Notion yang ditautkan pengguna belum dapat dibaca karena koneksi Notion belum tersedia pada sesi ini. Lihat `docs/NOTION_MATERIALS_PENDING.md`.

## Keamanan

`.env`, database runtime, keystore, dan kredensial tidak disertakan. Untuk produksi, gunakan HTTPS, batasi CORS, simpan secret di environment, dan siapkan backup database. Jangan commit `backend/.env`, `android/key.properties`, atau keystore.
