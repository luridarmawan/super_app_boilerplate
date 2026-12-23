import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../secure_session_store.dart';
import '../token_refresh_service.dart';
import 'odoo_api.dart';
import 'odoo_exception.dart';
import 'odoo_session.dart';
import 'odoo_views.dart';

/// Konfigurasi Odoo dari `.env`.
class OdooConfig {
  OdooConfig._();

  /// Nilai `.env` tanpa tanda kutip pembungkus. flutter_dotenv mengembalikan `KEY=""` apa adanya
  /// (dua tanda kutip), bukan string kosong.
  static String? _env(String key) {
    if (!dotenv.isInitialized) return null;
    var value = dotenv.env[key]?.trim();
    if (value == null) return null;
    while (value!.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1).trim();
    }
    return value;
  }

  /// Origin server Odoo. `ODOO_BASE_URL`; bila kosong, origin dari `AUTH_LOGIN_URL`.
  /// Nama domain tanpa skema otomatis memakai `https://`.
  static String get baseUrl {
    final own = (_env('ODOO_BASE_URL') ?? '').trim();
    return originOf(own.isNotEmpty ? own : (_env('AUTH_LOGIN_URL') ?? ''));
  }

  /// Nama database (`ODOO_DB`). Boleh kosong bila server hanya punya satu database dan
  /// mengizinkan `/web/database/list`.
  static String get database => (_env('ODOO_DB') ?? '').trim();

  /// `ODOO_VERSION`: "19", "20", atau "auto" (baku) untuk mengikuti versi server.
  static String get version => (_env('ODOO_VERSION') ?? 'auto').trim();

  /// `ODOO_CUSTOM_SERVER_ENABLE=true`: user mengisi URL server dan database di layar login,
  /// sehingga satu aplikasi bisa dipakai untuk server Odoo mana pun. `ODOO_BASE_URL` dan
  /// `ODOO_DB` menjadi nilai awal, dan versi selalu mengikuti server.
  static bool get customServerEnabled =>
      (_env('ODOO_CUSTOM_SERVER_ENABLE') ?? '').toLowerCase() == 'true';

  /// Server yang diketik user harus `https://`; `http://` hanya diterima di build non-release
  /// (pengujian lokal), karena sandi akan terkirim tanpa enkripsi.
  static bool isAllowedServer(String origin, {bool? release}) {
    final uri = Uri.tryParse(origin);
    if (uri == null || uri.host.isEmpty) return false;
    if (uri.scheme == 'https') return true;
    return uri.scheme == 'http' && !(release ?? kReleaseMode);
  }

  /// "https://erp.example.com/web/login" → "https://erp.example.com".
  /// Tanpa skema ("erp.example.com", "erp.example.com:8069") dianggap `https://`.
  static String originOf(String url) {
    var text = url.trim();
    if (text.isEmpty) return '';
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(text)) {
      text = 'https://${text.replaceFirst(RegExp(r'^/+'), '')}';
    }
    final uri = Uri.tryParse(text);
    // `Uri.origin` hanya berlaku untuk http/https; skema lain dikembalikan apa adanya dan
    // ditolak [isAllowedServer].
    if (uri == null || uri.host.isEmpty || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return text.replaceAll(RegExp(r'/+$'), '');
    }
    return uri.origin;
  }
}

