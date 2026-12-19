# Shorebird Code Push (Opt-In)

Shorebird memungkinkan pengiriman update kode Dart (*Over-The-Air patch*) langsung ke perangkat pengguna tanpa menunggu review ulang Play Store / App Store.

Di boilerplate ini, Shorebird bersifat **opt-in (nonaktif secara default)**. Aplikasi turunan yang tidak memakai Shorebird tidak perlu memasang Shorebird CLI atau membuat file `shorebird.yaml` — `make apk`, `make build`, `make ipa`, serta CI tetap berjalan normal.

---

## Prasyarat

1. Install [Shorebird CLI](https://docs.shorebird.dev/) dan login:
   ```bash
   shorebird login
   ```
2. Pastikan file konfigurasi dasar (`pubspec.yaml`, `.env`, dan keystore untuk rilis) sudah disiapkan. Lihat [Development-and-Build.md](Development-and-Build.md).
3. Pastikan Application ID aplikasi turunan sudah diganti terlebih dahulu (`dart run tool/change_app_id.dart ...`).

---

## Aktivasi di Aplikasi Turunan

### 1. Inisialisasi Shorebird

Jalankan di root proyek aplikasi turunan:

```bash
shorebird init
```

Perintah ini akan:
- Mendaftarkan aplikasi baru di Shorebird Console dan membuat `shorebird.yaml` berisi `app_id` unik.
- Menambahkan `- shorebird.yaml` ke bagian `flutter.assets` pada `pubspec.yaml`.

> Alternatif manual (jika `app_id` sudah dibuat sebelumnya di Shorebird Console):
> 1. Salin `shorebird.yaml.example` menjadi `shorebird.yaml`, lalu isi `app_id`.
> 2. Uncomment baris `# - shorebird.yaml` di bagian `flutter.assets` pada `pubspec.yaml`.

### 2. Commit `shorebird.yaml` di Repo Aplikasi Turunan

Di repo **boilerplate**, `shorebird.yaml` masuk ke `.gitignore` agar `app_id` uji coba tidak terpakai oleh aplikasi turunan.

Pada repo **aplikasi turunan** yang memakai Shorebird, hapus baris `shorebird.yaml` dari `.gitignore` lalu commit `shorebird.yaml` ke Git agar seluruh tim dan CI memakai `app_id` yang sama (`app_id` bukan rahasia dan memang direkomendasikan Shorebird untuk masuk version control).

---

## Alur Release & Patch

Gunakan target `Makefile` (yang membungkus perintah Shorebird melalui `tool/build_release.dart`) agar kredensial demo `USERNAME_DEFAULT` / `PASSWORD_DEFAULT` di `.env` otomatis dibersihkan sementara sebelum build dan dikembalikan setelahnya.

### Release Baru (Upload ke Store)

Rilis awal yang akan menerima OTA patch **wajib** di-build melalui `shorebird release` (bukan `flutter build`):

```bash
# Android (otomatis menaikkan build number lalu build AAB via Shorebird)
make shorebird-release-android

# iOS (memakai version+build number saat ini; jalankan `dart run tool/add_version.dart` dulu bila rilis iOS terpisah)
make shorebird-release-ios
```

Argumen tambahan dapat diteruskan lewat `SHOREBIRD_ARGS`, misalnya:

```bash
make shorebird-release-android SHOREBIRD_ARGS="--artifact apk"
```

### Patch OTA (Update Kode Dart)

Untuk mengirim perbaikan kode Dart ke rilis yang sudah terpasang di pengguna:

```bash
# Android
make shorebird-patch-android

# iOS
make shorebird-patch-ios
```

Jika ingin menargetkan versi rilis tertentu:

```bash
make shorebird-patch-android SHOREBIRD_ARGS="--release-version=3.8.0+51"
```

> **Penting:** Jangan menaikkan `version` / build number (`tool/add_version.dart`) saat membuat patch. Shorebird patch harus menargetkan versi `release` yang sama.

---

## Cara Kerja Auto-Update & Custom UI

- Secara default di `shorebird.yaml`, `auto_update` aktif (`true`). Aplikasi otomatis memeriksa dan mengunduh patch di background saat dibuka, lalu menerapkannya pada restart berikutnya — **tidak membutuhkan package tambahan maupun kode Dart khusus**.
- Jika aplikasi turunan ingin menampilkan dialog/prompt update manual:
  1. Uncomment `auto_update: false` di `shorebird.yaml`.
  2. Tambahkan package [`shorebird_code_push`](https://pub.dev/packages/shorebird_code_push) di `pubspec.yaml` aplikasi turunan.

---

## Batasan Shorebird Patch

Patch OTA hanya berlaku untuk perubahan **kode Dart** (dan aset Flutter yang didukung). Anda **harus membuat release baru** ke Play Store / App Store bila ada perubahan:
- Kode native Android (`android/`) atau iOS (`ios/`)
- Penambahan/update plugin yang mengandung kode native
- Perubahan permission di `AndroidManifest.xml` atau `Info.plist`
- Upgrade versi Flutter engine
