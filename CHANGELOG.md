# Changelog

Semua perubahan penting pada **Super App Boilerplate** dicatat di berkas ini.

## [Unreleased]

### Security
- Memindahkan penyimpanan JWT dan cookie sesi Odoo ke `flutter_secure_storage` melalui `SecureSessionStore` di `packages/module_interface` (dengan migrasi otomatis sekali pakai dari `SharedPreferences` lama).
- Menghapus/meredact log sensitif (password, JWT, `AUTH_CODE`, header auth, dan raw payload) di `CustomApiAuthProvider` dan `TokenRefreshService` serta membatasi log debug ke `kDebugMode`.
- Mengganti generator password auto-register Google OAuth ke `Random.secure()`.
- Menghapus `MANAGE_EXTERNAL_STORAGE` dan placeholder `com.google.android.gms.client_id` dari `AndroidManifest.xml` utama, serta memindahkan `android:usesCleartextTraffic="true"` khusus ke manifest debug.
- Menambahkan global auth guard (`resolveAppRedirect`) di `GoRouter` untuk melindungi seluruh rute privat dan modul, serta mengubah `debugLogDiagnostics: kDebugMode`.

### Fixed
- Memperbaiki alur HTTP 401 pada `ApiClient` dan `AuthInterceptor`, menyambungkan `apiClientProvider` ke `authServiceProvider` dan `TokenRefreshService.expireSession()`.
- Menyambungkan `ModuleRegistry.allProviderOverrides` ke `ProviderScope`, men-dispatch `notifyUserLogin()` / `notifyUserLogout()` dari `AuthStateNotifier`, dan melewati inisialisasi modul yang gagal `validate()`.
- Menyamakan key storage user (`app_saved_user`), menghapus duplikasi `isLoggedInProvider`, dan membatalkan `StreamSubscription` pada `AuthStateNotifier.dispose()`.
- Mengimplementasikan `CustomApiAuthProvider.createUserWithEmailAndPassword` terhadap `AUTH_REGISTER_URL` dan memblokir operasi mock `FirebaseAuthProvider` pada release build.
- Memperbaiki generator `X-Request-ID` pada `CommonHeadersInterceptor` agar memakai `Random.secure()`.
- Memperbaiki `test/widget_test.dart` agar lolos penuh tanpa bergantung pada jaringan luar.

### Changed
- Memisahkan logika WordPress / Simple JWT Login dari `CustomApiAuthProvider` ke `WordPressJwtHelper` dan `SimpleJwtLoginAuthProvider`.
- Menambahkan `systemNavBarHeight(context)` pada seluruh screen yang sebelumnya belum terlindungi dari system navigation bar.
- Mengganti teks hardcoded pada `LoginScreen` ke `AppLocalizations`.
- Menambahkan GitHub Actions CI (`.github/workflows/ci.yml`) dan unit test untuk router redirect, `ApiClient`/`AuthInterceptor`, `ModuleRegistry`, `SecureSessionStore`, auth provider guards, serta `RemoteConfigService`.
- Membersihkan sisa referensi proyek turunan di `main.dart`, `docs/adr/README.md`, dan `.env.example`.

## [3.8.0]
- Menambahkan dukungan autentikasi dan konektor Odoo 19/20 (`OdooAuthProvider`, `OdooClient`, modul `odoo_connect`, `odoo_contacts`, dan generic `odoo_viewer`).
- Memperbaiki keep-rules R8/ProGuard untuk JNI `shared_preferences_android` pada release build.
- Memperbaiki flag `AUTH_USE_COOKIE=true` untuk mengaktifkan cookie interceptor.

## [3.7.4]
- Menambahkan custom refresh token URL dan menyatukan `TokenRefreshService` di `packages/module_interface`.

## [3.7.0]
- Implementasi sistem modul eksternal (`modules.yaml` dan `tool/sync_modules.dart`).

## [3.6.0]
- Konfigurasi durasi, gradien, transisi halus, dan background kustom untuk splash screen.

## [3.5.0]
- Dukungan custom quick actions dari modul.