/// Klien Odoo untuk aplikasi dan modul: login sesi, lalu memanggil method model (ORM).
///
/// ```dart
/// final odoo = OdooClient.instance;
/// final partners = await odoo.searchRead(
///   'res.partner',
///   domain: [['is_company', '=', true]],
///   fields: ['name', 'email'],
///   limit: 20,
/// );
/// final id = await odoo.create('res.partner', {'name': 'Budi'});
/// await odoo.write('res.partner', [id], {'phone': '0812'});
/// ```
///
/// Login dan logout ditangani auth provider `odoo`; modul cukup memakai [instance]. Kesalahan
/// server dilempar sebagai [OdooException]. Saat sesi berakhir, klien menghapus sesinya dan
/// memicu auto-logout aplikasi lewat [TokenRefreshService.expireSession].
class OdooClient {
  OdooClient({Dio? dio, String? baseUrl, String? database, String? version, bool? customServer})
    : _customServer = customServer ?? OdooConfig.customServerEnabled,
      _baseUrl = OdooConfig.originOf(baseUrl ?? OdooConfig.baseUrl),
      _database = database ?? OdooConfig.database,
      _pinnedMajor = OdooVersions.parseMajor(version ?? OdooConfig.version),
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
              // Envelope JSON-RPC dibaca sendiri, termasuk saat status bukan 2xx.
              validateStatus: (_) => true,
            ),
          ) {
    _ready = _restore();
  }

  static OdooClient? _instance;

  /// Instance bersama aplikasi dan semua modul.
  static OdooClient get instance => _instance ??= OdooClient();

  /// Ganti instance bersama (untuk pengujian atau konfigurasi kustom).
  static set instance(OdooClient client) => _instance = client;

  static const String _serverKey = 'odoo_server';
  static const String _versionInfoPath = '/web/webclient/version_info';

  final Dio _dio;
  final bool _customServer;
  String _baseUrl;
  String _database;
  final int? _pinnedMajor;
  late final Future<void> _ready;

  OdooSession? _session;
  OdooApi? _api;
  int _requestId = 0;
  // Jawaban hak akses milik sesi ini; dikosongkan saat user berganti atau logout.
  List<String>? _modules;
  List<OdooApp>? _apps;
  OdooMenuTree? _menus;
  final Map<String, bool> _access = {};
  final Map<String, bool> _groups = {};
  // Cookie sesi dari respons terakhir; dipakai saat login, sebelum ada [_session].
  String? _lastCookie;
  final StreamController<OdooSession?> _changes = StreamController<OdooSession?>.broadcast();

  /// Selesai setelah sesi tersimpan dimuat. Pemanggilan API menunggunya sendiri.
  Future<void> get ready => _ready;

  /// Origin server yang sedang dipakai.
  String get baseUrl => _baseUrl;

  /// Nama database yang sedang dipakai (bisa kosong sebelum login).
  String get database => _session?.db ?? _database;

  /// True bila server dipilih user di layar login (`ODOO_CUSTOM_SERVER_ENABLE`).
  bool get customServer => _customServer;

  // Server pilihan user bisa versi berapa pun, jadi `ODOO_VERSION` tidak dipakai.
  int? get _configuredMajor => _customServer ? null : _pinnedMajor;

  /// Sesi aktif, atau null bila belum login.
  OdooSession? get session => _session;
  bool get isAuthenticated => _session != null;

  /// Sesi baru, pergantian token, atau null saat sesi berakhir/logout.
  Stream<OdooSession?> get sessionChanges => _changes.stream;

  /// Adapter versi yang sedang dipakai; null sebelum versi server diketahui.
  OdooApi? get api => _api;

  /// Header kredensial sesi, untuk request ke server Odoo di luar klien ini. Untuk gambar,
  /// pakai [fetchBytes] atau widget `OdooImage`.
  Map<String, String> get authHeaders {
    final session = _session;
    if (session == null) return const {};
    return _credentialHeaders(session.scheme, session.token, _api ?? OdooVersions.forMajor(session.major));
  }

  /// URL gambar sebuah record; tampilkan dengan `OdooImage` atau unduh lewat [fetchBytes].
  String imageUrl(String model, int id, {String field = 'image_128'}) {
    final api = _api ?? OdooVersions.forMajor(_session?.major ?? OdooVersions.supported.last);
    return '$_baseUrl${api.imagePath(model, id, field)}';
  }

  // ---------------------------------------------------------------------------
  // Sesi
  // ---------------------------------------------------------------------------

  /// Pakai server lain untuk login berikutnya, dan ingat pilihan itu di perangkat.
  /// Hanya saat belum login: berganti server berarti logout lebih dulu.
  Future<void> useServer({required String baseUrl, String database = ''}) async {
    await _ready;
    if (_session != null) {
      throw OdooException('Logout dulu sebelum berganti server Odoo');
    }
    final origin = OdooConfig.originOf(baseUrl);
    if (!OdooConfig.isAllowedServer(origin)) {
      throw OdooException(
        origin.startsWith('http://')
            ? 'Server Odoo harus memakai https://'
            : 'URL server Odoo tidak valid',
        code: OdooException.notConfigured,
      );
    }
    if (origin != _baseUrl) _api = null;
    _baseUrl = origin;
    _database = database.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_serverKey, jsonEncode({'baseUrl': _baseUrl, 'database': _database}));
    } catch (e) {
      debugPrint('[ODOO] persist server failed: $e');
    }
  }

  /// Tanyakan versi dan daftar database ke [baseUrl] tanpa memakainya, untuk memeriksa URL
  /// yang diketik user sebelum login. Melempar [OdooException] bila bukan server Odoo.
  Future<OdooServerInfo> probeServer(String baseUrl) async {
    await _ready;
    final origin = OdooConfig.originOf(baseUrl);
    if (!OdooConfig.isAllowedServer(origin)) {
      throw OdooException('URL server Odoo tidak valid', code: OdooException.notConfigured);
    }
    final info = await _rpc(_versionInfoPath, const {}, anonymous: true, baseUrl: origin);
    final major = info is Map ? _majorOf(info) : null;
    if (major == null) {
      throw OdooException('Bukan server Odoo', code: OdooException.badResponse);
    }
    List<String>? databases;
    try {
      final list = await _rpc(
        OdooVersions.forMajor(major).databaseListPath,
        const {},
        anonymous: true,
        baseUrl: origin,
      );
      if (list is List) databases = [for (final name in list) name.toString()];
    } on OdooException {
      // Daftar database disembunyikan server (list_db = False).
    }
    return OdooServerInfo(
      baseUrl: origin,
      major: major,
      version: info is Map ? (info['server_version']?.toString() ?? '$major') : '$major',
      databases: databases,
    );
  }

  /// Login dengan [login] (email atau username Odoo) dan [password].
  ///
  /// Melempar [OdooException]: `isAccessDenied` bila sandi salah, kode
  /// [OdooException.mfaRequired] bila akun memakai verifikasi dua langkah.
  Future<OdooSession> authenticate({
    required String login,
    required String password,
    String? database,
  }) async {
    await _ready;
    _requireBaseUrl();
    final api = await _resolveApi();
    final db = await _resolveDatabase(api, database);

    _lastCookie = null;
    final result = await _rpc(
      api.authenticatePath,
      api.authenticateParams(db: db, login: login, password: password),
      anonymous: true,
    );
    final info = result is Map ? Map<String, dynamic>.from(result) : const <String, dynamic>{};
    final uid = info['uid'];
    if (uid is! int) {
      // Sandi benar tetapi Odoo menahan sesi sampai kode TOTP dimasukkan.
      throw OdooException(
        'Akun ini memakai verifikasi dua langkah (2FA) yang belum didukung aplikasi.',
        code: OdooException.mfaRequired,
      );
    }
    final cookie = _lastCookie;
    if (cookie == null || cookie.isEmpty) {
      throw OdooException(
        'Server tidak mengirim cookie sesi (${api.sessionCookieName}).',
        code: OdooException.badResponse,
      );
    }
    final session = _sessionFrom(info, token: cookie, db: db, fallbackMajor: api.major);
    await _setSession(session);
    return session;
  }

  /// Pasang sesi yang didapat di luar [authenticate], mis. token Bearer (API key atau JWT dari
  /// modul server) dengan [OdooAuthScheme.bearer].
  Future<void> adoptSession(OdooSession session) async {
    await _ready;
    await _setSession(session);
  }

  /// Tanyakan ke server apakah sesi masih berlaku, sekaligus menyegarkan datanya.
  /// Mengembalikan null bila sesi sudah berakhir (auto-logout terpicu). Gangguan jaringan
  /// dilempar sebagai [DioException]: itu bukan tanda sesi berakhir.
  Future<OdooSession?> checkSession() async {
    await _ready;
    final current = _session;
    if (current == null) return null;
    try {
      final result = await _rpc(_apiFor(current).sessionInfoPath, const {});
      final info = result is Map ? Map<String, dynamic>.from(result) : const <String, dynamic>{};
      if (info['uid'] is! int) {
        await _expire();
        return null;
      }
      final active = _session ?? current;
      final fresh = _sessionFrom(
        info,
        token: active.token,
        db: active.db,
        fallbackMajor: active.major,
        scheme: active.scheme,
      );
      await _setSession(fresh);
      return fresh;
    } on OdooException catch (e) {
      if (e.isSessionExpired) return null;
      rethrow;
    }
  }

  /// Akhiri sesi di server lalu hapus dari perangkat. Kegagalan jaringan tidak menghalangi
  /// penghapusan lokal.
  Future<void> logout() async {
    await _ready;
    final current = _session;
    if (current == null) return;
    if (current.scheme == OdooAuthScheme.cookie) {
      try {
        await _post(
          _apiFor(current).logoutPath,
          const {},
          session: current,
          receiveTimeout: const Duration(seconds: 10),
        );
      } catch (e) {
        debugPrint('[ODOO] logout request failed: $e');
      }
    }
    await _setSession(null);
  }

  /// Ganti sandi user yang sedang login.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _ready;
    final current = _requireSession();
    final api = _apiFor(current);
    final result = await _rpc(
      api.changePasswordPath,
      api.changePasswordParams(currentPassword: currentPassword, newPassword: newPassword),
    );
    if (result is Map && result['error'] != null) {
      throw OdooException(result['error'].toString());
    }
  }

  // ---------------------------------------------------------------------------
  // Model (ORM)
  // ---------------------------------------------------------------------------

  /// Panggil [method] pada [model]. `context` di [kwargs] digabung dengan konteks user.
  Future<dynamic> callKw(
    String model,
    String method, {
    List<dynamic> args = const [],
    Map<String, dynamic> kwargs = const {},
  }) async {
    await _ready;
    final current = _requireSession();
    final api = _apiFor(current);
    final extra = kwargs['context'];
    final merged = <String, dynamic>{
      ...kwargs,
      'context': {...current.context, if (extra is Map) ...Map<String, dynamic>.from(extra)},
    };
    return _rpc(
      api.callKwPath(model, method),
      api.callKwParams(model: model, method: method, args: args, kwargs: merged),
    );
  }

  Future<List<Map<String, dynamic>>> searchRead(
    String model, {
    List<dynamic> domain = const [],
    List<String>? fields,
    int? limit,
    int? offset,
    String? order,
    Map<String, dynamic>? context,
  }) async {
    final result = await callKw(
      model,
      'search_read',
      kwargs: {
        'domain': domain,
        if (fields != null) 'fields': fields,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
        if (order != null) 'order': order,
        if (context != null) 'context': context,
      },
    );
    return _records(result);
  }

  Future<List<Map<String, dynamic>>> read(
    String model,
    List<int> ids, {
    List<String>? fields,
    Map<String, dynamic>? context,
  }) async {
    final result = await callKw(
      model,
      'read',
      args: [ids],
      kwargs: {if (fields != null) 'fields': fields, if (context != null) 'context': context},
    );
    return _records(result);
  }

  Future<int> searchCount(
    String model, {
    List<dynamic> domain = const [],
    Map<String, dynamic>? context,
  }) async {
    final result = await callKw(model, 'search_count', args: [domain], kwargs: {if (context != null) 'context': context});
    return result is int ? result : 0;
  }

  /// Buat satu record; mengembalikan id-nya.
  Future<int> create(
    String model,
    Map<String, dynamic> values, {
    Map<String, dynamic>? context,
  }) async {
    final result = await callKw(
      model,
      'create',
      args: [
        [values],
      ],
      kwargs: {if (context != null) 'context': context},
    );
    if (result is int) return result;
    if (result is List && result.isNotEmpty && result.first is int) return result.first as int;
    throw OdooException('Respons create tidak dikenali', code: OdooException.badResponse);
  }

  Future<bool> write(
    String model,
    List<int> ids,
    Map<String, dynamic> values, {
    Map<String, dynamic>? context,
  }) async {
    final result = await callKw(model, 'write', args: [ids, values], kwargs: {if (context != null) 'context': context});
    return result == true;
  }

  Future<bool> unlink(String model, List<int> ids, {Map<String, dynamic>? context}) async {
    final result = await callKw(model, 'unlink', args: [ids], kwargs: {if (context != null) 'context': context});
    return result == true;
  }

  // ---------------------------------------------------------------------------
  // Modul terpasang dan hak akses user
  // ---------------------------------------------------------------------------

  /// Nama teknis modul Odoo yang terpasang di server, mis. `sale`, `crm`, `contacts`.
  Future<List<String>> installedModules() async {
    await _ready;
    final cached = _modules;
    if (cached != null) return cached;
    final current = _requireSession();
    final result = await _rpc(_apiFor(current).installedModulesPath, const {});
    final names = <String>[
      if (result is List)
        for (final name in result) name.toString(),
    ];
    if (identical(_session, current) || _session?.uid == current.uid) _modules = names;
    return names;
  }

  /// Apakah modul [name] (nama teknis, mis. `sale`) terpasang di server.
  Future<bool> hasModule(String name) async => (await installedModules()).contains(name);

  /// Aplikasi yang tampil untuk user ini di web Odoo (menu utama), sudah disaring menurut hak
  /// aksesnya. Dipakai untuk memutuskan menu atau modul mana yang ditampilkan di aplikasi.
  Future<List<OdooApp>> userApps() async {
    await _ready;
    final cached = _apps;
    if (cached != null) return cached;
    final current = _requireSession();
    final tree = await loadMenus();
    final apps = [
      for (final menu in tree.apps)
        OdooApp(
          id: menu.id,
          name: menu.name,
          xmlId: menu.xmlId,
          webIcon: menu.webIcon,
          iconBytes: menu.iconBytes,
        ),
    ];
    if (_session?.uid == current.uid) _apps = apps;
    return apps;
  }

  /// Seluruh menu yang tampil bagi user ini (aplikasi dan submenunya), sudah disaring menurut
  /// hak aksesnya.
  Future<OdooMenuTree> loadMenus() async {
    await _ready;
    final cached = _menus;
    if (cached != null) return cached;
    final current = _requireSession();
    final call = _apiFor(current).menuLoad;
    final result = await callKw('ir.ui.menu', call.method, args: call.args);
    final tree = OdooMenuTree.fromJson(result is Map ? result : const {});
    if (_session?.uid == current.uid) _menus = tree;
    return tree;
  }

  // ---------------------------------------------------------------------------
  // Definisi tampilan (untuk viewer generik)
  // ---------------------------------------------------------------------------

  /// Definisi action [actionId]: model yang dibuka, tampilan, filter bawaan.
  Future<OdooAction> loadAction(int actionId) async {
    await _ready;
    final current = _requireSession();
    final result = await _rpc(_apiFor(current).actionLoadPath, {'action_id': actionId});
    if (result is! Map) {
      throw OdooException('Action $actionId tidak ditemukan', code: OdooException.badResponse);
    }
    return OdooAction.fromJson(result);
  }

  /// Definisi tampilan [model]. [views] berisi pasangan (id tampilan atau null untuk tampilan
  /// baku, jenis), mis. `[(id: 124, type: 'list'), (id: null, type: 'form')]`.
  Future<OdooViews> getViews(String model, List<({int? id, String type})> views) async {
    await _ready;
    final current = _requireSession();
    final result = await callKw(
      model,
      _apiFor(current).viewsMethod,
      kwargs: {
        'views': [
          for (final view in views) [view.id ?? false, view.type],
        ],
        'options': const <String, dynamic>{},
      },
    );
    return OdooViews.fromJson(model, result is Map ? result : const {});
  }

  /// Cari dan baca record menurut [specification]: kolom yang diminta, dan untuk relasi
  /// sub-kolomnya, mis. `{'name': {}, 'partner_id': {'fields': {'display_name': {}}}}`.
  /// Relasi dijawab sebagai `{id, display_name}`, bukan pasangan `[id, nama]`.
  Future<OdooPage> webSearchRead(
    String model, {
    required Map<String, dynamic> specification,
    List<dynamic> domain = const [],
    int? limit,
    int? offset,
    String? order,
    Map<String, dynamic>? context,
  }) async {
    await _ready;
    final current = _requireSession();
    final result = await callKw(
      model,
      _apiFor(current).specSearchReadMethod,
      kwargs: {
        'specification': specification,
        'domain': domain,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
        if (order != null) 'order': order,
        if (context != null) 'context': context,
      },
    );
    final records = _records(result is Map ? result['records'] : null);
    final length = result is Map && result['length'] is int ? result['length'] as int : records.length;
    return OdooPage(records: records, length: length);
  }

  /// Baca satu record menurut [specification]; null bila tidak ada.
  Future<Map<String, dynamic>?> webRead(
    String model,
    int id, {
    required Map<String, dynamic> specification,
    Map<String, dynamic>? context,
  }) async {
    await _ready;
    final current = _requireSession();
    final result = await callKw(
      model,
      _apiFor(current).specReadMethod,
      args: [
        [id],
      ],
      kwargs: {'specification': specification, if (context != null) 'context': context},
    );
    final rows = _records(result);
    return rows.isEmpty ? null : rows.first;
  }

  /// Apakah user boleh melakukan [operation] (`read`, `create`, `write`, `unlink`) pada [model].
  ///
  /// Tanpa [ids] yang diperiksa hak di tingkat model; dengan [ids], aturan per record ikut
  /// dihitung. Mengembalikan false juga bila model tidak ada di server. Gangguan jaringan
  /// dilempar sebagai [DioException].
  Future<bool> can(String model, String operation, {List<int> ids = const []}) async {
    await _ready;
    final current = _requireSession();
    final key = '$model:$operation';
    if (ids.isEmpty && _access.containsKey(key)) return _access[key]!;
    final call = _apiFor(current).accessCheck(ids, operation);
    bool allowed;
    try {
      allowed = await callKw(model, call.method, args: call.args) == true;
    } on OdooException catch (e) {
      if (e.isSessionExpired) rethrow;
      allowed = false;
    }
    if (ids.isEmpty && _session?.uid == current.uid) _access[key] = allowed;
    return allowed;
  }

  /// Apakah user anggota grup [groupXmlId], mis. `sales_team.group_sale_manager`.
  /// Grup yang tidak ada di server dijawab false.
  Future<bool> hasGroup(String groupXmlId) async {
    await _ready;
    final current = _requireSession();
    final cached = _groups[groupXmlId];
    if (cached != null) return cached;
    final call = _apiFor(current).groupCheck(current.uid, groupXmlId);
    bool member;
    try {
      member = await callKw('res.users', call.method, args: call.args) == true;
    } on OdooException catch (e) {
      if (e.isSessionExpired) rethrow;
      member = false;
    }
    if (_session?.uid == current.uid) _groups[groupXmlId] = member;
    return member;
  }

  /// Lupakan jawaban [installedModules], [userApps], [can], dan [hasGroup] yang tersimpan,
  /// mis. setelah admin mengubah hak akses user.
  void clearAccessCache() {
    _modules = null;
    _apps = null;
    _menus = null;
    _access.clear();
    _groups.clear();
  }

  /// Panggil rute JSON-RPC apa pun di server (mis. controller modul kustom ber-`type='jsonrpc'`).
  Future<dynamic> rpc(String path, [Map<String, dynamic> params = const {}]) async {
    await _ready;
    return _rpc(path, params);
  }

  /// Unduh berkas dari server (mis. gambar dari [imageUrl]) dengan kredensial sesi.
  /// [urlOrPath] boleh URL lengkap server ini atau path (`/web/image/...`).
  ///
  /// Pakai ini (atau widget `OdooImage`) alih-alih `Image.network`: pergantian id sesi yang
  /// dikirim server lewat `Set-Cookie` hanya tertangkap bila request lewat klien ini.
  Future<Uint8List> fetchBytes(String urlOrPath) async {
    await _ready;
    final current = _requireSession();
    final api = _apiFor(current);
    final url = urlOrPath.startsWith('http') ? urlOrPath : '$_baseUrl$urlOrPath';
    if (!url.startsWith('$_baseUrl/')) {
      throw OdooException('URL bukan milik server Odoo ini', code: OdooException.badResponse);
    }
    final response = await _dio.get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        headers: _credentialHeaders(current.scheme, current.token, api),
        extra: {'withCredentials': true},
      ),
    );
    await _captureCookie(response, api, sentWith: current);
    final data = response.data;
    if (response.statusCode != 200 || data == null || data.isEmpty) {
      throw OdooException(
        'Berkas tidak dapat diunduh (${response.statusCode})',
        code: OdooException.badResponse,
      );
    }
    return data is Uint8List ? data : Uint8List.fromList(data);
  }

  // ---------------------------------------------------------------------------
  // Internal
  // ---------------------------------------------------------------------------

  List<Map<String, dynamic>> _records(dynamic result) {
    if (result is! List) return const [];
    return [
      for (final row in result)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  void _requireBaseUrl() {
    if (_baseUrl.isEmpty) {
      throw OdooException(
        _customServer ? 'URL server Odoo belum diisi' : 'ODOO_BASE_URL belum diatur di .env',
        code: OdooException.notConfigured,
      );
    }
  }

  OdooSession _requireSession() {
    final current = _session;
    if (current == null) {
      throw OdooException('Belum masuk ke Odoo', code: OdooException.notAuthenticated);
    }
    return current;
  }

  OdooApi _apiFor(OdooSession session) => _api ??= OdooVersions.forMajor(session.major);

  /// Versi dari `ODOO_VERSION`, atau ditanyakan ke server bila "auto".
  Future<OdooApi> _resolveApi() async {
    final configured = _configuredMajor;
    if (configured != null) return _api = OdooVersions.forMajor(configured);
    final result = await _rpc(_versionInfoPath, const {}, anonymous: true);
    final major = result is Map ? _majorOf(result) : null;
    if (major == null) {
      throw OdooException(
        'Versi Odoo tidak terbaca dari server; isi ODOO_VERSION di .env.',
        code: OdooException.badResponse,
      );
    }
    return _api = OdooVersions.forMajor(major);
  }

  Future<String> _resolveDatabase(OdooApi api, String? requested) async {
    final explicit = (requested ?? '').trim().isNotEmpty ? requested!.trim() : _database;
    if (explicit.isNotEmpty) return explicit;
    dynamic result;
    try {
      result = await _rpc(api.databaseListPath, const {}, anonymous: true);
    } on OdooException {
      result = null;
    }
    if (result is List && result.length == 1) return result.first.toString();
    throw OdooException(
      _customServer
          ? 'Isi nama database server Odoo.'
          : result is List && result.length > 1
          ? 'Server punya beberapa database; isi ODOO_DB di .env.'
          : 'Nama database tidak diketahui; isi ODOO_DB di .env.',
      code: OdooException.notConfigured,
    );
  }

  int? _majorOf(Map<dynamic, dynamic> info) {
    final parts = info['server_version_info'];
    if (parts is List && parts.isNotEmpty) {
      final first = parts.first;
      if (first is int) return first;
      final parsed = OdooVersions.parseMajor(first?.toString());
      if (parsed != null) return parsed;
    }
    return OdooVersions.parseMajor(info['server_version']?.toString());
  }

  OdooSession _sessionFrom(
    Map<String, dynamic> info, {
    required String token,
    required String db,
    required int fallbackMajor,
    OdooAuthScheme scheme = OdooAuthScheme.cookie,
  }) {
    final context = info['user_context'];
    final companies = info['user_companies'];
    final company = companies is Map ? companies['current_company'] : info['company_id'];
    final partner = info['partner_id'];
    return OdooSession(
      token: token,
      scheme: scheme,
      baseUrl: _baseUrl,
      db: (info['db']?.toString().isNotEmpty ?? false) ? info['db'].toString() : db,
      uid: info['uid'] as int,
      major: _majorOf(info) ?? fallbackMajor,
      login: info['username']?.toString(),
      name: info['name']?.toString(),
      partnerId: partner is int ? partner : null,
      companyId: company is int ? company : null,
      context: context is Map ? Map<String, dynamic>.from(context) : const {},
      isAdmin: info['is_admin'] == true,
      isSystem: info['is_system'] == true,
      isInternalUser: info['is_internal_user'] != false,
    );
  }

  Map<String, String> _credentialHeaders(OdooAuthScheme scheme, String token, OdooApi api) {
    switch (scheme) {
      case OdooAuthScheme.cookie:
        // Di web, browser yang mengelola cookie; header Cookie tidak boleh diisi sendiri.
        return kIsWeb ? const {} : {'Cookie': '${api.sessionCookieName}=$token'};
      case OdooAuthScheme.bearer:
        return {'Authorization': 'Bearer $token'};
    }
  }

  /// Kirim JSON-RPC dan kembalikan `result`; `error` dilempar sebagai [OdooException].
  /// [anonymous]: tanpa kredensial (login, info versi, daftar database).
  /// [baseUrl]: server selain yang sedang dipakai (hanya untuk [probeServer]).
  Future<dynamic> _rpc(
    String path,
    Map<String, dynamic> params, {
    bool anonymous = false,
    String? baseUrl,
  }) async {
    final sent = anonymous ? null : _session;
    final response = await _post(path, params, session: sent, baseUrl: baseUrl);
    final body = response.data;
    if (body is! Map) {
      throw OdooException(
        _customServer
            ? 'Respons server tidak dikenali (${response.statusCode}). Periksa URL server Odoo.'
            : 'Respons server tidak dikenali (${response.statusCode}). Periksa ODOO_BASE_URL.',
        code: OdooException.badResponse,
      );
    }
    final error = body['error'];
    if (error is Map) {
      final exception = OdooException.fromRpcError(Map<String, dynamic>.from(error));
      if (exception.debug != null) debugPrint('[ODOO] $path: ${exception.debug}');
      if (exception.isSessionExpired && sent != null) await _expire();
      throw exception;
    }
    return body['result'];
  }

  Future<Response<dynamic>> _post(
    String path,
    Map<String, dynamic> params, {
    OdooSession? session,
    Duration? receiveTimeout,
    String? baseUrl,
  }) async {
    if (baseUrl == null) _requireBaseUrl();
    final api = _api ?? OdooVersions.forMajor(session?.major ?? OdooVersions.supported.last);
    final response = await _dio.post<dynamic>(
      '${baseUrl ?? _baseUrl}$path',
      data: {'jsonrpc': '2.0', 'method': 'call', 'params': params, 'id': ++_requestId},
      options: Options(
        contentType: Headers.jsonContentType,
        responseType: ResponseType.json,
        receiveTimeout: receiveTimeout,
        headers: {
          'Accept': 'application/json',
          if (session != null) ..._credentialHeaders(session.scheme, session.token, api),
        },
        extra: {'withCredentials': true},
      ),
    );
    await _captureCookie(response, api, sentWith: session);
    return response;
  }

  /// Odoo memutar id sesi secara berkala lewat `Set-Cookie`; nilai baru harus dipakai di
  /// request berikutnya, kalau tidak sesi lama akan ditolak.
  Future<void> _captureCookie(
    Response<dynamic> response,
    OdooApi api, {
    OdooSession? sentWith,
  }) async {
    final headers = response.headers.map['set-cookie'];
    if (headers == null) return;
    final prefix = '${api.sessionCookieName}=';
    for (final header in headers) {
      final first = header.split(';').first.trim();
      if (!first.startsWith(prefix)) continue;
      final value = first.substring(prefix.length);
      if (value.isEmpty) continue;
      _lastCookie = value;
      final current = _session;
      // Hanya untuk sesi yang mengirim request ini, agar jawaban yang terlambat tidak
      // menimpa sesi baru.
      if (current != null &&
          identical(current, sentWith) &&
          current.scheme == OdooAuthScheme.cookie &&
          current.token != value) {
        await _setSession(current.copyWith(token: value));
      }
    }
  }

  Future<void> _expire() async {
    if (_session == null) return;
    debugPrint('[ODOO] session expired');
    await _setSession(null);
    TokenRefreshService.instance.expireSession();
  }

  Future<void> _setSession(OdooSession? session) async {
    if (session?.uid != _session?.uid || session?.baseUrl != _session?.baseUrl) clearAccessCache();
    _session = session;
    if (session != null) _api = OdooVersions.forMajor(session.major);
    try {
      if (session == null) {
        await SecureSessionStore.instance.deleteOdooSession();
      } else {
        await SecureSessionStore.instance.writeOdooSession(jsonEncode(session.toJson()));
      }
    } catch (e) {
      debugPrint('[ODOO] persist session failed: $e');
    }
    if (!_changes.isClosed) _changes.add(session);
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_customServer) {
        // Server pilihan user yang terakhir menggantikan nilai awal dari .env.
        final server = prefs.getString(_serverKey);
        if (server != null && server.isNotEmpty) {
          final map = jsonDecode(server) as Map<String, dynamic>;
          final url = OdooConfig.originOf(map['baseUrl']?.toString() ?? '');
          if (url.isNotEmpty) {
            _baseUrl = url;
            _database = map['database']?.toString() ?? '';
          }
        }
      }
      final raw = await SecureSessionStore.instance.readOdooSession();
      if (raw == null || raw.isEmpty) return;
      final saved = OdooSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      // Tanpa pilihan server, sesi milik server lain (ODOO_BASE_URL diganti) tidak dipakai.
      if (saved == null ||
          saved.baseUrl.isEmpty ||
          (!_customServer && _baseUrl.isNotEmpty && saved.baseUrl != _baseUrl)) {
        await SecureSessionStore.instance.deleteOdooSession();
        return;
      }
      _session = saved;
      // Sesi menentukan server yang dipakai.
      _baseUrl = saved.baseUrl;
      _api = OdooVersions.forMajor(saved.major);
    } catch (e) {
      debugPrint('[ODOO] restore session failed: $e');
    }
  }

  void dispose() {
    _changes.close();
  }
}

