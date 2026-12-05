# YOLO runtime model

Tempatkan model ONNX hasil training notebook di folder ini dengan nama:

`receipt_detector.onnx`

Model tidak disertakan karena notebook yang diunggah belum menghasilkan bobot YOLO.
Sampai model tersedia, backend akan memberi status `not_configured_full_image` dan aplikasi tetap memakai OCR gambar penuh sebagai fallback.

Model yang direkomendasikan untuk laptop rendah spesifikasi: YOLO11n, input 512, export ONNX dengan NMS.

Setelah menyalin model, restart backend agar cache model dimuat ulang. Endpoint health menunjukkan `yolo_weights_present`; inference pertama memuat model dan setelah itu backend menggunakan cache satu model.
