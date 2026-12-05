# CI/CD Flutter dengan GitHub Actions

## CI otomatis

Workflow `.github/workflows/ci.yml` berjalan saat push/pull request ke `main` atau `master`, dan dapat dijalankan manual. Pipeline:

1. Setup Python 3.11.
2. Install backend requirements.
3. Compile backend dan jalankan unit/API tests.
4. Setup Flutter stable.
5. `flutter pub get`, `flutter analyze`, dan `flutter test`.
6. Build APK debug.
7. Upload artifact `notacerdas-debug-apk`.

## Build release

Workflow `.github/workflows/release-android.yml` berjalan manual dari tab Actions. Tambahkan GitHub Actions Secrets berikut:

- `ANDROID_KEYSTORE_BASE64`: isi file keystore yang dikonversi ke Base64.
- `KEYSTORE_PASSWORD`: password keystore.
- `KEY_PASSWORD`: password key.
- `KEY_ALIAS`: alias key.
- `API_BASE_URL`: alamat backend HTTPS yang dapat diakses perangkat.

Workflow menghasilkan Android App Bundle bertanda tangan. Jangan memasukkan keystore atau password ke repository.

## Distribusi

1. Push kode ke GitHub.
2. Buka tab Actions dan periksa workflow CI.
3. Unduh `notacerdas-debug-apk` untuk uji internal.
4. Untuk release, siapkan Secrets lalu jalankan workflow `NotaCerdas Android Release`.
5. Unduh `notacerdas-release-aab` dan distribusikan melalui kanal yang sesuai.

CI build belum berarti backend sudah di-host. Backend harus dideploy terpisah dan `API_BASE_URL` harus menunjuk ke server yang aktif menggunakan HTTPS.