/// Hasil [OdooClient.probeServer].
class OdooServerInfo {
  const OdooServerInfo({
    required this.baseUrl,
    required this.major,
    required this.version,
    this.databases,
  });

  /// Origin yang diperiksa.
  final String baseUrl;

  /// Versi mayor Odoo.
  final int major;

  /// Versi lengkap dari server, mis. "19.0".
  final String version;

  /// Nama database di server; null bila server menyembunyikan daftarnya.
  final List<String>? databases;
}

/// Satu aplikasi di menu utama Odoo milik user, dari [OdooClient.userApps].
class OdooApp {
  const OdooApp({
    required this.id,
    required this.name,
    required this.xmlId,
    this.webIcon,
    this.iconBytes,
  });

  /// Id `ir.ui.menu`.
  final int id;

  /// Nama tampilan, dalam bahasa user, mis. "Sales".
  final String name;

  /// Id eksternal menu, mis. `sale.sale_menu_root`. Bisa kosong.
  final String xmlId;

  /// Nama teknis modul pemilik menu, mis. `sale`. Kosong bila [xmlId] kosong.
  String get module => xmlId.contains('.') ? xmlId.split('.').first : '';

  /// Lokasi ikon dari menu Odoo: "modul,path/ke/icon.png". Bisa null.
  final String? webIcon;

  /// Isi ikon dari server, bila berupa gambar raster; tampilkan dengan `Image.memory`.
  final Uint8List? iconBytes;

  /// Path ikon di server (`/sale_management/static/description/icon.png`), untuk `OdooImage`
  /// bila [iconBytes] tidak ada. Null bila tidak diketahui.
  String? get iconPath {
    final icon = webIcon;
    if (icon != null && icon.contains(',')) {
      final parts = icon.split(',');
      return '/${parts.first}/${parts.sublist(1).join(',')}';
    }
    return module.isEmpty ? null : '/$module/static/description/icon.png';
  }

  @override
  String toString() => 'OdooApp($name, $xmlId)';
}
