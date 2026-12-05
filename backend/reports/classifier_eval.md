# Evaluasi Klasifikasi NotaCerdas

- Tanggal evaluasi: 2026-11-29
- Sumber: `backend/data/expense_independent_test.csv`
- Jumlah sampel: 225
- Jenis data: **sintetis**, dibuat terpisah dari data latih; bukan transaksi nyata.
- Data ini tidak boleh dipakai untuk mengklaim akurasi produksi atau generalisasi ke seluruh merchant.
- Akurasi pada set sintetis: **94.22%** (212/225).
- Macro F1 pada set sintetis: **0.9416**.

## Metrik per kategori

| Kategori | Sampel | Precision | Recall | F1 |
|---|---:|---:|---:|---:|
| Makanan & Minuman | 25 | 1.000 | 0.880 | 0.936 |
| Transportasi | 25 | 1.000 | 0.760 | 0.864 |
| Belanja | 25 | 0.833 | 1.000 | 0.909 |
| Kesehatan | 25 | 0.962 | 1.000 | 0.980 |
| Tagihan & Utilitas | 25 | 0.923 | 0.960 | 0.941 |
| Hiburan | 25 | 1.000 | 1.000 | 1.000 |
| Pendidikan | 25 | 0.889 | 0.960 | 0.923 |
| Rumah Tangga | 25 | 1.000 | 0.960 | 0.980 |
| Lainnya | 25 | 0.923 | 0.960 | 0.941 |

## Confusion matrix

Baris = kategori sebenarnya; kolom = prediksi.

| Aktual / Prediksi | Makanan & Minuman | Transportasi | Belanja | Kesehatan | Tagihan & Utilitas | Hiburan | Pendidikan | Rumah Tangga | Lainnya |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Makanan & Minuman | 22 | 0 | 3 | 0 | 0 | 0 | 0 | 0 | 0 |
| Transportasi | 0 | 19 | 1 | 1 | 0 | 0 | 3 | 0 | 1 |
| Belanja | 0 | 0 | 25 | 0 | 0 | 0 | 0 | 0 | 0 |
| Kesehatan | 0 | 0 | 0 | 25 | 0 | 0 | 0 | 0 | 0 |
| Tagihan & Utilitas | 0 | 0 | 0 | 0 | 24 | 0 | 0 | 0 | 1 |
| Hiburan | 0 | 0 | 0 | 0 | 0 | 25 | 0 | 0 | 0 |
| Pendidikan | 0 | 0 | 1 | 0 | 0 | 0 | 24 | 0 | 0 |
| Rumah Tangga | 0 | 0 | 0 | 0 | 1 | 0 | 0 | 24 | 0 |
| Lainnya | 0 | 0 | 0 | 0 | 1 | 0 | 0 | 0 | 24 |

## Batas interpretasi

Set uji ini berisi 225 contoh sintetis (25 per kategori) yang tidak digunakan dalam pelatihan. Walaupun dipisahkan dari data latih, distribusinya tetap disusun oleh pengembang dan belum mewakili variasi struk, merchant, kesalahan OCR, maupun perilaku belanja nyata. Kriteria evaluasi produksi baru dapat dinyatakan terpenuhi setelah tersedia minimal 200 transaksi nyata yang dianotasi independen dan tidak digunakan untuk melatih model.

Aturan merek dijalankan pada nama merchant sebelum Naive Bayes. Nama toko yang dikenal karena itu dapat menghasilkan prediksi deterministik dan tidak mengukur kemampuan generalisasi NB.
