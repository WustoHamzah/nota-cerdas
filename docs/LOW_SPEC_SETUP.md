# NotaCerdas pada laptop spesifikasi rendah

## Prinsip

- Jangan melatih YOLO pada laptop kerja harian. Gunakan Google Colab GPU untuk training.
- Backend runtime menggunakan ONNX Runtime CPU dengan 1 worker dan batas thread 2.
- YOLO memakai input default 512 piksel; gambar upload dibatasi 8 MB dan di-resize sebelum inferensi.
- OCR Android menggunakan Google ML Kit lokal. Jika server tidak aktif, gambar tetap bisa dibaca tanpa YOLO.
- PDF dibatasi satu halaman per file untuk menekan penggunaan RAM.
- Android Gradle memakai heap 1.5 GB, maksimal dua worker, dan Kotlin compiler in-process.
- CI GitHub Actions menjalankan analyze/test/build di runner cloud, bukan laptop pengguna.

## Windows

1. Instal Python 3.11 atau lebih baru dan Flutter stable.
2. Jalankan `backend/run_windows.bat` untuk menyiapkan virtual environment dan backend.
3. Jalankan `run_android_phone.bat` untuk menemukan IP LAN laptop dan menjalankan aplikasi pada HP yang berada di Wi-Fi yang sama.
4. Jalankan `flutter pub get` setelah memperbarui dependency.
5. Jangan memasang `requirements-yolo-training.txt` pada backend runtime. Itu hanya untuk Colab/training.

## Batasan

ONNX Runtime tidak akan mengaktifkan YOLO tanpa `backend/models/receipt_detector.onnx`. Tanpa bobot itu, backend secara eksplisit memakai full-image fallback. Model Naive Bayes tetap berjalan lokal dari JSON sembilan kelas yang saat ini ada di `assets/models/expense_nb_model.json`.
