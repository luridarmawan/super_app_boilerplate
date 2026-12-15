import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Singleton service untuk refresh JWT token
/// Bisa diakses dari mana saja (main app, modules, dll)
///
/// Satu-satunya instance di aplikasi: `lib/core/auth/token_refresh_service.dart` meng-export kelas
/// ini, sehingga refresh yang dipicu modul dan aplikasi utama memakai cara refresh, callback, dan
/// auto-logout yang sama.
///
/// Cara refresh, berurutan:
/// 1. Handler milik auth provider aktif ([setRefreshHandler]), mis. `CarikAuthProvider`.
/// 2. URL dari [configure], atau environment variables:
///    - AUTH_TOKEN_REFRESH_URL: URL untuk refresh token (bisa mengandung {JWT} placeholder)
///    - AUTH_TOKEN_REFRESH_METHOD: HTTP method (GET atau POST, default: POST)
class TokenRefreshService {
  // Singleton instance
  static final TokenRefreshService _instance = TokenRefreshService._internal();
  static TokenRefreshService get instance => _instance;

  TokenRefreshService._internal();

  static void _log(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }

  // Refresh yang sedang berjalan; pemanggil lain ikut menunggu hasil yang sama.
  Future<String?>? _inFlight;

  // Callback untuk update token di auth provider
  void Function(String newJwt)? _onTokenRefreshed;

  // Callback ketika token sudah expired permanen (too old to refresh)
  VoidCallback? _onAuthExpired;

  // Refresh milik provider aktif (mis. CarikAuthProvider). Bila diset, dipakai
  // menggantikan URL refresh sehingga modul tetap cukup memanggil refreshToken().
  Future<String?> Function(String currentJwt)? _refreshHandler;

  // Custom refresh URL (dapat di-set dari main app jika menggunakan AppInfo)
  String? _customRefreshUrl;
  String? _customRefreshMethod;

  /// Set custom refresh URL dan method
  /// Gunakan ini jika URL/method diambil dari sumber lain (bukan env vars)
  void configure({String? refreshUrl, String? refreshMethod}) {
    _customRefreshUrl = refreshUrl;
    _customRefreshMethod = refreshMethod;
  }

  /// Set callback yang dipanggil ketika token berhasil di-refresh
  void setOnTokenRefreshed(void Function(String newJwt) callback) {
    _onTokenRefreshed = callback;
  }

  /// Set callback yang dipanggil ketika token sudah tidak bisa di-refresh
  /// (JWT too old / expired permanently). Biasanya trigger auto-logout.
  void setOnAuthExpired(VoidCallback callback) {
    _onAuthExpired = callback;
  }

  /// Set cara refresh milik provider. Handler mengembalikan token yang berlaku, atau null bila
  /// gagal; handler sendiri yang memutuskan kapan sesi berakhir permanen (auto-logout).
  void setRefreshHandler(Future<String?> Function(String currentJwt)? handler) {
    _refreshHandler = handler;
  }

  /// Akhiri sesi secara paksa: jalankan callback auto-logout (sign-out lalu ke layar login).
  /// Dipakai layar modul saat request tetap ditolak 401 walau sudah mencoba refresh.
  /// Mengembalikan false bila belum ada callback terpasang.
  bool expireSession() {
    final callback = _onAuthExpired;
    if (callback == null) return false;
    callback();
    return true;
  }

  /// Cek apakah sedang dalam proses refresh
  bool get isRefreshing => _inFlight != null;

  /// Refresh JWT token yang sudah expired
  ///
  /// Returns new JWT jika berhasil, null jika gagal
  ///
  /// Parameter [currentJwt] adalah token yang akan di-refresh.
  /// Jika null, akan mencoba mengambil dari SharedPreferences.
  ///
  /// Pemanggilan bersamaan (beberapa request kena 401 sekaligus) berbagi satu refresh, sehingga
  /// tidak ada pemanggil yang mendapat null — dan mengira sesi berakhir — hanya karena kalah cepat.
  Future<String?> refreshToken({String? currentJwt}) {
    return _inFlight ??= _refresh(currentJwt).whenComplete(() => _inFlight = null);
  }

