import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:module_interface/module_interface.dart'
    show OdooClient, OdooException, OdooImage, OdooSession, SecureSessionStore;
import 'package:shared_preferences/shared_preferences.dart';

import '../routes/app_router.dart';
import 'auth_interface.dart';
import 'token_refresh_service.dart';

/// Auth provider untuk server Odoo (19 dan 20), memakai sesi web Odoo.
///
/// Alur:
/// - Masuk lewat `POST /web/session/authenticate`; Odoo membalas dengan cookie `session_id`.
///   Cookie itu yang menjadi [accessToken], dan dikirim [OdooClient] di setiap pemanggilan.
/// - Tidak ada refresh token: sesi diperpanjang server selama dipakai. [refreshAccessToken]
///   hanya menanyakan apakah sesi masih berlaku; bila tidak, aplikasi logout otomatis.
/// - Sesi dipegang [OdooClient.instance], yang juga dipakai modul untuk membaca/menulis data.
///
/// Konfigurasi: `AUTH_PROVIDER=odoo`, `ODOO_BASE_URL`, `ODOO_DB`, `ODOO_VERSION`.
///
/// Odoo standar tidak punya API untuk login Google native, pendaftaran, dan lupa sandi (semuanya
/// halaman web), jadi ketiganya ditolak dengan pesan yang jelas.
class OdooAuthProvider implements BaseAuthService {
  OdooAuthProvider({OdooClient? client}) : _client = client ?? OdooClient.instance {
    _authStateController.add(null);
    TokenRefreshService.instance.setRefreshHandler(_refreshFor);
    TokenRefreshService.instance.setOnAuthExpired(_handleAuthExpired);
    _sessionSub = _client.sessionChanges.listen(_onSessionChanged);
    _loadSavedUser();
  }

  final OdooClient _client;
  AuthUser? _currentUser;
  StreamSubscription<OdooSession?>? _sessionSub;
  final StreamController<AuthUser?> _authStateController = StreamController<AuthUser?>.broadcast();

  // Kunci SharedPreferences yang sama dengan provider lain: TokenRefreshService dan modul
  // membaca token dari sini.
  static const String _savedUserKey = 'app_saved_user';
  static const String _isLoggedInKey = 'app_is_logged_in';

  // ---------------------------------------------------------------------------
  // BaseAuthService
  // ---------------------------------------------------------------------------

  @override
  Stream<AuthUser?> get authStateChanges => _authStateController.stream;

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  String? get accessToken => _currentUser?.jwt;

  @override
  Future<String?> refreshAccessToken() async {
    final token = accessToken;
    if (token == null || token.isEmpty) return null;
    return TokenRefreshService.instance.refreshToken(currentJwt: token);
  }

