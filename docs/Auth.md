# Authentication Documentation

Complete documentation for the OSA authentication system.

> **📚 Related Documents:**
> - **[README.md](../README.md)** - Main project documentation
> - **[API.md](./API.md)** - Network layer documentation
> - **[SuperApp-Architecture.md](./SuperApp-Architecture.md)** - Architecture overview

---

## Table of Contents

1. [Overview](#overview)
2. [Auth Provider Selection](#auth-provider-selection)
3. [API Configuration](#api-configuration)
4. [Login](#login)
5. [Register](#register)
6. [Logout](#logout)
7. [Refresh Token](#refresh-token)
8. [Google Sign-In](#google-sign-in)
9. [Password Reset](#password-reset)
10. [Testing](#testing)
11. [Client Implementation](#client-implementation)

---

## Overview

OSA supports multiple authentication providers through an abstraction layer:

```
BaseAuthService (Interface)
    ├── CustomApiAuthProvider (REST API)
    └── FirebaseAuthProvider (Firebase Auth + Google OAuth)
```

### Features

| Feature | Custom API | Firebase |
|---------|------------|----------|
| Email/Password Login | ✅ | ✅ |
| Email/Password Register | ✅ | ✅ |
| Google Sign-In | ✅ | ✅ |
| Persistent Session | ✅ | ✅ |
| Token Refresh | ✅ Otomatis via `TokenRefreshService` | Automatic |
| Password Reset | ✅ | ✅ |
| Email Verification | ⏳ TODO | ✅ |

---

## Auth Provider Selection

Configure the auth provider in `.env` file:

```env
# Auth Provider: 'customApi' (= 'simpleJwtLogin', default), 'carik', 'firebase', or 'odoo'
AUTH_PROVIDER="customApi"
```

Provider dipilih developer saat build; tidak ada pilihan di UI. Pemetaan id → kelas ada di
registry `lib/core/auth/auth_providers.dart`:

| `AUTH_PROVIDER` | Kelas | Backend |
|---|---|---|
| `customApi` (baku), `simpleJwtLogin` | `CustomApiAuthProvider` | WordPress + plugin Simple JWT Login, atau API kustom berformat serupa |
| `carik` | `CarikAuthProvider` | Backend Carik (dashboard boilerplate), lihat [Carik Provider](#carik-provider) |
| `firebase` | `FirebaseAuthProvider` | Firebase Auth (mock) |
| `odoo` | `OdooAuthProvider` | Server Odoo 19/20 (sesi web), lihat [Odoo Provider](#odoo-provider) |

> **Penting:** id dicocokkan persis (camelCase). Id yang tidak dikenal jatuh ke `customApi`
> dengan peringatan di log debug.

Provider baru cukup didaftarkan sebelum `runApp`, tanpa mengubah layar login maupun modul:

```dart
AuthProviders.register('myBackend', () => MyBackendAuthProvider());
```

Setiap provider mengimplementasikan `BaseAuthService`, termasuk `accessToken` (token Bearer
untuk API) dan `refreshAccessToken()`. Modul yang memanggil
`TokenRefreshService.instance.refreshToken()` otomatis memakai cara refresh provider aktif bila
provider mendaftarkannya lewat `TokenRefreshService.instance.setRefreshHandler(...)`.
`TokenRefreshService` hanya ada **satu instance** (implementasi di `package:module_interface`,
di-export ulang oleh `lib/core/auth/token_refresh_service.dart`), jadi modul dan aplikasi utama
berbagi handler refresh dan auto-logout yang sama.

Modul yang menyimpan data milik user memantau `sessionUserIdProvider` (module_interface) agar
datanya dimuat ulang saat user berganti — lihat [Modular.md](./Modular.md#q-bagaimana-modul-tahu-user-berganti).

### Custom API Provider

Use this when you have your own backend REST API:

```env
AUTH_PROVIDER="customApi"
API_BASE_URL=https://api.yourdomain.com/
```

### Firebase Provider

Use this for Firebase Authentication:

```env
AUTH_PROVIDER=firebase
```

> **Note:** Firebase requires additional setup:
> - Add `google-services.json` for Android
> - Add `GoogleService-Info.plist` for iOS
> - Enable Firebase packages in `pubspec.yaml`

### Carik Provider

Untuk backend [Carik](https://github.com/luridarmawan/dashboard-ai-boilerplate-ssr) (API `/v1`):

```env
AUTH_PROVIDER="carik"
CARIK_API_BASE_URL="https://app.example.com"   # origin, tanpa /v1
GOOGLE_CLIENT_ID="xxxx.apps.googleusercontent.com"  # client id web, sama dengan di server
```

Endpoint yang dipakai (tetap, tidak perlu `AUTH_*_URL`):

| Aksi | Endpoint | Catatan |
|---|---|---|
| Login | `POST /v1/auth/token` `{ email, password, device }` | Token Bearer di body, bukan cookie |
| Login Google | `POST /v1/auth/token/google` `{ idToken, device }` | ID token dari `google_sign_in`; audiens = client id web atau "Client id Google aplikasi" di server |
| Refresh | `POST /v1/auth/token/refresh` + `Authorization: Bearer` | Token boleh sudah kedaluwarsa, selama masih di jendela refresh; memperpanjang token yang **sama** |
| Logout | `DELETE /v1/auth/token` + Bearer | Mencabut token di server |
| Registrasi | `POST /v1/auth/register` lalu login | Mengikuti pengaturan pendaftaran mandiri di server |
| Lupa sandi | `POST /v1/auth/reset-password/request` | Email berisi tautan ke halaman web |
| Ganti sandi | `PUT /v1/users/profile/password` + Bearer | `{ currentPassword, newPassword }` |
| Ubah profil | `PUT /v1/users/profile/me` + Bearer | `{ name, avatarUrl }` |

Hal yang perlu diketahui:

- **CSRF.** Rute masuk, registrasi, dan lupa sandi tidak membawa Bearer, jadi tetap dilindungi
  CSRF. Provider mengambil token dari `GET /v1/auth/csrf-token` lalu mengirimnya sebagai cookie
  `crk_csrf` dan header `x-csrf-token`, bersama `Origin` = `CARIK_API_BASE_URL`. Rute ber-Bearer
  bebas CSRF.
- **Umur token** diatur di server (Pengaturan → Keamanan): baku berlaku 60 menit, jendela refresh
  2160 menit (36 jam) setelah kedaluwarsa. Di luar jendela server menjawab `401 token_expired`;
  provider lalu logout otomatis dan membuka layar login.
- **2FA.** Akun dengan 2FA aktif menerima tantangan (`mfaRequired`); layar kode 2FA belum ada,
  jadi provider menolak dengan pesan yang jelas. Endpoint langkah keduanya sudah tersedia:
  `POST /v1/auth/token/mfa { challenge, code }`.
- **Perangkat.** `device` (nama aplikasi, versi, platform) tampil di Profil → Token API di web,
  tempat user bisa mencabut token tiap perangkat.
- Verifikasi email dikirim server saat registrasi; kirim ulang dari aplikasi belum tersedia.

### Odoo Provider

Untuk aplikasi yang datanya ada di server Odoo. Didukung: **Odoo 19 dan 20**.

```env
AUTH_PROVIDER="odoo"
ODOO_BASE_URL="https://erpindonesia.com"   # origin, tanpa path
ODOO_DB="nama_database"                    # boleh kosong bila server hanya punya satu database
ODOO_VERSION="auto"                        # 19 / 20 / auto (mengikuti versi server)
ENABLE_GOOGLE_LOGIN=false
```

Bila `ODOO_BASE_URL` kosong, origin dari `AUTH_LOGIN_URL` yang dipakai. `AUTH_*_URL` lain tidak
dipakai. Tidak perlu modul tambahan di server.

Endpoint yang dipakai (JSON-RPC bawaan web client Odoo):

| Aksi | Endpoint | Catatan |
|---|---|---|
| Versi server | `POST /web/webclient/version_info` | Hanya bila `ODOO_VERSION=auto` |
| Daftar database | `POST /web/database/list` | Hanya bila `ODOO_DB` kosong |
| Login | `POST /web/session/authenticate` `{ db, login, password }` | Membalas cookie `session_id` |
| Cek sesi | `POST /web/session/get_session_info` | Dipakai `refreshAccessToken()` |
| Logout | `POST /web/session/destroy` | |
| Ganti sandi | `POST /web/session/change_password` | |
| Ubah nama | `write` pada `res.users` | Lewat `call_kw` |
| Data model | `POST /web/dataset/call_kw/<model>/<method>` | Lewat `OdooClient` |

Hal yang perlu diketahui:

- **Sesi cookie, bukan Bearer.** `accessToken` berisi nilai cookie `session_id`. Odoo memutar id
  sesi secara berkala; `OdooClient` menangkap `Set-Cookie` di setiap respons dan menyimpannya.
  `AUTH_USE_COOKIE` tidak berpengaruh: cookie dikelola `OdooClient` sendiri.
- **Tidak ada refresh token.** Sesi diperpanjang server selama dipakai. Saat Odoo menjawab
  "Session Expired", aplikasi logout otomatis dan membuka layar login.
- **Login boleh username.** Form login menerima `admin`, tidak hanya email.
- **Belum didukung** (Odoo standar hanya menyediakannya sebagai halaman web): login Google,
  pendaftaran, lupa sandi, dan akun dengan 2FA/TOTP. Semuanya ditolak dengan pesan yang jelas.
- **Foto profil** tidak tampil: `/web/image` butuh cookie sesi. Modul bisa memuat gambar dengan
  `Image.network(odoo.imageUrl('res.partner', id), headers: odoo.authHeaders)`.
- **JWT.** Odoo standar tidak menerbitkan JWT. `OdooSession` sudah punya skema `bearer`
  (`OdooClient.adoptSession`) untuk API key atau JWT dari modul server, tetapi alur login JWT
  bergantung pada modul yang dipasang di server.
- **Server lokal.** `127.0.0.1` di HP menunjuk ke HP itu sendiri. Emulator Android:
  `http://10.0.2.2:8069`; HP fisik: IP LAN komputer, atau `adb reverse tcp:8069 tcp:8069`.
  HTTP polos sudah diizinkan di Android; iOS perlu pengecualian ATS di `Info.plist`.
- **Build web** terkendala CORS dan cookie lintas-origin karena Odoo tidak mengirim header CORS.

#### Memakai data Odoo dari modul

`OdooClient` ada di `package:module_interface`, jadi modul tidak mengurus sesi sendiri:

```dart
import 'package:module_interface/module_interface.dart';

final odoo = OdooClient.instance;

final partners = await odoo.searchRead(
  'res.partner',
  domain: [['is_company', '=', true]],
  fields: ['name', 'email'],
  limit: 20,
  order: 'name asc',
);
final id = await odoo.create('res.partner', {'name': 'Budi'});
await odoo.write('res.partner', [id], {'phone': '0812'});
await odoo.unlink('res.partner', [id]);

// Method model apa pun, atau rute JSON-RPC modul kustom:
await odoo.callKw('sale.order', 'action_confirm', args: [[orderId]]);
await odoo.rpc('/my_module/endpoint', {'key': 'value'});
```

Tersedia: `searchRead`, `read`, `searchCount`, `create`, `write`, `unlink`, `callKw`, `rpc`.
Kesalahan server dilempar sebagai `OdooException` (`isAccessError`, `isValidation`,
`isSessionExpired`); gangguan jaringan sebagai `DioException`.

#### Menambah versi Odoo

Perbedaan antar versi (path endpoint, bentuk payload) dikumpulkan di `OdooApi`. Versi baru cukup
meng-extend versi terdekat dan didaftarkan sebelum `runApp`:

```dart
class Odoo21Api extends Odoo20Api {
  const Odoo21Api();
  @override
  int get major => 21;
  // timpa path/payload yang berubah
}

OdooVersions.register(const Odoo21Api());
```

Versi server yang belum punya adapter memakai adapter terdekat di bawahnya, dengan peringatan di
log debug.

---

## API Configuration

### Base URL and Endpoints

All API endpoints are configured through `.env` file:

```env
# Base URL
API_BASE_URL=https://api.yourdomain.com/
API_BASE_URL_DEVELOPMENT=https://dev-api.yourdomain.com/

# Auth Endpoints (Full URLs)
AUTH_LOGIN_URL=https://api.yourdomain.com/o/auth/login/
AUTH_LOGIN_CONTENT_TYPE="application/json"

AUTH_TOKEN_REFRESH_URL=https://api.yourdomain.com/o/auth/token/
AUTH_TOKEN_REFRESH_METHOD="POST"
AUTH_LOGOUT_URL=https://api.yourdomain.com/o/auth/logout/
AUTH_REGISTER_URL=https://api.yourdomain.com/o/auth/register/
AUTH_FORGOT_PASSWORD_URL=https://api.yourdomain.com/o/auth/forgot-password/
AUTH_RESET_PASSWORD_URL=https://api.yourdomain.com/o/auth/reset-password/
AUTH_VERIFY_TOKEN_URL=https://api.yourdomain.com/o/auth/verify-token/
```

> **Note:** All auth endpoints use full URLs. Adjust according to your backend structure.

### Opsi Auth Tambahan

Variabel berikut ikut memengaruhi perilaku autentikasi:

| Variabel | Default | Keterangan |
|----------|---------|------------|
| `AUTH_LOGIN_WITH_USERNAME_AND_PASSWORD_ENABLE` | `false` | Tampilkan form login email/password |
| `AUTH_USERNAME_FIELD_NAME` | `username` | **Nama field** username pada payload login. OSA memakai `email` |
| `AUTH_PASSWORD_FIELD_NAME` | `password` | Nama field password pada payload login & ganti password |
| `AUTH_TOKEN_NAME` | `token` | Nama field token yang dikirim saat verifikasi Google ID Token |
| `AUTH_KEY` | *(kosong)* | Dikirim sebagai header **`AUTH_CODE`** pada register, forgot & reset password |
| `AUTH_AUTO_CREATE_USER` | `false` | Buat user otomatis bila belum ada saat login Google |
| `AUTH_USE_COOKIE` | `false` | Cookie-based auth — lihat peringatan di [API.md](./API.md#-cookie-management-opsional) |
| `AUTH_TOKEN_REFRESH_METHOD` | `POST` | Metode HTTP untuk refresh token |

---

## Login

Endpoint for login using username/email and password.

### Endpoint

Login uses the URL directly from the `AUTH_LOGIN_URL` configuration in the `.env` file:

```
POST {AUTH_LOGIN_URL}
```


### Request

#### Headers

Content-Type is configured via `AUTH_LOGIN_CONTENT_TYPE` in the `.env` file.

| Header | Value | Description |
|--------|-------|-------------|
| Content-Type | Configurable | `application/json` (default) or `application/x-www-form-urlencoded` |

**Supported Content Types:**

| Content-Type | Format Data |
|--------------|-------------|
| `application/json` | JSON body (default) |
| `application/x-www-form-urlencoded` | Form URL encoded |

#### Payload

> **Nama field dapat dikonfigurasi.** Kunci pada payload diambil dari
> `AUTH_USERNAME_FIELD_NAME` dan `AUTH_PASSWORD_FIELD_NAME`
> (`custom_api_provider.dart:284`). Contoh di bawah memakai default `username`/`password`;
> OSA sendiri memakai `email`/`password`.

**JSON Format** (`application/json`):
```json
{
    "username": "admin@yourdomain.com",
    "password": "admin123"
}
```

**Form URL Encoded** (`application/x-www-form-urlencoded`):
```
username=admin%40yourdomain.com&password=admin123
```

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| username | string | Yes | User's email or username |
| password | string | Yes | User's password (min. 6 characters) |

### Response

#### Success Response (code: 0 or 200)
```json
{
    "code": 0,
    "id": "user_id",
    "first_name": "John",
    "last_name": "Doe",
    "email": "admin@yourdomain.com",
    "phone": "",
    "avatar": "https://picsum.photos/200/200?random=10",
    "token": "access_token_here",
    "elapsed_time": 0
}
```

| Field | Type | Description |
|-------|------|-------------|
| code | int | Status code (0 = success, non-zero = error) |
| id | string | User ID |
| first_name | string | User's first name |
| last_name | string | User's last name |
| email | string | User's email |
| phone | string | Phone number (optional) |
| avatar | string | Profile photo URL |
| token | string | Access token for subsequent API calls |
| elapsed_time | int | Request processing time (ms) |

> **Alternative Response Structures:**
> The app also supports these response structures:
> - `{ user: {...}, token: "..." }`
> - `{ data: { user: {...}, token: "..." } }`

#### Error Response

The application supports various error response formats:

**Format 1: With `message` field**
```json
{
    "code": 400,
    "message": "Invalid email format",
    "elapsed_time": 0
}
```

**Format 2: With `msg` field**
```json
{
    "code": 404,
    "msg": "Invalid password or username not exists.",
    "attempt": 1
}
```

**Supported Error Fields:**

The application will look for error messages from the following fields (in priority order):

| Priority | Field Name | Example |
|----------|------------|--------|
| 1 | `message` | `{"message": "Invalid email"}` |
| 2 | `msg` | `{"msg": "Invalid password"}` |
| 3 | `error` | `{"error": "Unauthorized"}` |
| 4 | `detail` | `{"detail": "Not found"}` |

**Error Code Reference:**

| HTTP Status | code | message/msg |
|-------------|------|-------------|
| 200 | 404 | Invalid password or username not exists |
| 401 | - | Unauthorized |
| 500 | - | Internal Server Error |

---

## Register

Endpoint for user registration.

### Endpoint
```
POST {AUTH_REGISTER_URL}
```

### Request

#### Headers
| Header | Value |
|--------|-------|
| Content-Type | application/json |

#### Payload
```json
{
    "email": "user@example.com",
    "password": "password123",
    "name": "John Doe"
}
```

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| email | string | Yes | User's email |
| password | string | Yes | Password (min. 6 characters) |
| name | string | No | User's display name |

### Response

#### Success Response
```json
{
    "code": 0,
    "id": "new_user_id",
    "email": "user@example.com",
    "token": "access_token_here",
    "message": "Registration successful"
}
```

---

## Logout

Endpoint for user logout.

### Endpoint
```
POST {AUTH_LOGOUT_URL}
```

### Request

#### Headers
| Header | Value |
|--------|-------|
| Content-Type | application/json |
| Authorization | Bearer {token} |

### Response

#### Success Response
```json
{
    "code": 0,
    "message": "Logout successful"
}
```

---

## Refresh Token

Endpoint to refresh access token.

Ditangani oleh `TokenRefreshService` (`lib/core/auth/token_refresh_service.dart`) —
singleton dengan mutex agar tidak ada refresh paralel, plus auto-logout bila token sudah
terlalu lama untuk di-refresh.

### Endpoint
```
{AUTH_TOKEN_REFRESH_METHOD} {AUTH_TOKEN_REFRESH_URL}
```

URL boleh memuat placeholder **`{JWT}`**, yang diganti dengan token aktif sebelum request
dikirim (`token_refresh_service.dart:84`). Pola inilah yang dipakai OSA:

```env
AUTH_TOKEN_REFRESH_URL="https://app.ihasa.id/?rest_route=/jwt-login/v1/auth/refresh&JWT={JWT}"
AUTH_TOKEN_REFRESH_METHOD="POST"
```

> **Catatan:** token dikirim melalui URL, **bukan** melalui body `{"refresh_token": "..."}`.

### Response

#### Success Response
```json
{
    "code": 0,
    "jwt": "new_jwt_here"
}
```

---

## Google Sign-In

Authentication using Google OAuth. The app sends Google ID Token to backend for verification.

### Endpoint
```
POST {AUTH_GOOGLE_VERIFICATION_URL}
```

### Request

#### Headers
| Header | Value |
|--------|-------|
| Content-Type | application/json |

#### Payload
```json
{
    "token": "google_id_token_here"
}
```

### Response

#### Success Response
```json
{
    "user": {
        "id": "user_id",
        "email": "user@gmail.com",
        "name": "User Name",
        "picture": "https://lh3.googleusercontent.com/...",
        "email_verified": true
    }
}
```

### Google Login Configuration

To enable Google Sign-In, add the following to `.env`:

```env
# Enable Google Login
ENABLE_GOOGLE_LOGIN=true

# Google OAuth Client ID
# Get from Google Cloud Console: https://console.cloud.google.com/
# Use the Web Client ID (not Android Client ID)
GOOGLE_CLIENT_ID=your_google_client_id

# Endpoint for backend to verify Google ID Token
AUTH_GOOGLE_VERIFICATION_URL=https://api.yourdomain.com/v1/auth/google/verify
```

### Steps to Get Google Client ID

1. Open [Google Cloud Console](https://console.cloud.google.com/)
2. Create a new project or select an existing one
3. Enable **Google Sign-In API** in APIs & Services menu
4. Open **Credentials** → Create Credentials → **OAuth Client ID**
5. Select **Web application** as Application type
6. Copy the **Client ID** and add to `GOOGLE_CLIENT_ID` in `.env`

> **Important:** Use the **Web Client ID**, not Android Client ID. Web Client ID is required for backend token verification.

---

## Password Reset

### Forgot Password

#### Endpoint
```
POST {AUTH_FORGOT_PASSWORD_URL}
```

#### Payload
```json
{
    "email": "user@example.com"
}
```

#### Response
```json
{
    "code": 0,
    "message": "Password reset email sent"
}
```

### Reset Password

#### Endpoint
```
POST {AUTH_RESET_PASSWORD_URL}
```

#### Payload
```json
{
    "token": "reset_token_from_email",
    "new_password": "new_password_here"
}
```

---

## Testing

### Manual Login Testing with cURL

**Login Request:**
```bash
curl -X POST https://api.yourdomain.com/v1/auth/login/ \
  -H "Content-Type: application/json" \
  -d '{"username":"admin@yourdomain.com","password":"admin123"}'
```

**Logout Request:**
```bash
curl -X POST https://api.yourdomain.com/v1/auth/logout/ \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer YOUR_TOKEN_HERE"
```

**Refresh Token Request** (token dikirim lewat URL, sesuai placeholder `{JWT}`):
```bash
curl -X POST "https://app.ihasa.id/?rest_route=/jwt-login/v1/auth/refresh&JWT=YOUR_JWT" \
  -H "Content-Type: application/json"
```

### Demo Credentials

For testing, you can configure default credentials in `.env`:

```env
USERNAME_DEFAULT=admin@yourdomain.com
PASSWORD_DEFAULT=admin123
```

These values only prefill the login form in debug/profile builds. In release builds
`AppInfo.usernameDefault` / `AppInfo.passwordDefault` always return an empty string.

Because `.env` is bundled as an asset, build store releases through `make build`
(or `dart run tool/build_release.dart appbundle --release`). The script removes every
`USERNAME_DEFAULT` / `PASSWORD_DEFAULT` line, commented ones included, from `.env`
before `flutter build` and restores the file afterwards, so the credentials never
ship inside the APK/AAB.

---

## Client Implementation

### Files

| File | Description |
|------|-------------|
| `lib/core/auth/auth_interface.dart` | BaseAuthService abstract class + AuthUser model |
| `lib/core/auth/auth_providers.dart` | Registry `AUTH_PROVIDER` → provider |
| `lib/core/auth/odoo_auth_provider.dart` | Auth provider Odoo |
| `packages/module_interface/lib/src/odoo/` | `OdooClient`, adapter versi (`OdooApi`), `OdooSession`, `OdooException` |
| `lib/core/auth/custom_api_provider.dart` | Custom API / Simple JWT Login implementation |
| `lib/core/auth/carik_auth_provider.dart` | Backend Carik (token Bearer `/v1/auth/token`) |
| `lib/core/auth/firebase_provider.dart` | Firebase Auth implementation |
| `lib/core/auth/token_refresh_service.dart` | Singleton refresh JWT + auto-logout; bisa memakai refresh milik provider |

### AuthUser Model

```dart
class AuthUser {
  final String uid;
  final String? email;
  final String? displayName;
  final String? photoUrl;
  final bool isEmailVerified;
  final bool isGoogleLogin;
}
```

### BaseAuthService Methods

```dart
abstract class BaseAuthService {
  Stream<AuthUser?> get authStateChanges;
  AuthUser? get currentUser;
  String? get accessToken;              // token Bearer untuk API
  Future<String?> refreshAccessToken(); // token yang berlaku, atau null bila gagal

  Future<AuthResult> signInWithEmailAndPassword({...});
  Future<AuthResult> createUserWithEmailAndPassword({...});
  Future<AuthResult> signInWithGoogle();
  Future<void> signOut();
  Future<AuthResult> sendEmailVerification();
  Future<AuthResult> sendPasswordResetEmail(String email);
  Future<AuthResult> updateProfile({...});
  void dispose();
}
```

### Feature Status

| Feature | Status |
|---------|--------|
| ✅ Login with Email/Password | Implemented |
| ✅ Login with Google | Implemented |
| ✅ Register with Email/Password | Implemented |
| ✅ Persistent login (session saved) | Implemented |
| ✅ Logout with clear session | Implemented |
| ✅ Update Profile | Implemented |
| ✅ Refresh Token (+ auto-logout) | Implemented — `token_refresh_service.dart` |
| ⏳ Email Verification | In Progress |

---

## See Also

- **[API.md](./API.md)** - Network layer with Dio + Retrofit
- **[README.md](../README.md)** - Main project documentation
- **[SuperApp-Architecture.md](./SuperApp-Architecture.md)** - Architecture overview

---

*Updated: 28 Agustus 2026*
*Version: 2.2.0*
