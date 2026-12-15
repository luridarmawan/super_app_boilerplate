import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:module_interface/module_interface.dart' show SecureSessionStore;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'auth_interface.dart';
import 'token_refresh_service.dart';
import '../constants/app_info.dart';
import '../routes/app_router.dart';

/// Implementasi Custom API Auth
/// Gunakan ini untuk backend custom (REST API, GraphQL, dll)
class CustomApiAuthProvider implements BaseAuthService {
  AuthUser? _currentUser;
  final StreamController<AuthUser?> _authStateController =
      StreamController<AuthUser?>.broadcast();

  /// Get current JWT token
  String? get token => _currentUser?.jwt;

  @override
  String? get accessToken => _currentUser?.jwt;

  @override
  Future<String?> refreshAccessToken() => refreshToken();

  // Configuration
  final String? baseUrl;
  final Map<String, String>? headers;

  // Google Sign-In instance (singleton in v7.x)
  GoogleSignIn get _googleSignIn => GoogleSignIn.instance;
  bool _googleSignInInitialized = false;

  static void _log(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }

  /// Generate a cryptographically secure random password for OAuth auto-registered users.
  static String _generateSecurePassword({int length = 24}) {
    const upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    const lower = 'abcdefghijklmnopqrstuvwxyz';
    const digits = '0123456789';
    const symbols = '!@#\$%^&*()-_=+';
    const all = '$upper$lower$digits$symbols';
    final random = Random.secure();

    final chars = <String>[
      upper[random.nextInt(upper.length)],
      lower[random.nextInt(lower.length)],
      digits[random.nextInt(digits.length)],
      symbols[random.nextInt(symbols.length)],
      for (var i = 4; i < length; i++) all[random.nextInt(all.length)],
    ];
    chars.shuffle(random);
    return chars.join();
  }

  // SharedPreferences keys
  static const String _savedUserKey = 'app_saved_user';
  static const String _isLoggedInKey = 'app_is_logged_in';

  CustomApiAuthProvider({
    this.baseUrl,
    this.headers,
  }) {
    _currentUser = null;
    _authStateController.add(null);
    _initGoogleSignIn();
    // Memuat saved user saat inisialisasi
    _loadSavedUser();
    // Setup auto-logout ketika token expired permanently
    _initAutoLogout();
  }

  /// Setup auto-logout via TokenRefreshService
  /// Ketika JWT sudah terlalu lama (too old to refresh),
  /// otomatis signOut dan navigasi ke login screen
  void _initAutoLogout() {
    TokenRefreshService.instance.setOnAuthExpired(() {
      _handleAuthExpired();
    });
  }

  /// Handle permanent auth expiration
  /// Called by TokenRefreshService when JWT is too old to refresh
  Future<void> _handleAuthExpired() async {
    _log('[AUTH] ⚠️ AUTO-LOGOUT: Token expired permanently, signing out...');

    // Sign out (clear session data)
    await signOut();

    // Navigate to login screen via global navigator key
    final context = rootNavigatorKey.currentContext;
    if (context != null && context.mounted) {
      // Show snackbar notification
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session expired. Please login again.'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );
      context.go(AppRoutes.login);
      _log('[AUTH] ✅ AUTO-LOGOUT: Navigated to login screen');
    } else {
      _log('[AUTH] ⚠️ AUTO-LOGOUT: No context available for navigation');
    }
  }

  /// Helper untuk mendeteksi apakah API menggunakan WordPress
  /// Berdasarkan apakah URL mengandung "/wp-json/" atau "rest_route=/jwt-login" atau "rest_route=/simple-jwt-login"
  bool _isWordPressApi(String url) {
    return url.contains('/wp-json/') ||
           url.contains('rest_route=/jwt-login') ||
           url.contains('rest_route=/simple-jwt-login');
  }

  /// Mendapatkan base URL dari login URL untuk WordPress API
  /// Contoh: "https://example.com/wp-json/jwt-login/v1/auth" -> "https://example.com"
  String _getWordPressBaseUrl(String loginUrl) {
    final wpJsonIndex = loginUrl.indexOf('/wp-json/');
    if (wpJsonIndex > 0) {
      return loginUrl.substring(0, wpJsonIndex);
    }
    return loginUrl;
  }