  @override
  Future<AuthResult> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final session = await _client.authenticate(login: email.trim(), password: password);
      final user = await _userFrom(session);
      _currentUser = user;
      await _saveUser(user);
      _authStateController.add(user);
      debugPrint('[ODOO-AUTH] signed in: ${user.email} (Odoo ${session.major}, db ${session.db})');
      return AuthResult.success(user);
    } on OdooException catch (e) {
      return AuthResult.failure(_message(e));
    } on DioException catch (e) {
      return AuthResult.failure(_networkMessage(e));
    } catch (e) {
      debugPrint('[ODOO-AUTH] signIn error: $e');
      return AuthResult.failure('Gagal masuk: $e');
    }
  }

  @override
  Future<AuthResult> signInWithGoogle() async {
    return AuthResult.failure(
      'Login Google belum tersedia untuk Odoo. Masuk dengan login dan kata sandi Odoo.',
    );
  }

  @override
  Future<AuthResult> createUserWithEmailAndPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    return AuthResult.failure('Pendaftaran akun dilakukan lewat web Odoo (${_client.baseUrl}).');
  }

  @override
  Future<void> signOut() async {
    await _client.logout();
    OdooImage.clearCache();
    await _clearSavedUser();
    _currentUser = null;
    _authStateController.add(null);
  }

  @override
  Future<AuthResult> sendEmailVerification() async {
    return AuthResult.failure('Verifikasi email tidak digunakan di Odoo');
  }

  @override
  Future<AuthResult> sendPasswordResetEmail(String email) async {
    return AuthResult.failure(
      'Pengaturan ulang kata sandi dilakukan melalui web Odoo (${_client.baseUrl}/web/reset_password).',
    );
  }

  @override
  Future<AuthResult> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      await _client.changePassword(currentPassword: currentPassword, newPassword: newPassword);
      return AuthResult(success: true);
    } on OdooException catch (e) {
      return AuthResult.failure(_message(e));
    } on DioException catch (e) {
      return AuthResult.failure(_networkMessage(e));
    }
  }

  @override
  Future<AuthResult> updateProfile({String? displayName, String? photoUrl}) async {
    final user = _currentUser;
    final session = _client.session;
    if (user == null || session == null) return AuthResult.failure('Pengguna tidak ditemukan');
    // Foto profil Odoo disimpan sebagai berkas di res.users, bukan URL; hanya nama yang diubah.
    final name = displayName?.trim() ?? '';
    if (name.isEmpty) return AuthResult.success(user);
    try {
      await _client.write('res.users', [session.uid], {'name': name});
      _currentUser = user.copyWith(displayName: name);
      await _saveUser(_currentUser!);
      _authStateController.add(_currentUser);
      return AuthResult.success(_currentUser!);
    } on OdooException catch (e) {
      return AuthResult.failure(_message(e));
    } on DioException catch (e) {
      return AuthResult.failure(_networkMessage(e));
    }
  }

  @override
  void dispose() {
    _sessionSub?.cancel();
    _authStateController.close();
  }

  // ---------------------------------------------------------------------------
  // Sesi
  // ---------------------------------------------------------------------------

  /// Dipanggil TokenRefreshService (juga oleh modul). Odoo tidak menerbitkan token baru;
  /// yang dikembalikan adalah id sesi yang berlaku, atau null bila sesi sudah berakhir.
  Future<String?> _refreshFor(String token) async {
    try {
      // Sesi yang berakhir memicu auto-logout dari dalam OdooClient.
      final session = await _client.checkSession();
      return session?.token;
    } on DioException catch (e) {
      // Jaringan putus bukan alasan logout; coba lagi nanti.
      debugPrint('[ODOO-AUTH] session check network error: ${e.message}');
      return null;
    } on OdooException catch (e) {
      debugPrint('[ODOO-AUTH] session check failed: $e');
      return null;
    }
  }

  /// Odoo memutar id sesi secara berkala; simpan nilai baru agar `accessToken` tetap cocok.
  Future<void> _onSessionChanged(OdooSession? session) async {
    final user = _currentUser;
    if (session == null || user == null || user.jwt == session.token) return;
    if (user.uid != session.uid.toString()) return;
    _currentUser = user.copyWith(jwt: session.token);
    await _saveUser(_currentUser!);
    _authStateController.add(_currentUser);
  }

  Future<void> _handleAuthExpired() async {
    await signOut();
    final context = rootNavigatorKey.currentContext;
    if (context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session expired. Please login again.'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );
      context.go(AppRoutes.login);
    }
  }

  // ---------------------------------------------------------------------------
  // User
  // ---------------------------------------------------------------------------

  Future<AuthUser> _userFrom(OdooSession session) async {
    String? name = session.name;
    String? email = session.login;
    String? stamp;
    try {
      // session_info hanya membawa login; email ada di res.users.
      final rows = await _client.read(
        'res.users',
        [session.uid],
        fields: ['name', 'login', 'email', 'write_date'],
      );
      if (rows.isNotEmpty) {
        final row = rows.first;
        // Odoo mengirim `false` untuk kolom kosong.
        if (row['name'] is String) name = row['name'] as String;
        if (row['email'] is String && (row['email'] as String).isNotEmpty) {
          email = row['email'] as String;
        } else if (row['login'] is String) {
          email = row['login'] as String;
        }
        if (row['write_date'] is String) stamp = row['write_date'] as String;
      }
    } on OdooException catch (e) {
      debugPrint('[ODOO-AUTH] read profile failed, using session info: $e');
    } on DioException catch (e) {
      debugPrint('[ODOO-AUTH] read profile failed, using session info: ${e.message}');
    }
    // Sesi bisa berganti id selama pembacaan profil; pakai yang terbaru.
    final token = _client.session?.token ?? session.token;
    return AuthUser(
      uid: session.uid.toString(),
      email: email,
      displayName: name,
      // Butuh cookie sesi: ditampilkan lewat UserAvatarImage/OdooImage, bukan URL biasa.
      // `unique` berubah saat profil diubah, sehingga foto baru tidak tertahan cache.
      photoUrl:
          '${_client.imageUrl('res.users', session.uid, field: 'avatar_128')}'
          '${stamp == null ? '' : '?unique=${Uri.encodeQueryComponent(stamp)}'}',
      isEmailVerified: true,
      jwt: token,
    );
  }

  String _message(OdooException e) {
    if (e.isAccessDenied) return 'Login atau kata sandi salah';
    if (e.isSessionExpired) return 'Sesi berakhir, silakan masuk kembali';
    return e.message;
  }

  String _networkMessage(DioException e) {
    debugPrint('[ODOO-AUTH] ${e.type}: ${e.message}');
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return 'Waktu koneksi habis. Silakan coba lagi.';
      case DioExceptionType.connectionError:
        return 'Tidak dapat terhubung ke server Odoo. Periksa ODOO_BASE_URL dan koneksi Anda.';
      default:
        return e.message ?? 'Permintaan ke server gagal';
    }
  }

  Future<void> _loadSavedUser() async {
    try {
      await _client.ready;
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(_isLoggedInKey) ?? false)) return;
      final json = prefs.getString(_savedUserKey);
      if (json == null || json.isEmpty) return;
      final saved = AuthUser.fromJson(jsonDecode(json) as Map<String, dynamic>);
      final session = _client.session;
      if (session == null || session.uid.toString() != saved.uid) {
        // User tersimpan tanpa sesi Odoo yang cocok (mis. berpindah provider): minta login ulang.
        await _clearSavedUser();
        return;
      }
      _currentUser = saved.copyWith(
        jwt: session.token,
        // User yang tersimpan sebelum foto profil didukung belum punya URL foto.
        photoUrl: saved.photoUrl ?? _client.imageUrl('res.users', session.uid, field: 'avatar_128'),
      );
      _authStateController.add(_currentUser);
    } catch (e) {
      debugPrint('[ODOO-AUTH] load saved user failed: $e');
    }
  }

  Future<void> _saveUser(AuthUser user) async {
    final prefs = await SharedPreferences.getInstance();
    final safeUserJson = SecureSessionStore.instance.stripTokenFromUserJson(user.toJson());
    await prefs.setString(_savedUserKey, jsonEncode(safeUserJson));
    await SecureSessionStore.instance.writeAuthToken(user.jwt);
    await prefs.setBool(_isLoggedInKey, true);
  }

  Future<void> _clearSavedUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_savedUserKey);
    await SecureSessionStore.instance.deleteAuthToken();
    await prefs.setBool(_isLoggedInKey, false);
  }
}
