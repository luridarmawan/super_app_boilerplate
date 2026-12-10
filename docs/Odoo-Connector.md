# Odoo Connector

Panduan membangun aplikasi di atas server Odoo: login dengan akun Odoo, lalu membaca dan menulis
data Odoo dari modul.

> **📚 Dokumen terkait:**
> - **[Auth.md](./Auth.md)** - Sistem autentikasi dan daftar auth provider
> - **[Modular.md](./Modular.md)** - Cara membuat modul

Versi Odoo yang didukung: **19 dan 20**. Tidak perlu modul tambahan di server.

---

## Daftar Isi

1. [Konfigurasi](#konfigurasi)
2. [Server pilihan user](#server-pilihan-user)
3. [Cara kerja login](#cara-kerja-login)
4. [Memakai data Odoo dari modul](#memakai-data-odoo-dari-modul)
5. [Modul terpasang dan hak akses](#modul-terpasang-dan-hak-akses)
6. [Modul Odoo Connect](#modul-odoo-connect)
7. [Modul contoh: Odoo Contacts](#modul-contoh-odoo-contacts)
8. [Gambar dan foto profil](#gambar-dan-foto-profil)
9. [Versi Odoo](#versi-odoo)
10. [Batasan saat ini](#batasan-saat-ini)
11. [Pengujian ke server lokal](#pengujian-ke-server-lokal)
12. [Pemecahan masalah](#pemecahan-masalah)
13. [Berkas terkait](#berkas-terkait)

---

## Konfigurasi

```env
AUTH_PROVIDER="odoo"
ODOO_BASE_URL="https://erpindonesia.com"   # origin server, tanpa path
ODOO_DB="nama_database"
ODOO_VERSION="auto"                        # 19 / 20 / auto
ENABLE_GOOGLE_LOGIN=false
```

| Variabel | Baku | Keterangan |
|---|---|---|
| `ODOO_BASE_URL` | *(kosong)* | Origin server Odoo. Nama domain tanpa `http://`/`https://` otomatis memakai `https://`. Bila kosong, origin dari `AUTH_LOGIN_URL` yang dipakai |
| `ODOO_DB` | *(kosong)* | Nama database. Wajib di kebanyakan server, lihat di bawah |
| `ODOO_VERSION` | `auto` | `19`, `20`, atau `auto` untuk mengikuti versi server |
| `ODOO_CUSTOM_SERVER_ENABLE` | `false` | User mengisi URL server dan database di layar login, lihat [Server pilihan user](#server-pilihan-user) |

`AUTH_*_URL` lain tidak dipakai oleh provider ini.

### Nama database

Odoo mewajibkan nama database saat login, karena satu server bisa melayani banyak database. Bila
`ODOO_DB` kosong, aplikasi mencoba mengambilnya dari `/web/database/list` dan memakainya hanya
bila server punya tepat satu database. Server produksi umumnya menyembunyikan daftar itu
(`list_db = False`), jadi `ODOO_DB` perlu diisi.

Cara mengetahui nama database:

- **Mode developer di web Odoo**: tampil di menu user kanan atas, dalam kurung setelah nama user.
- **Odoo Online (`*.odoo.com`)**: biasanya sama dengan subdomainnya.
- **Server sendiri**: `db_name` / `dbfilter` di `odoo.conf`.

---

## Server pilihan user

Dengan `ODOO_CUSTOM_SERVER_ENABLE=true`, satu aplikasi bisa dipakai untuk server Odoo mana pun
tanpa build ulang. Di layar login, di bawah field password, muncul dua field tambahan:

| Field | Keterangan |
|---|---|
| **Odoo URL** | Alamat server. Tanpa `https://` pun diterima (`erp.example.com`) |
| **Database** | Nama database di server itu |

Perilakunya:

- **Nilai awal** kedua field adalah `ODOO_BASE_URL` dan `ODOO_DB` (boleh kosong).
- **Selalu diingat.** Isi kedua field disimpan di perangkat setiap kali dipakai login, dan terisi
  kembali saat aplikasi dibuka lagi maupun setelah logout.
- **Pemeriksaan server.** Setelah URL diisi, aplikasi menanyakan versi dan daftar database ke
  server. Bila berhasil, versi tampil di bawah field ("Odoo 19.0"). Server dengan satu database
  terisi otomatis; beberapa database bisa dipilih dari menu di field Database; bila server
  menyembunyikan daftarnya, nama database diketik manual.
- **Versi selalu mengikuti server.** `ODOO_VERSION` tidak dipakai di mode ini.
- **Hanya `https://` di build release.** `http://` hanya diterima di build debug/profile untuk
  pengujian lokal, karena sandi akan terkirim tanpa enkripsi.
- **Satu server dalam satu waktu.** Berganti server berarti logout lebih dulu.
- **Lupa sandi** membuka halaman reset milik server yang sedang diisi di field URL.

Untuk modul: aplikasi generik tidak bisa mengasumsikan aplikasi Odoo apa yang terpasang di server
user. Model dari modul `base` (`res.partner`, `res.users`, ...) selalu ada; untuk yang lain,
periksa dulu, lihat [Modul terpasang dan hak akses](#modul-terpasang-dan-hak-akses):

```dart
final hasSales = await odoo.hasModule('sale') && await odoo.can('sale.order', 'read');
```

Dari kode, server aktif bisa dibaca dan diganti lewat `OdooClient`:

```dart
final odoo = OdooClient.instance;
odoo.baseUrl;   // server yang sedang dipakai
odoo.database;

final info = await odoo.probeServer('erp.example.com');   // versi + daftar database
await odoo.useServer(baseUrl: 'erp.example.com', database: 'erp');   // hanya saat belum login
```

---

## Cara kerja login

Provider `odoo` (`OdooAuthProvider`) memakai sesi web Odoo, sama seperti browser.

| Aksi | Endpoint | Catatan |
|---|---|---|
| Versi server | `POST /web/webclient/version_info` | Hanya bila `ODOO_VERSION=auto` |
| Daftar database | `POST /web/database/list` | Hanya bila `ODOO_DB` kosong |
| Login | `POST /web/session/authenticate` `{ db, login, password }` | Membalas cookie `session_id` |
| Cek sesi | `POST /web/session/get_session_info` | Dipakai `refreshAccessToken()` |
| Logout | `POST /web/session/destroy` | |
| Ganti sandi | `POST /web/session/change_password` | |
| Ubah nama profil | `write` pada `res.users` | Lewat `call_kw` |
| Lupa sandi | `GET /web/reset_password` | Dibuka di webview dalam aplikasi |
| Data model | `POST /web/dataset/call_kw/<model>/<method>` | Lewat `OdooClient` |

Hal yang perlu diketahui:

- **Sesi cookie, bukan Bearer.** `accessToken` berisi nilai cookie `session_id`. Odoo dapat
  mengganti id sesi lewat `Set-Cookie`; `OdooClient` menangkapnya di setiap respons dan
  menyimpannya. `AUTH_USE_COOKIE` tidak berpengaruh: cookie dikelola `OdooClient` sendiri.
- **Tidak ada refresh token.** Sesi diperpanjang server selama dipakai. Saat Odoo menjawab
  "Session Expired", aplikasi logout otomatis dan membuka layar login.
- **Login boleh username.** Form login menerima `admin`, tidak hanya email.
- **Sesi bertahan** saat aplikasi ditutup dan dibuka lagi (disimpan di `SharedPreferences`).

---

## Memakai data Odoo dari modul

`OdooClient` ada di `package:module_interface`, jadi modul (internal maupun eksternal) tidak
mengurus login atau sesi sendiri:

```dart
import 'package:module_interface/module_interface.dart';

final odoo = OdooClient.instance;

// Baca
final partners = await odoo.searchRead(
  'res.partner',
  domain: [['is_company', '=', true]],
  fields: ['name', 'email'],
  limit: 20,
  offset: 0,
  order: 'name asc',
);
final rows = await odoo.read('res.partner', [7], fields: ['name']);
final total = await odoo.searchCount('res.partner', domain: [['email', '!=', false]]);

// Tulis
final id = await odoo.create('res.partner', {'name': 'Budi'});
await odoo.write('res.partner', [id], {'phone': '0812'});
await odoo.unlink('res.partner', [id]);

// Method model apa pun, atau rute JSON-RPC milik modul Odoo kustom
await odoo.callKw('sale.order', 'action_confirm', args: [[orderId]]);
await odoo.rpc('/my_module/endpoint', {'key': 'value'});
```

| Method | Kegunaan |
|---|---|
| `searchRead` | Cari dan baca record (domain, fields, limit, offset, order) |
| `read` | Baca record berdasarkan id |
| `searchCount` | Hitung record yang cocok dengan domain |
| `create` | Buat satu record, mengembalikan id |
| `write` | Ubah record |
| `unlink` | Hapus record |
| `callKw` | Panggil method model apa pun |
| `rpc` | Panggil rute JSON-RPC apa pun di server |
| `fetchBytes` | Unduh berkas/gambar dengan sesi |
| `installedModules`, `hasModule`, `userApps`, `can`, `hasGroup` | Modul terpasang dan hak akses user |
| `session` | Sesi aktif: `uid`, `db`, `major`, `partnerId`, `companyId`, `context`, `isAdmin`, `isInternalUser` |

Catatan pemakaian:

- **Konteks user** (bahasa, zona waktu) dari sesi ikut dikirim di setiap pemanggilan. Tambahan
  konteks bisa diberikan lewat parameter `context`.
- **Nilai kosong.** Odoo mengirim `false` untuk kolom teks kosong, dan menerima `false` untuk
  mengosongkan kolom. Periksa tipe sebelum memakai nilai: `row['email'] is String`.
- **Kesalahan.** Kesalahan server dilempar sebagai `OdooException` dengan pesan dari Odoo
  (`isAccessError`, `isValidation`, `isSessionExpired`); gangguan jaringan sebagai `DioException`.
- **Hak akses** mengikuti user yang login, sama seperti di web Odoo.
- **User berganti.** Modul yang menyimpan data di provider perlu memantau `sessionUserIdProvider`
  agar dimuat ulang saat user berganti, lihat [Modular.md](./Modular.md).

---

## Modul terpasang dan hak akses

Dipakai untuk menampilkan hanya menu dan tombol yang memang boleh dipakai user. Semua pemeriksaan
dijawab server Odoo untuk user yang sedang login.

```dart
final odoo = OdooClient.instance;

// Modul apa yang terpasang di server?
final modules = await odoo.installedModules();      // ['base', 'contacts', 'sale', ...]
if (await odoo.hasModule('sale')) { ... }

// Aplikasi apa yang tampil untuk user ini di web Odoo?
final apps = await odoo.userApps();
for (final app in apps) {
  print('${app.name} (${app.module})');             // Sales (sale)
}

// Hak akses pada model
final canCreate = await odoo.can('res.partner', 'create');
final canDelete = await odoo.can('res.partner', 'unlink');
final canEditThis = await odoo.can('res.partner', 'write', ids: [partnerId]);

// Keanggotaan grup
final isSalesManager = await odoo.hasGroup('sales_team.group_sale_manager');

// Dari sesi, tanpa bertanya ke server
odoo.session!.isAdmin;          // grup Access Rights
odoo.session!.isSystem;         // grup Settings
odoo.session!.isInternalUser;   // false untuk user portal
```

| Method | Jawaban | Sumber di Odoo |
|---|---|---|
| `installedModules()` / `hasModule(name)` | Nama teknis modul yang terpasang di server | `/web/session/modules` |
| `userApps()` | Menu utama yang tampil bagi user, sudah disaring hak akses | `ir.ui.menu` → `load_menus` |
| `can(model, operation)` | Hak `read` / `create` / `write` / `unlink` di tingkat model | `has_access` pada model |
| `can(model, operation, ids: [...])` | Sama, ditambah aturan per record untuk record itu | `has_access` pada record |
| `hasGroup(xmlId)` | Keanggotaan grup | `has_group` pada `res.users` |

Catatan:

- **Terpasang belum tentu boleh dipakai.** `installedModules()` menjawab apa yang ada di server;
  `userApps()` dan `can()` menjawab apa yang boleh dipakai user ini. Untuk menu aplikasi, pakai
  `userApps()` atau `can()`.
- **Yang tidak ada dijawab `false`.** `can()` untuk model yang tidak ada di server, dan
  `hasGroup()` untuk grup yang tidak ada, mengembalikan `false`, bukan error.
- **Membaca tidak perlu diperiksa per record.** Hasil `searchRead` otomatis hanya berisi record
  yang boleh dilihat user.
- **Jawaban disimpan selama sesi** dan dikosongkan saat logout atau user berganti. Bila admin
  mengubah hak akses di tengah sesi, panggil `odoo.clearAccessCache()` atau login ulang.
- **`ir.model` dan `ir.model.data` tidak bisa dibaca user biasa**, jadi jangan dipakai untuk
  memeriksa keberadaan model; pakai `hasModule()` atau `can()`.
- Pemeriksaan ini hanya untuk tampilan. Server tetap menolak operasi yang tidak diizinkan dan
  mengirim pesannya lewat `OdooException`.

Cara memanggilnya dikumpulkan di adapter versi (`OdooApi.accessCheck`, `groupCheck`, `menuLoad`),
karena nama method ini berubah antar versi Odoo. Sudah diperiksa ke server Odoo 19.

---

## Modul Odoo Connect

`lib/modules/odoo_connect/` menampilkan server yang sedang dipakai dan aplikasi Odoo apa saja yang
bisa diakses user yang login.

```env
ENABLE_MODULE_ODOO_CONNECT=true
MODULE_ODOO_CONNECT_LABEL_VISIBLE=true   # label server, database, versi, level
```

Di dashboard muncul kartu **Odoo Connect**. Isinya:

- **Kartu user**: foto, nama, dan login user. Di bawahnya satu baris label yang bisa digulir ke
  samping: host server, database, versi Odoo, dan level (Administrator, Internal user, atau
  Portal user). Baris label ini bisa disembunyikan dengan `MODULE_ODOO_CONNECT_LABEL_VISIBLE=false`
  (baku `true`).
- **Apps you can access**: menu utama yang ditampilkan Odoo untuk user itu (`userApps()`), jadi
  sudah disaring menurut hak aksesnya. Tiap aplikasi tampil dengan ikon modulnya, nama, dan nama
  teknis modul. User lain di server yang sama bisa melihat daftar berbeda.
- **Ketuk ikon aplikasi** untuk membuka modulnya di aplikasi ini, bila ada. Aplikasi yang punya
  modul diberi garis tepi berwarna; yang belum punya hanya menampilkan pemberitahuan.
- **Tarik untuk muat ulang** menanyakan ulang ke server, mis. setelah admin mengubah hak akses.
- **Pencarian** muncul bila aplikasinya lebih dari delapan.

Ikon diambil dari `/<modul>/static/description/icon.png` di server; modul tanpa ikon itu memakai
ikon bawaan.

### Menghubungkan modul ke aplikasi Odoo

Modul mendaftarkan aplikasi Odoo yang ditanganinya lewat `odooApps`: nama teknis modul Odoo →
rute layar di aplikasi. Contoh dari modul Contacts:

```dart
class OdooContactsModule extends BaseModule {
  @override
  Map<String, String> get odooApps => const {'contacts': '/odoo-contacts'};
  ...
}
```

Nama teknisnya adalah teks kecil di bawah nama aplikasi pada layar Odoo Connect (`contacts`,
`sale`, `crm`, ...). Hanya modul yang aktif (`ENABLE_MODULE_...=true`) yang dibuka; modul yang
dimatikan diperlakukan seperti belum ada. Ini berlaku juga untuk modul eksternal, karena
`odooApps` bagian dari `BaseModule` di `package:module_interface`.

---

## Modul contoh: Odoo Contacts

`lib/modules/odoo_contacts/` adalah contoh lengkap modul di atas Odoo: daftar kontak dengan
pencarian dan muat-lanjut saat digulir, lalu tambah, ubah, dan hapus.

Modul ini memakai model `res.partner` dari modul Odoo `base`. Modul `base` selalu terpasang di
setiap instalasi Odoo, jadi contoh ini jalan di server Odoo mana pun tanpa memasang aplikasi lain.
Model lain yang selalu ada: `res.users`, `res.company`, `res.country`, `res.currency`.

Aktifkan di `.env`:

```env
ENABLE_MODULE_ODOO_CONTACTS=true
```

| Berkas | Isi |
|---|---|
| `odoo_contacts_module.dart` | Definisi modul, rute, ikon dashboard, menu |
| `screens/contacts_screen.dart` | Daftar: `searchRead` dengan domain pencarian, paginasi, tarik-untuk-muat-ulang |
| `screens/contact_form_screen.dart` | Form: `read`, `create`, `write`, `unlink`, pesan kesalahan dari Odoo |

Tombol tambah, simpan, dan hapus mengikuti hak akses user lewat `can()`: user yang tidak boleh
menghapus kontak tidak melihat tombol hapus.

Untuk modul di atas model lain, salin modul ini lalu ganti nama model dan daftar `fields`.

---

## Gambar dan foto profil

Gambar Odoo (`/web/image/...`) butuh sesi login, jadi tidak bisa dimuat dengan `Image.network`
atau `CachedNetworkImage` biasa. Pakai widget `OdooImage`:

```dart
OdooImage.record(
  'res.partner',
  partnerId,
  field: 'avatar_128',
  fallback: const Icon(Icons.person),
)
```

- `fallback` tampil selama memuat, saat gagal, dan untuk record tanpa foto (Odoo menjawabnya
  dengan SVG inisial, yang tidak digambar Flutter).
- Gambar disimpan di cache memori selama aplikasi berjalan, dan dikosongkan saat logout.
- Foto profil user (`res.users`, kolom `avatar_128`) tampil otomatis di halaman profil dan sidebar
  lewat `UserAvatarImage`.
- Mengganti foto profil dari aplikasi belum tersedia; ubah lewat web Odoo.

---

## Versi Odoo

Perbedaan antar versi (path endpoint, bentuk payload) dikumpulkan di `OdooApi`. `OdooClient`
tidak menulis path atau payload sendiri.

| `ODOO_VERSION` | Adapter |
|---|---|
| `19` | `Odoo19Api` |
| `20` | `Odoo20Api` |
| `auto` | Ditanyakan ke server saat login |

Status pengujian: Odoo 19 sudah diuji ke server sungguhan. `Odoo20Api` saat ini sama dengan 19 dan
belum diuji ke server Odoo 20.

Versi baru cukup meng-extend versi terdekat dan didaftarkan sebelum `runApp`:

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

## Batasan saat ini

| Fitur | Status |
|---|---|
| Login Google | Belum. Odoo standar tidak menerima ID token native; butuh modul server. Set `ENABLE_GOOGLE_LOGIN=false` |
| Pendaftaran akun | Belum. Dilakukan lewat web Odoo |
| Akun dengan 2FA/TOTP | Belum. Login ditolak dengan pesan yang jelas |
| JWT | Belum. Odoo standar tidak menerbitkan JWT; butuh modul server (mis. OCA `auth_jwt`). `OdooSession` sudah punya skema `bearer` (`OdooClient.adoptSession`) sebagai titik sambungnya |
| Ganti foto profil | Belum |
| Build web | Tidak didukung: Odoo tidak mengirim header CORS. Target: Android dan iOS |

---

## Pengujian ke server lokal

`127.0.0.1` di HP menunjuk ke HP itu sendiri, bukan komputer yang menjalankan Odoo.

| Perangkat | `ODOO_BASE_URL` |
|---|---|
| Emulator Android | `http://10.0.2.2:8069` |
| HP Android fisik | IP LAN komputer, atau `http://127.0.0.1:8069` setelah `adb reverse tcp:8069 tcp:8069` |

HTTP polos sudah diizinkan di Android. iOS menolak HTTP polos, jadi pengujian iOS memakai server
HTTPS (produksi).

`.env` dimuat saat aplikasi mulai: setelah mengubahnya, restart penuh (bukan hot reload).

---

## Pemecahan masalah

| Pesan | Penyebab dan perbaikan |
|---|---|
| `Nama database tidak diketahui; isi ODOO_DB di .env.` | `ODOO_DB` kosong dan server menyembunyikan daftar database. Isi `ODOO_DB` |
| `Server punya beberapa database; isi ODOO_DB di .env.` | `ODOO_DB` kosong dan server punya lebih dari satu database |
| `Database not found.` | Nama di `ODOO_DB` salah |
| `Login atau kata sandi salah` | Odoo menolak kredensial |
| `Respons server tidak dikenali ...` | URL bukan server Odoo |
| `Server Odoo harus memakai https://` | URL `http://` diketik di build release |
| `Tidak dapat terhubung ke server Odoo` | Server tidak terjangkau dari perangkat, lihat [Pengujian ke server lokal](#pengujian-ke-server-lokal) |
| `Akun ini memakai verifikasi dua langkah (2FA)` | Akun ber-2FA belum didukung |

---

## Berkas terkait

| Berkas | Isi |
|---|---|
| `lib/core/auth/odoo_auth_provider.dart` | Auth provider `odoo` |
| `packages/module_interface/lib/src/odoo/odoo_client.dart` | `OdooClient`, `OdooConfig` |
| `packages/module_interface/lib/src/odoo/odoo_api.dart` | Adapter versi: `OdooApi`, `OdooVersions` |
| `packages/module_interface/lib/src/odoo/odoo_session.dart` | `OdooSession`, `OdooAuthScheme` |
| `packages/module_interface/lib/src/odoo/odoo_exception.dart` | `OdooException` |
| `packages/module_interface/lib/src/odoo/odoo_image.dart` | Widget `OdooImage` |
| `lib/features/auth/widgets/odoo_server_fields.dart` | Field URL dan database di layar login |
| `lib/shared/widgets/user_avatar_image.dart` | Foto profil (Odoo atau URL biasa) |
| `lib/shared/widgets/web_view_screen.dart` | Webview dalam aplikasi (reset kata sandi Odoo) |
| `lib/modules/odoo_connect/` | Modul Odoo Connect: aplikasi yang bisa diakses user |
| `lib/modules/odoo_contacts/` | Modul contoh |
| `test/auth/odoo_auth_provider_test.dart` | Tes dengan server Odoo tiruan |