  /// Fetch user profile dari WordPress REST API
  /// Endpoint: /wp-json/wp/v2/users/me
  /// Response fields: id, name, avatar_urls.48
  Future<void> _fetchWordPressUserProfile(String jwt) async {
    try {
      final loginUrl = AppInfo.authLoginUrl;
      final baseUrl = _getWordPressBaseUrl(loginUrl);
      final userMeUrl = '$baseUrl/wp-json/wp/v2/users/me';

      _log('[AUTH-WP] Fetching WordPress user profile: $userMeUrl');

      final dio = Dio();
      final response = await dio.get(
        userMeUrl,
        options: Options(
          headers: {
            'Authorization': 'Bearer $jwt',
            'Accept': 'application/json',
            ...?headers,
          },
        ),
      );

      _log('[AUTH-WP] Response Status: ${response.statusCode}');

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        final wpData = response.data as Map<String, dynamic>;

        // Extract data dari WordPress user profile
        // Mapping:
        // - id -> uid
        // - name -> displayName
        // - avatar_urls.48 -> photoUrl
        final wpUserId = wpData['id']?.toString();
        final wpDisplayName = wpData['name']?.toString();
        String? wpAvatarUrl;

        // Extract avatar URL dari avatar_urls.48
        if (wpData['avatar_urls'] is Map<String, dynamic>) {
          final avatarUrls = wpData['avatar_urls'] as Map<String, dynamic>;
          wpAvatarUrl = avatarUrls['48']?.toString() ??
                        avatarUrls['96']?.toString() ??
                        avatarUrls['24']?.toString();
        }

        // Update current user dengan data dari WordPress
        if (_currentUser != null) {
          // Jika user login via Google dan sudah punya photo URL dari Google,
          // jangan overwrite dengan WordPress Gravatar avatar
          final shouldKeepGooglePhoto = _currentUser!.isGoogleLogin &&
              _currentUser!.photoUrl != null &&
              _currentUser!.photoUrl!.isNotEmpty;

          final finalPhotoUrl = shouldKeepGooglePhoto
              ? _currentUser!.photoUrl  // Keep Google profile photo
              : (wpAvatarUrl ?? _currentUser!.photoUrl);  // Use WP avatar

          _currentUser = _currentUser!.copyWith(
            uid: wpUserId ?? _currentUser!.uid,
            displayName: wpDisplayName ?? _currentUser!.displayName,
            photoUrl: finalPhotoUrl,
          );

          _log('[AUTH-WP] Updated user with WordPress profile (uid: ${_currentUser!.uid})');
        }
      } else {
        _log('[AUTH-WP] WARNING: Could not fetch WordPress user profile (status: ${response.statusCode})');
      }
    } on DioException catch (e) {
      _log('[AUTH-WP] DIO ERROR fetching WordPress user profile: ${e.type} (status: ${e.response?.statusCode})');
      // Non-fatal error, jangan throw exception
    } catch (e) {
      _log('[AUTH-WP] ERROR fetching WordPress user profile: $e');
      // Non-fatal error, jangan throw exception
    }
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
          _log('[AUTH] Loaded saved user (uid: ${_currentUser?.uid})');
        }
      }
    } catch (e) {
      _log('[AUTH] Error loading saved user: $e');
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
      _log('[AUTH] User saved (uid: ${user.uid})');
    } catch (e) {
      _log('[AUTH] Error saving user: $e');
    }
  }

  /// Menghapus user dari SharedPreferences dan JWT dari SecureSessionStore saat logout
  Future<void> _clearSavedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_savedUserKey);
      await SecureSessionStore.instance.deleteAuthToken();
      await prefs.setBool(_isLoggedInKey, false);
      _log('[AUTH] Saved user cleared');
    } catch (e) {
      _log('[AUTH] Error clearing saved user: $e');
    }
  }

  @override
  Stream<AuthUser?> get authStateChanges => _authStateController.stream;

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  Future<AuthResult> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      _log('[AUTH] >>> Starting Email/Password Login');

      // Get login URL directly from AppInfo
      final loginUrl = AppInfo.authLoginUrl;
      final contentType = AppInfo.authLoginContentType;
      _log('[AUTH] POST URL: $loginUrl (Content-Type: $contentType)');

      // Prepare request data based on content type
      final dio = Dio();
      final Map<String, dynamic> requestData = {
        AppInfo.authUsernameFieldName: email,
        AppInfo.authPasswordFieldName: password,
      };
      _log('[AUTH] Request payload keys: ${requestData.keys.toList()}');

      final response = await dio.post(
        loginUrl,
        options: Options(
          headers: {
            'Content-Type': contentType,
            ...?headers,
          },
          // For form-urlencoded, Dio needs this to encode properly
          contentType: contentType,
        ),
        data: requestData,
      );

      _log('[AUTH] Response Status Code: ${response.statusCode}');

      // Handle error responses
      if (response.statusCode != 200) {
        final errorData = response.data;
        _log('[AUTH] ERROR: Non-200 status code received (${response.statusCode})');

        String errorMessage = 'Login failed';

        if (errorData is Map<String, dynamic>) {
          // Try to extract error message from response
          // Support various field names: message, msg, error, detail
          errorMessage = errorData['message']?.toString() ??
              errorData['msg']?.toString() ??
              errorData['error']?.toString() ??
              errorData['detail']?.toString() ??
              'Login failed: ${response.statusCode}';
          _log('[AUTH] Extracted error message: $errorMessage');
        }

        return AuthResult.failure(errorMessage);
      }

      // Parse response data
      if (response.data == null) {
        _log('[AUTH] ERROR: response.data is null!');
        return AuthResult.failure('Server response is null');
      }

      if (response.data is! Map<String, dynamic>) {
        _log('[AUTH] ERROR: response.data is not a Map (${response.data.runtimeType})');
        return AuthResult.failure('Invalid server response format');
      }

      final responseData = response.data as Map<String, dynamic>;
      _log('[AUTH] Response keys: ${responseData.keys.toList()}');

      // Extract user data (adapt based on your API response structure)
      // Common response structures:
      // 1. { user: {...}, token: "..." }
      // 2. { data: { user: {...}, token: "..." } }
      // 3. { id: ..., email: ..., name: ..., token: "..." }

      Map<String, dynamic>? userData;
      String? accessToken; // ignore: unused_local_variable
      String? refreshToken; // ignore: unused_local_variable

      // check response data, jika json dan memiliki field "code", check value-nya
      // code 0 atau 200 artinya success
      if (responseData.containsKey('code')) {
        if (responseData['code'] != 0 && responseData['code'] != 200) {
          // Support both 'message' and 'msg' field names
          final errorMsg = responseData['message']?.toString() ??
              responseData['msg']?.toString() ??
              'Login failed';
          _log('[AUTH] Code ${responseData['code']} indicates failure: $errorMsg');
          return AuthResult.failure(errorMsg);
        }
      }

      // Handle different API response structures
      if (responseData.containsKey('user')) {
        userData = responseData['user'] as Map<String, dynamic>?;
        accessToken = responseData['token']?.toString() ??
                      responseData['access_token']?.toString();
        refreshToken = responseData['refresh_token']?.toString();
      } else if (responseData.containsKey('data')) {
        final data = responseData['data'];
        if (data is Map<String, dynamic>) {
          userData = data['user'] as Map<String, dynamic>? ?? data;
          accessToken = data['token']?.toString() ??
                        data['access_token']?.toString();
          refreshToken = data['refresh_token']?.toString();
        } else {
          userData = responseData;
        }
      } else {
        // Assume the response is the user data itself
        userData = responseData;
        accessToken = responseData['token']?.toString() ??
                      responseData['access_token']?.toString();
        refreshToken = responseData['refresh_token']?.toString();
      }

      // Build display name from available fields
      String? displayName = userData?['name']?.toString() ??
                            userData?['display_name']?.toString() ??
                            userData?['full_name']?.toString();

      // If no direct name field, try combining first_name and last_name
      if (displayName == null || displayName.isEmpty) {
        final firstName = userData?['first_name']?.toString() ?? '';
        final lastName = userData?['last_name']?.toString() ?? '';
        final combinedName = '$firstName $lastName'.trim();
        if (combinedName.isNotEmpty) {
          displayName = combinedName;
        }
      }

      // Fallback to email prefix if no name found
      displayName ??= email.split('@').first;

      // Build user ID
      final uid = userData?['id']?.toString() ??
                  userData?['uid']?.toString() ??
                  'user_${DateTime.now().millisecondsSinceEpoch}';

      // Create AuthUser from response
      _currentUser = AuthUser(
        uid: uid,
        email: userData?['email']?.toString() ?? email,
        displayName: displayName,
        photoUrl: userData?['photo_url']?.toString() ??
                  userData?['avatar']?.toString() ??
                  userData?['picture']?.toString(),
        isEmailVerified: userData?['email_verified'] == true ||
                         userData?['is_verified'] == true,
        isGoogleLogin: false,
        jwt: responseData['jwt']?.toString() ??
             responseData['token']?.toString() ??
             responseData['access_token']?.toString() ??
             (responseData['data'] is Map ? responseData['data']['jwt']?.toString() : null) ??
             (responseData['data'] is Map ? responseData['data']['token']?.toString() : null) ??
             (responseData['data'] is Map ? responseData['data']['access_token']?.toString() : null),
      );

      _log(
        '[AUTH] <<< LOGIN SUCCESS (uid: ${_currentUser!.uid}, '
        'hasJwt: ${_currentUser!.jwt != null && _currentUser!.jwt!.isNotEmpty})',
      );

      // Jika WordPress API terdeteksi, fetch user profile untuk data yang lebih lengkap
      if (_isWordPressApi(loginUrl) && _currentUser!.jwt != null) {
        _log('[AUTH] WordPress API detected, fetching user profile...');
        await _fetchWordPressUserProfile(_currentUser!.jwt!);
      }

      // Save user after successful login (dan setelah WordPress profile di-fetch jika applicable)
      await _saveUser(_currentUser!);

      _authStateController.add(_currentUser);
      return AuthResult.success(_currentUser!);
    } on DioException catch (e) {
      _log('[AUTH] DIO EXCEPTION: ${e.type} (status: ${e.response?.statusCode}, uri: ${e.requestOptions.uri})');

      String errorMessage;
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        errorMessage = 'Koneksi timeout. Silakan coba lagi.';
      } else if (e.type == DioExceptionType.connectionError) {
        errorMessage = 'Tidak dapat terhubung ke server. Periksa koneksi internet Anda.';
      } else if (e.response != null) {
        // Try to extract error message from response
        final data = e.response?.data;

        if (data is Map<String, dynamic>) {
          // Support various field names: message, msg, error, detail
          errorMessage = data['message']?.toString() ??
              data['msg']?.toString() ??
              data['error']?.toString() ??
              data['detail']?.toString() ??
              'Login failed';
        } else if (data is String) {
          errorMessage = data.isNotEmpty ? data : 'Login failed: ${e.response?.statusCode}';
        } else {
          errorMessage = 'Login failed: ${e.response?.statusCode}';
        }
      } else {
        errorMessage = 'Login failed: ${e.message}';
      }

      _log('[AUTH] Login failed: $errorMessage');
      return AuthResult.failure(errorMessage);
    } catch (e) {
      _log('[AUTH] GENERAL EXCEPTION during login: ${e.runtimeType}');
      return AuthResult.failure('Login gagal: ${e.toString()}');
    }
  }

  @override
  Future<AuthResult> createUserWithEmailAndPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    try {
      final registerUrl = AppInfo.authRegisterUrl.trim();
      final uri = Uri.tryParse(registerUrl);
      if (registerUrl.isEmpty ||
          uri == null ||
          !(uri.isScheme('http') || uri.isScheme('https'))) {
        _log('[AUTH-REG] ERROR: AUTH_REGISTER_URL is not configured');
        return AuthResult.failure(
          'URL registrasi belum dikonfigurasi (AUTH_REGISTER_URL)',
        );
      }

      final trimmedEmail = email.trim();
      final resolvedName = (displayName != null && displayName.trim().isNotEmpty)
          ? displayName.trim()
          : trimmedEmail.split('@').first;

      final payload = <String, dynamic>{
        AppInfo.authUsernameFieldName: trimmedEmail,
        'email': trimmedEmail,
        AppInfo.authPasswordFieldName: password,
        'password': password,
        'name': resolvedName,
        'display_name': resolvedName,
        'user_login': trimmedEmail.split('@').first,
        if (AppInfo.authKey.isNotEmpty) 'AUTH_CODE': AppInfo.authKey,
      };

      _log('[AUTH-REG] POST $registerUrl (keys: ${payload.keys.toList()})');

      final dio = Dio();
      final response = await dio.post(
        registerUrl,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            ...?headers,
          },
          contentType: 'application/json',
          validateStatus: (status) => status != null && status < 500,
        ),
        data: payload,
      );

      _log('[AUTH-REG] Response status: ${response.statusCode}');

      if (response.statusCode != 200 && response.statusCode != 201) {
        final data = response.data;
        String errorMessage = 'Registrasi gagal (${response.statusCode})';
        if (data is Map<String, dynamic>) {
          errorMessage = data['message']?.toString() ??
              data['msg']?.toString() ??
              data['error']?.toString() ??
              (data['data'] is Map ? data['data']['message']?.toString() : null) ??
              errorMessage;
        }
        return AuthResult.failure(errorMessage);
      }

      if (response.data is! Map<String, dynamic>) {
        return AuthResult.failure('Format respons server tidak valid');
      }

      final responseData = response.data as Map<String, dynamic>;
      if (responseData['success'] == false ||
          (responseData.containsKey('code') &&
              responseData['code'] != 0 &&
              responseData['code'] != 200 &&
              responseData['code'] != 201)) {
        final errorMessage = responseData['message']?.toString() ??
            responseData['msg']?.toString() ??
            (responseData['data'] is Map
                ? responseData['data']['message']?.toString()
                : null) ??
            'Registrasi gagal';
        return AuthResult.failure(errorMessage);
      }

      final nestedData = responseData['data'] is Map<String, dynamic>
          ? responseData['data'] as Map<String, dynamic>
          : null;
      final userData = responseData['user'] is Map<String, dynamic>
          ? responseData['user'] as Map<String, dynamic>
          : (nestedData?['user'] is Map<String, dynamic>
              ? nestedData!['user'] as Map<String, dynamic>
              : nestedData ?? responseData);

      final jwt = responseData['jwt']?.toString() ??
          responseData['token']?.toString() ??
          responseData['access_token']?.toString() ??
          nestedData?['jwt']?.toString() ??
          nestedData?['token']?.toString() ??
          nestedData?['access_token']?.toString();

      // If registration succeeded without returning a JWT and login URL is configured,
      // sign in automatically to obtain an authenticated session.
      if ((jwt == null || jwt.isEmpty) && AppInfo.authLoginUrl.isNotEmpty) {
        return await signInWithEmailAndPassword(
          email: trimmedEmail,
          password: password,
        );
      }

      _currentUser = AuthUser(
        uid: userData['id']?.toString() ??
            userData['uid']?.toString() ??
            responseData['id']?.toString() ??
            'user_${DateTime.now().millisecondsSinceEpoch}',
        email: userData['email']?.toString() ?? trimmedEmail,
        displayName: userData['name']?.toString() ??
            userData['display_name']?.toString() ??
            resolvedName,
        photoUrl: userData['photo_url']?.toString() ??
            userData['avatar']?.toString() ??
            userData['picture']?.toString(),
        isEmailVerified: userData['email_verified'] == true ||
            userData['is_verified'] == true,
        isGoogleLogin: false,
        jwt: jwt,
      );

      if (_isWordPressApi(registerUrl) && _currentUser!.jwt != null) {
        await _fetchWordPressUserProfile(_currentUser!.jwt!);
      }

      await _saveUser(_currentUser!);
      _authStateController.add(_currentUser);
      return AuthResult.success(_currentUser!);
    } on DioException catch (e) {
      _log('[AUTH-REG] DIO ERROR: ${e.type} (status: ${e.response?.statusCode})');
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        return AuthResult.failure('Koneksi timeout. Silakan coba lagi.');
      }
      if (e.type == DioExceptionType.connectionError) {
        return AuthResult.failure(
          'Tidak dapat terhubung ke server. Periksa koneksi internet Anda.',
        );
      }
      final data = e.response?.data;
      if (data is Map<String, dynamic>) {
        final msg = data['message']?.toString() ??
            data['msg']?.toString() ??
            data['error']?.toString();
        if (msg != null && msg.isNotEmpty) {
          return AuthResult.failure(msg);
        }
      }
      return AuthResult.failure('Registrasi gagal: ${e.message}');
    } catch (e) {
      _log('[AUTH-REG] ERROR: ${e.runtimeType}');
      return AuthResult.failure('Registrasi gagal: ${e.toString()}');
    }
  }

  /// Register user baru via Simple JWT Login Register API
  /// Digunakan untuk auto-create user saat Google Sign-In jika user belum terdaftar
  /// Endpoint: AppInfo.authRegisterUrl (AUTH_REGISTER_URL di .env)
  /// Docs: https://simplejwtlogin.com/docs/register-user
  ///
  /// Returns JWT token jika registrasi berhasil dan plugin di-setting "Force login after register"
  /// Returns null jika registrasi gagal
  Future<String?> _registerUserForGoogle({
    required String email,
    String? displayName,
    String? firstName,
    String? lastName,
    String? photoUrl,
  }) async {
    try {
      final registerUrl = AppInfo.authRegisterUrl;
      if (registerUrl.isEmpty) {
        _log('[GAUTH-REG] ERROR: AUTH_REGISTER_URL is empty');
        return null;
      }

      _log('[GAUTH-REG] >>> Auto-registering new user via $registerUrl');

      // Generate a cryptographically secure random password for Google OAuth users.
      // User logs in via Google OAuth, so this password is never used directly.
      final randomPassword = _generateSecurePassword();

      // Build request payload sesuai dokumentasi Simple JWT Login
      // Required: email, password
      // Optional: display_name, first_name, last_name, nickname, user_login
      final Map<String, dynamic> payload = {
        'email': email,
        'password': randomPassword,
        'AUTH_CODE': AppInfo.authKey,
      };

      // Tambahkan optional fields jika tersedia
      if (displayName != null && displayName.isNotEmpty) {
        payload['display_name'] = displayName;
        payload['nickname'] = displayName;
      }

      // Parse first_name dan last_name dari displayName jika tidak diberikan
      final effectiveFirstName = firstName ?? (displayName?.split(' ').first);
      final effectiveLastName = lastName ?? (displayName != null && displayName.contains(' ')
          ? displayName.split(' ').skip(1).join(' ')
          : null);

      if (effectiveFirstName != null && effectiveFirstName.isNotEmpty) {
        payload['first_name'] = effectiveFirstName;
      }
      if (effectiveLastName != null && effectiveLastName.isNotEmpty) {
        payload['last_name'] = effectiveLastName;
      }

      // User login menggunakan bagian sebelum @ dari email
      payload['user_login'] = email.split('@').first;

      _log('[GAUTH-REG] Payload keys: ${payload.keys.toList()}');

      final dio = Dio();
      final response = await dio.post(
        registerUrl,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            ...?headers,
          },
          contentType: 'application/json',
          // Don't throw on non-2xx status codes, handle manually
          validateStatus: (status) => status != null && status < 500,
        ),
        data: payload,
      );

      _log('[GAUTH-REG] Response Status: ${response.statusCode}');

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        final responseData = response.data as Map<String, dynamic>;

        // Check if registration was successful
        // Response format: { success: true, id: ..., message: "...", user: {...}, jwt: "..." }
        if (responseData['success'] == true) {
          _log('[GAUTH-REG] <<< User registered successfully (id: ${responseData['id']})');

          // Return JWT jika tersedia (jika plugin di-set "Force login after register")
          final jwt = responseData['jwt']?.toString();
          if (jwt != null && jwt.isNotEmpty) {
            _log('[GAUTH-REG] JWT received (${jwt.length} chars)');
          }
          return jwt;
        } else {
          final errorMsg = responseData['message']?.toString() ??
              (responseData['data'] is Map ? responseData['data']['message']?.toString() : null) ??
              'Registration failed';
          _log('[GAUTH-REG] ERROR: $errorMsg');
          return null;
        }
      } else {
        _log('[GAUTH-REG] ERROR: Unexpected response status ${response.statusCode}');
        return null;
      }
    } on DioException catch (e) {
      _log('[GAUTH-REG] DIO ERROR: ${e.type} (status: ${e.response?.statusCode})');
      return null;
    } catch (e) {
      _log('[GAUTH-REG] ERROR: ${e.runtimeType}');
      return null;
    }
  }

  /// Verifikasi Google ID token ke backend
  /// Dipisah dari signInWithGoogle agar bisa di-retry setelah auto-register
  Future<Response> _verifyGoogleToken({
    required String idToken,
    required String apiUrl,
  }) async {
    final dio = Dio();
    return await dio.post(
      apiUrl,
      options: Options(
        headers: {
          'Accept': 'application/json',
          ...?headers,
        },
        contentType: 'application/json',
      ),
      // Send both 'token' and 'id_token' for maximum compatibility with WP plugins
      data: {
        AppInfo.authTokenName: idToken,
        'id_token': idToken,
      },
    );
  }

  /// Parse response data dari Google OAuth verification dan buat AuthUser
  AuthResult _parseGoogleAuthResponse({
    required dynamic responseData,
    required GoogleSignInAccount googleUser,
  }) {
    // Some APIs return data directly, some wrap in 'data' or 'user'
    Map<String, dynamic>? userData;
    if (responseData is Map<String, dynamic>) {
      userData = responseData['user'] as Map<String, dynamic>? ??
                 responseData['data'] as Map<String, dynamic>? ??
                 responseData;
    }

    if (userData == null) {
      _log('[GAUTH] ERROR: No user data in response');
      return AuthResult.failure('Data user tidak ditemukan dalam response');
    }

    // Extract JWT token - check multiple possible locations
    String? jwtToken;
    if (responseData is Map<String, dynamic>) {
      // Try root level first
      jwtToken = responseData['jwt']?.toString() ??
                 responseData['token']?.toString();

      // Try inside 'data' object (common structure: {success: true, data: {jwt: ...}})
      if (jwtToken == null && responseData['data'] is Map) {
        final dataMap = responseData['data'] as Map<String, dynamic>;
        jwtToken = dataMap['jwt']?.toString() ??
                   dataMap['token']?.toString() ??
                   dataMap['access_token']?.toString();
      }
    }

    _log('[GAUTH] Extracted JWT: ${jwtToken != null ? "(${jwtToken.length} chars)" : "null"}');

    _currentUser = AuthUser(
      uid: userData['id']?.toString() ??
           userData['uid']?.toString() ??
           googleUser.id,
      email: userData['email']?.toString() ??
             userData['user_email']?.toString() ??
             googleUser.email,
      displayName: userData['name']?.toString() ??
                   userData['display_name']?.toString() ??
                   googleUser.displayName,
      // Untuk Google login, prioritaskan foto dari Google profile
      // karena lebih relevan daripada Gravatar/WordPress avatar
      photoUrl: googleUser.photoUrl ??
                userData['picture']?.toString() ??
                userData['avatar']?.toString(),
      isEmailVerified: userData['email_verified'] == true || userData['is_verified'] == true,
      isGoogleLogin: true,
      jwt: jwtToken,
    );

    return AuthResult.success(_currentUser!);
  }

  @override
  Future<AuthResult> signInWithGoogle() async {
    try {
      _log('[GAUTH] >>> Starting Google Sign-In');

      // Ensure Google Sign-In is initialized
      await _initGoogleSignIn();

      // Check if authenticate is supported
      if (!_googleSignIn.supportsAuthenticate()) {
        _log('[GAUTH] ERROR: Not supported on this platform');
        return AuthResult.failure('Google Sign-In tidak didukung di platform ini');
      }

      // Trigger Google Sign-In flow (v7.x API)
      final googleUser = await _googleSignIn.authenticate();

      // Get authentication tokens for backend verification
      final googleAuth = googleUser.authentication;
      final idToken = googleAuth.idToken;

      if (idToken == null) {
        _log('[GAUTH] ERROR: ID Token is null');
        return AuthResult.failure('Gagal mendapatkan ID Token dari Google');
      }
      _log('[GAUTH] Token obtained (${idToken.length} chars)');

      // Send idToken to backend API for verification
      final apiUrl = AppInfo.authGoogleVerificationUrl;
      _log('[GAUTH] POST $apiUrl');

      Response response;
      bool isRetryAfterRegister = false;

      try {
        // Attempt 1: Verify Google token (user might already exist)
        response = await _verifyGoogleToken(idToken: idToken, apiUrl: apiUrl);
      } on DioException catch (e) {
        // Jika error karena user tidak terdaftar, coba auto-register
        _log('[GAUTH] First attempt failed: status ${e.response?.statusCode}');

        // Cek apakah error ini menunjukkan user belum terdaftar
        // Biasanya status 403, 404, atau 400 dengan pesan terkait user tidak ditemukan
        final shouldAutoRegister = _shouldAttemptAutoRegister(e);

        if (!shouldAutoRegister) {
          // Re-throw jika bukan masalah user tidak terdaftar
          rethrow;
        }

        _log('[GAUTH] User not found, attempting auto-registration...');

        // Auto-register user
        final regJwt = await _registerUserForGoogle(
          email: googleUser.email,
          displayName: googleUser.displayName,
          photoUrl: googleUser.photoUrl,
        );

        if (regJwt != null) {
          _log('[GAUTH] Registration returned JWT');
        }

        _log('[GAUTH] Retrying Google token verification after registration...');

        // Attempt 2: Retry verification setelah user di-register
        try {
          response = await _verifyGoogleToken(idToken: idToken, apiUrl: apiUrl);
          isRetryAfterRegister = true;
        } on DioException catch (retryError) {
          _log('[GAUTH] Retry also failed: ${retryError.response?.statusCode}');

          // Jika retry juga gagal tapi kita punya JWT dari registrasi, gunakan itu
          if (regJwt != null) {
            _log('[GAUTH] Using JWT from registration response');
            _currentUser = AuthUser(
              uid: 'user_${DateTime.now().millisecondsSinceEpoch}',
              email: googleUser.email,
              displayName: googleUser.displayName,
              photoUrl: googleUser.photoUrl,
              isEmailVerified: true,
              isGoogleLogin: true,
              jwt: regJwt,
            );

            // Fetch WordPress profile if applicable
            if (_isWordPressApi(apiUrl) && _currentUser!.jwt != null) {
              _log('[GAUTH] WordPress API detected, fetching user profile...');
              await _fetchWordPressUserProfile(_currentUser!.jwt!);
            }

            await _saveUser(_currentUser!);
            _authStateController.add(_currentUser);
            return AuthResult.success(_currentUser!);
          }

          // Jika tidak ada JWT dari registrasi dan retry gagal, throw error
          rethrow;
        }
      }

      _log('[GAUTH] Response status: ${response.statusCode}');
      if (isRetryAfterRegister) {
        _log('[GAUTH] (This was after auto-registration)');
      }

      if (response.statusCode != 200) {
        _log('[GAUTH] ERROR: Backend returned ${response.statusCode}');
        return AuthResult.failure('Verifikasi token gagal: ${response.statusCode}.');
      }

      // Parse response dan buat AuthUser
      final result = _parseGoogleAuthResponse(
        responseData: response.data,
        googleUser: googleUser,
      );

      if (!result.success) {
        return result;
      }

      _log(
        '[GAUTH] <<< Success (uid: ${_currentUser!.uid}, '
        'hasJwt: ${_currentUser!.jwt != null && _currentUser!.jwt!.isNotEmpty})',
      );

      // Jika WordPress API terdeteksi, fetch user profile untuk data yang lebih lengkap
      if (_isWordPressApi(apiUrl) && _currentUser!.jwt != null) {
        _log('[GAUTH] WordPress API detected, fetching user profile...');
        await _fetchWordPressUserProfile(_currentUser!.jwt!);
      }

      // Simpan user setelah login Google berhasil (dan setelah WordPress profile di-fetch jika applicable)
      await _saveUser(_currentUser!);

      _authStateController.add(_currentUser);
      return AuthResult.success(_currentUser!);
    } on DioException catch (e) {
      _log('[GAUTH] DIO EXCEPTION: ${e.type} (status: ${e.response?.statusCode}, uri: ${e.requestOptions.uri})');

      if (e.response != null) {
        final responseData = e.response?.data;
        String errorMessage = 'Verifikasi token gagal. (${e.response?.statusCode})';

        if (responseData is Map<String, dynamic>) {
          errorMessage = responseData['message']?.toString() ??
                         responseData['msg']?.toString() ??
                         responseData['error']?.toString() ??
                         errorMessage;
        }

        _log('[GAUTH] Extracted Message: $errorMessage');
        return AuthResult.failure(errorMessage);
      }

      return AuthResult.failure('Koneksi ke server gagal: ${e.message}');
    } catch (e) {
      _log('[GAUTH] EXCEPTION: ${e.runtimeType}');

      // Handle cancel or other errors
      if (e.toString().contains('canceled') || e.toString().contains('cancelled')) {
        return AuthResult.failure('Login dibatalkan');
      }
      return AuthResult.failure('Login Google gagal: ${e.toString()}');
    }
  }

  /// Menentukan apakah error dari OAuth verification menunjukkan user belum terdaftar
  /// sehingga perlu auto-register
  ///
  /// Simple JWT Login response format ketika gagal:
  /// { "success": false, "data": { "message": "Wrong user credentials.", "errorCode": 74 } }
  bool _shouldAttemptAutoRegister(DioException e) {
    final statusCode = e.response?.statusCode;
    final responseData = e.response?.data;

    _log('[GAUTH] Checking if auto-register should be attempted (status: $statusCode)');

    // Status codes yang menunjukkan user tidak ditemukan
    // 403: Forbidden (user not found in WP)
    // 404: Not found
    // 400: Bad request (bisa berarti user tidak ada)
    if (statusCode == null) return false;

    // Jika status code 5xx, jangan coba register (server error)
    if (statusCode >= 500) return false;

    // Cek pesan error untuk memastikan ini masalah user tidak ditemukan
    if (responseData is Map<String, dynamic>) {
      // Extract error message - handle nested Simple JWT Login format
      // Format: { success: false, data: { message: "...", errorCode: N } }
      String message = '';
      int? errorCode;

      // Cek nested data.message (format Simple JWT Login)
      if (responseData['data'] is Map<String, dynamic>) {
        final dataMap = responseData['data'] as Map<String, dynamic>;
        message = dataMap['message']?.toString().toLowerCase() ?? '';
        errorCode = dataMap['errorCode'] is int
            ? dataMap['errorCode'] as int
            : int.tryParse(dataMap['errorCode']?.toString() ?? '');
      }

      // Fallback ke root level message jika nested message kosong
      if (message.isEmpty) {
        message = (responseData['message']?.toString() ??
                   responseData['msg']?.toString() ??
                   responseData['error']?.toString() ??
                   '')
            .toLowerCase();
      }

      _log('[GAUTH] Auto-register check (errorCode: $errorCode)');

      // Simple JWT Login errorCode 74 = "Wrong user credentials"
      // Ini terjadi ketika user tidak ditemukan di WordPress saat OAuth
      if (errorCode == 74) {
        _log('[GAUTH] Matched errorCode 74 → will attempt auto-register');
        return true;
      }

      // Keyword yang menunjukkan user tidak terdaftar
      final userNotFoundKeywords = [
        'wrong user credentials',
        'user not found',
        'user_not_found',
        'user does not exist',
        'user not exist',
        'no user',
        'not registered',
        'tidak terdaftar',
        'tidak ditemukan',
        'invalid user',
        'user is not registered',
        'could not find user',
        'unable to find user',
      ];

      for (final keyword in userNotFoundKeywords) {
        if (message.contains(keyword)) {
          _log('[GAUTH] Matched keyword "$keyword" → will attempt auto-register');
          return true;
        }
      }
    }

    // Untuk status 403 dan 404, coba register meskipun pesan tidak cocok
    // karena ini umumnya menunjukkan user tidak ada
    if (statusCode == 403 || statusCode == 404) {
      _log('[GAUTH] Status $statusCode suggests user not found → will attempt auto-register');
      return true;
    }

    _log('[GAUTH] No auto-register indicators found');
    return false;
  }

  /// Refresh expired JWT token
  /// Uses AppInfo.authRefreshTokenUrl and AppInfo.authRefreshTokenMethod
  /// URL can contain {JWT} placeholder which will be replaced with current token
  ///
  /// This method delegates to TokenRefreshService for the actual refresh,
  /// but handles updating the local user state.
  Future<String?> refreshToken() async {
    // Delegate to TokenRefreshService
    final currentJwt = _currentUser?.jwt;
    final newJwt = await TokenRefreshService.instance.refreshToken(currentJwt: currentJwt);

    if (newJwt != null && _currentUser != null) {
      // Update current user with new JWT
      _currentUser = _currentUser!.copyWith(jwt: newJwt);

      // Save updated user to SharedPreferences
      await _saveUser(_currentUser!);

      // Notify listeners
      _authStateController.add(_currentUser);

      _log('[AUTH-REFRESH] Local user state updated with new JWT');
    }

    return newJwt;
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

    _currentUser = null;
    _authStateController.add(null);
  }

  @override
  Future<AuthResult> sendEmailVerification() async {
    try {
      await Future.delayed(const Duration(milliseconds: 500));
      return AuthResult.success(_currentUser ?? AuthUser.empty());
    } catch (e) {
      return AuthResult.failure('Gagal mengirim email verifikasi');
    }
  }

  @override
  Future<AuthResult> sendPasswordResetEmail(String email) async {
    try {
      final forgotPasswordUrl = AppInfo.authForgotPasswordUrl;
      _log('[AUTH] >>> Starting Password Reset Request: $forgotPasswordUrl');

      final dio = Dio();
      final Map<String, dynamic> payload = {
        'email': email,
        'AUTH_CODE': AppInfo.authKey,
      };
      _log('[AUTH] Request payload keys: ${payload.keys.toList()}');

      final response = await dio.post(
        forgotPasswordUrl,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            ...?headers,
          },
          contentType: 'application/json',
        ),
        data: payload,
      );

      _log('[AUTH] Password reset response status: ${response.statusCode}');

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        final responseData = response.data as Map<String, dynamic>;

        // Handle success based on 'success' flag or 'code'
        bool isSuccess = responseData['success'] == true ||
                        responseData['code'] == 0 ||
                        responseData['code'] == 200;

        if (isSuccess) {
          _log('[AUTH] <<< PASSWORD RESET REQUEST SUCCESS');
          return AuthResult(success: true);
        } else {
          final errorMessage = responseData['message']?.toString() ??
                             responseData['msg']?.toString() ??
                             'Gagal mengirim email reset password';
          _log('[AUTH] <<< PASSWORD RESET REQUEST FAILED: $errorMessage');
          return AuthResult.failure(errorMessage);
        }
      } else {
        _log('[AUTH] ERROR: Unexpected response status ${response.statusCode}');
        return AuthResult.failure('Gagal mengirim email reset password (Status: ${response.statusCode})');
      }
    } on DioException catch (e) {
      _log('[AUTH] DIO EXCEPTION in sendPasswordResetEmail: ${e.type} (status: ${e.response?.statusCode})');

      String errorMessage = 'Gagal mengirim email reset password';
      if (e.response?.data is Map<String, dynamic>) {
        errorMessage = e.response?.data['message']?.toString() ??
                       e.response?.data['msg']?.toString() ??
                       errorMessage;
      }
      return AuthResult.failure(errorMessage);
    } catch (e) {
      _log('[AUTH] GENERAL EXCEPTION in sendPasswordResetEmail: ${e.runtimeType}');
      return AuthResult.failure('Gagal mengirim email reset password: ${e.toString()}');
    }
  }

  @override
  Future<AuthResult> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final changePasswordUrl = AppInfo.authResetPasswordUrl;
      if (changePasswordUrl.isEmpty) {
        _log('[AUTH] ERROR: AUTH_RESET_PASSWORD_URL is empty');
        return AuthResult.failure('URL ubah password belum dikonfigurasi');
      }
      _log('[AUTH] >>> Starting Change Password: $changePasswordUrl');

      final email = _currentUser?.email ?? '';
      final jwt = _currentUser?.jwt;

      final Map<String, dynamic> payload = {
        'email': email,
        'current_password': currentPassword,
        AppInfo.authPasswordFieldName: newPassword,
        'new_password': newPassword,
        'AUTH_CODE': AppInfo.authKey,
      };
      _log('[AUTH] Request payload keys: ${payload.keys.toList()}');

      final dio = Dio();
      final response = await dio.post(
        changePasswordUrl,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            if (jwt != null && jwt.isNotEmpty) 'Authorization': 'Bearer $jwt',
            ...?headers,
          },
          contentType: 'application/json',
        ),
        data: payload,
      );

      _log('[AUTH] Change password response status: ${response.statusCode}');

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        final responseData = response.data as Map<String, dynamic>;

        final isSuccess = responseData['success'] == true ||
            responseData['code'] == 0 ||
            responseData['code'] == 200;

        if (isSuccess) {
          _log('[AUTH] <<< CHANGE PASSWORD SUCCESS');
          return AuthResult(success: true);
        } else {
          final errorMessage = responseData['message']?.toString() ??
              responseData['msg']?.toString() ??
              'Gagal mengubah kata sandi';
          _log('[AUTH] <<< CHANGE PASSWORD FAILED: $errorMessage');
          return AuthResult.failure(errorMessage);
        }
      } else {
        _log('[AUTH] ERROR: Unexpected response status ${response.statusCode}');
        return AuthResult.failure(
            'Gagal mengubah kata sandi (Status: ${response.statusCode})');
      }
    } on DioException catch (e) {
      _log('[AUTH] DIO EXCEPTION in changePassword: ${e.type} (status: ${e.response?.statusCode})');

      String errorMessage = 'Gagal mengubah kata sandi';
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        errorMessage = 'Koneksi timeout. Silakan coba lagi.';
      } else if (e.type == DioExceptionType.connectionError) {
        errorMessage = 'Tidak dapat terhubung ke server.';
      } else if (e.response?.data is Map<String, dynamic>) {
        errorMessage = e.response?.data['message']?.toString() ??
            e.response?.data['msg']?.toString() ??
            errorMessage;
      }
      return AuthResult.failure(errorMessage);
    } catch (e) {
      _log('[AUTH] GENERAL EXCEPTION in changePassword: ${e.runtimeType}');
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
      return AuthResult.failure('User tidak ditemukan');
    } catch (e) {
      return AuthResult.failure('Gagal update profil');
    }
  }

  @override
  void dispose() {
    _authStateController.close();
  }
}
