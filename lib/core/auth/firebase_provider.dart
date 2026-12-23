import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:module_interface/module_interface.dart' show SecureSessionStore;
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_interface.dart';
import '../constants/app_info.dart';

/// Implementasi Firebase Auth
/// CATATAN: Untuk menggunakan ini, Anda perlu menambahkan dependencies:
/// - firebase_core
/// - firebase_auth
/// - google_sign_in
///
/// Dan melakukan konfigurasi Firebase di project.
/// Saat ini menggunakan mock implementation untuk demo.
class FirebaseAuthProvider implements BaseAuthService {
  AuthUser? _currentUser;
  final StreamController<AuthUser?> _authStateController =
      StreamController<AuthUser?>.broadcast();

  // Google Sign-In instance (singleton in v7.x)
  GoogleSignIn get _googleSignIn => GoogleSignIn.instance;
  bool _googleSignInInitialized = false;

  // SharedPreferences keys
  static const String _savedUserKey = 'app_saved_user';
  static const String _isLoggedInKey = 'app_is_logged_in';

  static const String _releaseMockDisabledMessage =
      'FirebaseAuthProvider masih berupa mock dan dinonaktifkan pada release build. '
      'Aktifkan firebase_auth atau ubah AUTH_PROVIDER di .env.';

  final bool _isRelease;

  FirebaseAuthProvider({bool? isRelease})
      : _isRelease = isRelease ?? kReleaseMode {
    // Initialize dengan user kosong
    _currentUser = null;
    _authStateController.add(null);
    _initGoogleSignIn();
    // Memuat saved user saat inisialisasi
    _loadSavedUser();
  }

  AuthResult? _guardMockInRelease() {
    if (_isRelease) {
      return AuthResult.failure(_releaseMockDisabledMessage);
    }
    return null;
  }

  Future<void> _initGoogleSignIn() async {
    if (_googleSignInInitialized) return;
    try {
      // serverClientId is required on Android for google_sign_in v7.x
      await _googleSignIn.initialize(
        serverClientId: AppInfo.googleServerClientId,
      );
      _googleSignInInitialized = true;
    } catch (e) {
      // Initialization might fail on some platforms
    }
  }

  /// Memuat user yang tersimpan dari SharedPreferences
  Future<void> _loadSavedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isLoggedIn = prefs.getBool(_isLoggedInKey) ?? false;