  Future<String?> _refresh(String? currentJwt) async {
    _log('[TOKEN-REFRESH] >>> Starting Token Refresh');

    try {
      // Jika currentJwt tidak diberikan, ambil dari SharedPreferences
      String? jwt = currentJwt;
      if (jwt == null || jwt.isEmpty) {
        jwt = await _getStoredJwt();
      }

      if (jwt == null || jwt.isEmpty) {
        _log('[TOKEN-REFRESH] ERROR: No current JWT token to refresh');
        return null;
      }

      final handler = _refreshHandler;
      if (handler != null) {
        final newJwt = await handler(jwt);
        if (newJwt == null || newJwt.isEmpty) {
          _log('[TOKEN-REFRESH] Provider refresh failed');
          return null;
        }
        await _updateStoredToken(newJwt);
        _onTokenRefreshed?.call(newJwt);
        _log('[TOKEN-REFRESH] <<< Token refresh SUCCESS (provider)');
        return newJwt;
      }

      // Get refresh URL - prioritize custom config, then env variable
      String refreshUrlTemplate = _customRefreshUrl ?? '';
      if (refreshUrlTemplate.isEmpty) {
        refreshUrlTemplate = dotenv.env['AUTH_TOKEN_REFRESH_URL'] ?? '';
      }

      if (refreshUrlTemplate.isEmpty) {
        _log('[TOKEN-REFRESH] ERROR: AUTH_TOKEN_REFRESH_URL not configured');
        return null;
      }

      // Replace {JWT} placeholder with actual token (never log the substituted URL)
      final refreshUrl = refreshUrlTemplate.replaceAll('{JWT}', jwt);

      // Get method - prioritize custom config, then env variable
      String method = _customRefreshMethod ?? '';
      if (method.isEmpty) {
        method = dotenv.env['AUTH_TOKEN_REFRESH_METHOD'] ?? 'POST';
      }
      method = method.toUpperCase();

      _log('[TOKEN-REFRESH] $method $refreshUrlTemplate');

      final dio = Dio();
      Response response;

      final headers = <String, dynamic>{
        'Authorization': 'Bearer $jwt',
        'Accept': 'application/json',
      };

      // Make request based on configured method
      if (method == 'GET') {
        response = await dio.get(
          refreshUrl,
          options: Options(headers: headers),
        );
      } else {
        // Default: POST
        headers['Content-Type'] = 'application/json';
        response = await dio.post(
          refreshUrl,
          options: Options(headers: headers),
          data: {'jwt': jwt},
        );
      }

      _log('[TOKEN-REFRESH] Response Status: ${response.statusCode}');

      if (response.statusCode == 200 && response.data != null) {
        final responseData = response.data as Map<String, dynamic>;

        // Extract new JWT from response - support various structures
        String? newJwt;
        if (responseData.containsKey('data') && responseData['data'] is Map) {
          final data = responseData['data'] as Map<String, dynamic>;
          newJwt = data['jwt']?.toString() ??
              data['token']?.toString() ??
              data['access_token']?.toString();
        }
        newJwt ??= responseData['jwt']?.toString() ??
            responseData['token']?.toString() ??
            responseData['access_token']?.toString();

        if (newJwt != null && newJwt.isNotEmpty) {
          _log('[TOKEN-REFRESH] New JWT obtained (${newJwt.length} chars)');

          // Update stored token
          await _updateStoredToken(newJwt);

          // Notify callback if set
          if (_onTokenRefreshed != null) {
            _onTokenRefreshed!(newJwt);
          }

          _log('[TOKEN-REFRESH] <<< Token refresh SUCCESS');
          return newJwt;
        }
      }

      _log('[TOKEN-REFRESH] ERROR: Failed to extract new JWT from response');
      return null;
    } on DioException catch (e) {
      _log('[TOKEN-REFRESH] DIO ERROR: ${e.type} (status: ${e.response?.statusCode})');

      // Detect permanent auth failure: JWT too old to be refreshed
      if (_isAuthExpiredPermanently(e)) {
        _log('[TOKEN-REFRESH] TOKEN EXPIRED PERMANENTLY - triggering auto-logout');
        _onAuthExpired?.call();
      }
      return null;
    } catch (e) {
      _log('[TOKEN-REFRESH] ERROR: ${e.runtimeType}');
      return null;
    }
  }

  /// Check if the DioException indicates a permanent auth failure
  /// (token can never be refreshed, user must re-login)
  bool _isAuthExpiredPermanently(DioException e) {
    final response = e.response;
    if (response == null) return false;

    // Server returns 400 with errorCode 50 when JWT is too old
    if (response.statusCode == 400 && response.data is Map<String, dynamic>) {
      final data = response.data as Map<String, dynamic>;

      // Check nested data.errorCode
      final nestedData = data['data'];
      if (nestedData is Map<String, dynamic>) {
        final errorCode = nestedData['errorCode'];
        if (errorCode == 50) return true;

        final message = nestedData['message']?.toString().toLowerCase() ?? '';
        if (message.contains('too old') || message.contains('expired')) {
          return true;
        }
      }

      // Check top-level message
      final message = data['message']?.toString().toLowerCase() ?? '';
      if (message.contains('too old') || message.contains('expired')) {
        return true;
      }
    }

    return false;
  }

  /// Get stored JWT from SharedPreferences
  Future<String?> _getStoredJwt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUserJson = prefs.getString('app_saved_user');

      if (savedUserJson != null && savedUserJson.isNotEmpty) {
        final userMap = jsonDecode(savedUserJson) as Map<String, dynamic>;
        return userMap['jwt'] as String?;
      }
      return null;
    } catch (e) {
      _log('[TOKEN-REFRESH] Error getting stored JWT: ${e.runtimeType}');
      return null;
    }
  }

  /// Update stored JWT token in SharedPreferences
  Future<void> _updateStoredToken(String newJwt) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUserJson = prefs.getString('app_saved_user');

      if (savedUserJson != null && savedUserJson.isNotEmpty) {
        final userMap = jsonDecode(savedUserJson) as Map<String, dynamic>;
        userMap['jwt'] = newJwt;
        await prefs.setString('app_saved_user', jsonEncode(userMap));
        _log('[TOKEN-REFRESH] Stored token updated in SharedPreferences');
      }
    } catch (e) {
      _log('[TOKEN-REFRESH] Error updating stored token: ${e.runtimeType}');
    }
  }
}
