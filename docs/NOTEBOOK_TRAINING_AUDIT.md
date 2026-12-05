# Audit notebook training NotaCerdas

Notebook yang diperiksa: `NotaCerdas_Hybrid_NaiveBayes_YOLO_Training_Lengkap_OCR_Invoice (1).ipynb`.

## Hasil yang benar-benar tercatat pada output notebook

- Folder Google Drive `Latihan EDA/OCR Invoice` berisi 8 file, 0 gambar, 1 CSV, 0 `data.yaml`, dan 0 ZIP dataset YOLO.
- CSV yang terpilih adalah `transaksi_indonesia.csv` dengan 160 baris.
- Hanya ada 4 kelas pada CSV: Belanja, Lainnya, Makanan & Minuman, dan Transportasi (40 baris per kelas).
- Lima kategori aplikasi belum ada: Kesehatan, Tagihan & Utilitas, Hiburan, Pendidikan, dan Rumah Tangga.
- Grouped holdout menghasilkan 124 data training dan 36 data test.
- Output notebook asli mencatat `alpha=0.1` dan grouped CV macro-F1 1.0 pada empat kelas yang tersedia. Salinan notebook yang diperbaiki memakai scorer sembilan label; ketika dijalankan ulang, kelas yang tidak ada dihitung sebagai F1 nol.
- Notebook mencatat test accuracy 1.0 pada 36 sampel. Komposisi test: Makanan & Minuman 12, Transportasi 6, Belanja 10, Lainnya 8. Lima kategori lain memiliki support 0.
- `f1_score` awal dihitung hanya atas kelas yang muncul di test sehingga mencatat macro-F1 1.0. `classification_report` dengan sembilan label menunjukkan macro average 0.4444 karena lima kelas tidak memiliki sampel. Jadi angka macro-F1 1.0 sebelumnya tidak mewakili sembilan kategori NotaCerdas.
- Notebook berjalan pada PyTorch CPU (`CUDA tersedia: False`) dan mengatur YOLO11s, 150 epoch, image size 640. Training YOLO dilewati karena dataset gambar/anotasi tidak tersedia.
- Notebook tidak menghasilkan `best.pt`, evaluasi YOLO tidak tersedia, dan demo crop YOLO tidak dijalankan.
- Notebook menghasilkan JSON kandidat empat kelas sebesar 53.15 KB. File tersebut tidak boleh menggantikan model aplikasi sembilan kelas.

## Perbaikan pada salinan notebook terintegrasi

File `ml/notebooks/NotaCerdas_Hybrid_LowSpec_Integrated.ipynb` adalah salinan kerja yang sudah diperbaiki. Notebook asli juga disimpan di folder yang sama.

Perubahan:

1. Default training YOLO diturunkan ke YOLO11n, image size 512, batch 4, 80 epoch maksimum, patience 20, dan workers 2.
2. Training YOLO dilewati secara default jika GPU tidak tersedia. Training dilakukan di Colab GPU; laptop rendah spesifikasi tidak menjalankan training YOLO secara default.
3. Grid search Naive Bayes menggunakan `n_jobs=1` untuk mengurangi konsumsi memori.
4. Macro F1 dihitung dengan label sembilan kategori yang diwajibkan aplikasi.
5. Model NB hanya diekspor ke `assets/models/expense_nb_model.json` jika seluruh sembilan kategori ada. Jika belum lengkap, JSON disimpan sebagai kandidat dan tidak menimpa model aplikasi.
6. YOLO `best.pt` diekspor ke ONNX dan ditempatkan pada `backend/models/receipt_detector.onnx` untuk runtime ONNX CPU.
7. Output eksekusi lama dihapus agar metrik lama tidak disangka hasil dari kode yang telah diperbaiki.

## Data yang masih dibutuhkan

- Dataset gambar nota dengan bounding box YOLO, kelas tunggal `receipt`, dan split train/val/test.
- Data transaksi berlabel yang mencakup kesembilan kategori, dengan banyak merchant berbeda per kategori.
- Test set OCR berisi transkripsi ground truth jika ingin menghitung CER/WER.

Jangan menyatakan YOLO aktif atau mengklaim akurasi produksi sebelum model dan evaluasi independen tersedia.