      if (isLoggedIn) {
        final savedUserJson = prefs.getString(_savedUserKey);
        if (savedUserJson != null && savedUserJson.isNotEmpty) {
          final userMap = jsonDecode(savedUserJson) as Map<String, dynamic>;
          final token = await SecureSessionStore.instance.readAuthToken();
          _currentUser = AuthUser.fromJson(userMap).copyWith(jwt: token);
          _authStateController.add(_currentUser);
          debugPrint('[AUTH] Loaded saved user: ${_currentUser?.email}');
        }
      }
    } catch (e) {
      debugPrint('[AUTH] Error loading saved user: $e');
    }
  }

  /// Menyimpan user ke SharedPreferences (tanpa JWT) dan JWT ke SecureSessionStore
  Future<void> _saveUser(AuthUser user) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final safeUserJson = SecureSessionStore.instance.stripTokenFromUserJson(user.toJson());
      await prefs.setString(_savedUserKey, jsonEncode(safeUserJson));
      await SecureSessionStore.instance.writeAuthToken(user.jwt);
      await prefs.setBool(_isLoggedInKey, true);
      debugPrint('[AUTH] User saved: ${user.email}');
    } catch (e) {
      debugPrint('[AUTH] Error saving user: $e');
    }
  }

  /// Menghapus user yang tersimpan dari SharedPreferences dan SecureSessionStore saat logout
  Future<void> _clearSavedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_savedUserKey);
      await SecureSessionStore.instance.deleteAuthToken();
      await prefs.setBool(_isLoggedInKey, false);
      debugPrint('[AUTH] Saved user cleared');
    } catch (e) {
      debugPrint('[AUTH] Error clearing saved user: $e');
    }
  }

  @override
  Stream<AuthUser?> get authStateChanges => _authStateController.stream;

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  String? get accessToken => _currentUser?.jwt;

  /// Mock: token Firebase belum dipakai, jadi tidak ada yang perlu diperpanjang.
  @override
  Future<String?> refreshAccessToken() async => _currentUser?.jwt;

  @override
  Future<AuthResult> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final blocked = _guardMockInRelease();
    if (blocked != null) return blocked;
    try {
      // TODO: Implementasi dengan firebase_auth
      // final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
      //   email: email,
      //   password: password,
      // );

      // Mock implementation untuk demo
      await Future.delayed(const Duration(seconds: 1));

      // Simulasi login berhasil
      _currentUser = AuthUser(
        uid: 'firebase_user_${DateTime.now().millisecondsSinceEpoch}',
        email: email,
        displayName: email.split('@').first,
        isEmailVerified: true,
      );

      // Simpan user setelah login berhasil
      await _saveUser(_currentUser!);

      _authStateController.add(_currentUser);
      return AuthResult.success(_currentUser!);
    } catch (e) {
      return AuthResult.failure('Gagal masuk: ${e.toString()}');
    }
  }

  @override
  Future<AuthResult> createUserWithEmailAndPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final blocked = _guardMockInRelease();
    if (blocked != null) return blocked;
    try {
      // TODO: Implementasi dengan firebase_auth
      await Future.delayed(const Duration(seconds: 1));

      _currentUser = AuthUser(
        uid: 'firebase_user_${DateTime.now().millisecondsSinceEpoch}',
        email: email,
        displayName: displayName ?? email.split('@').first,
        isEmailVerified: false,
      );

      // Simpan user setelah registrasi berhasil
      await _saveUser(_currentUser!);

      _authStateController.add(_currentUser);
      return AuthResult.success(_currentUser!);
    } catch (e) {
      return AuthResult.failure('Pendaftaran gagal: ${e.toString()}');
    }
  }

  @override
  Future<AuthResult> signInWithGoogle() async {
    final blocked = _guardMockInRelease();
    if (blocked != null) return blocked;
    try {
      // Ensure Google Sign-In is initialized
      await _initGoogleSignIn();

      // Check if authenticate is supported
      if (!_googleSignIn.supportsAuthenticate()) {
        return AuthResult.failure('Google Sign-In tidak didukung di platform ini');
      }

      // Trigger Google Sign-In flow (v7.x API)
      // Note: In v7.x, authenticate() throws on cancel instead of returning null
      final googleUser = await _googleSignIn.authenticate();

      // Get authentication tokens for Firebase Auth integration
      // final googleAuth = googleUser.authentication;

      // TODO: Use these credentials with Firebase Auth
      // final credential = GoogleAuthProvider.credential(
      //   idToken: googleUser.authentication.idToken,
      // );
      // final userCredential = await FirebaseAuth.instance.signInWithCredential(credential);

      // For now, create user from Google account info
      _currentUser = AuthUser(
        uid: googleUser.id,
        email: googleUser.email,
        displayName: googleUser.displayName,
        photoUrl: googleUser.photoUrl,
        isEmailVerified: true,
        isGoogleLogin: true,
      );

      // Simpan user setelah login Google berhasil
      await _saveUser(_currentUser!);

      _authStateController.add(_currentUser);
      return AuthResult.success(_currentUser!);
    } catch (e) {
      // Handle cancel or other errors
      if (e.toString().contains('canceled') || e.toString().contains('cancelled')) {
        return AuthResult.failure('Login dibatalkan');
      }
      return AuthResult.failure('Gagal masuk dengan Google: ${e.toString()}');
    }
  }

  @override
  Future<void> signOut() async {
    try {
      // Sign out from Google (v7.x API)
      await _googleSignIn.disconnect();
    } catch (e) {
      // Ignore Google sign out errors
    }
    // Hapus saved user dari SharedPreferences
    await _clearSavedUser();

    // TODO: Implementasi dengan firebase_auth
    // await FirebaseAuth.instance.signOut();
    _currentUser = null;
    _authStateController.add(null);
  }

  @override
  Future<AuthResult> sendEmailVerification() async {
    final blocked = _guardMockInRelease();
    if (blocked != null) return blocked;
    try {
      // TODO: Implementasi dengan firebase_auth
      await Future.delayed(const Duration(milliseconds: 500));
      return AuthResult.success(_currentUser ?? AuthUser.empty());
    } catch (e) {
      return AuthResult.failure('Gagal mengirim email verifikasi');
    }
  }

  @override
  Future<AuthResult> sendPasswordResetEmail(String email) async {
    final blocked = _guardMockInRelease();
    if (blocked != null) return blocked;
    try {
      // TODO: Implementasi dengan firebase_auth
      await Future.delayed(const Duration(milliseconds: 500));
      return AuthResult(success: true);
    } catch (e) {
      return AuthResult.failure('Gagal mengirim email pengaturan ulang kata sandi');
    }
  }

  @override
  Future<AuthResult> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final blocked = _guardMockInRelease();
    if (blocked != null) return blocked;
    try {
      // TODO: Implementasi dengan firebase_auth
      // final user = FirebaseAuth.instance.currentUser;
      // final credential = EmailAuthProvider.credential(
      //   email: user!.email!, password: currentPassword,
      // );
      // await user.reauthenticateWithCredential(credential);
      // await user.updatePassword(newPassword);
      await Future.delayed(const Duration(milliseconds: 500));
      return AuthResult(success: true);
    } catch (e) {
      return AuthResult.failure('Gagal mengubah kata sandi: ${e.toString()}');
    }
  }

  @override
  Future<AuthResult> updateProfile({
    String? displayName,
    String? photoUrl,
  }) async {
    try {
      if (_currentUser != null) {
        _currentUser = _currentUser!.copyWith(
          displayName: displayName,
          photoUrl: photoUrl,
        );
        _authStateController.add(_currentUser);
        return AuthResult.success(_currentUser!);
      }
      return AuthResult.failure('Pengguna tidak ditemukan');
    } catch (e) {
      return AuthResult.failure('Gagal memperbarui profil');
    }
  }

  @override
  void dispose() {
    _authStateController.close();
  }
}
