import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../constants/app_info.dart';
import 'auth_interface.dart';

/// Helper khusus backend WordPress + plugin Simple JWT Login.
///
/// Dipisahkan dari [CustomApiAuthProvider] agar logika WordPress (profil `/wp/v2/users/me`,
/// deteksi `errorCode 74`, dan auto-register Google OAuth) terisolasi rapi.
class WordPressJwtHelper {
  WordPressJwtHelper._();

  static void _log(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }

  /// Mendeteksi apakah URL berasal dari WordPress REST API / Simple JWT Login.
  static bool isWordPressApi(String url) {
    return url.contains('/wp-json/') ||
        url.contains('rest_route=/jwt-login') ||
        url.contains('rest_route=/simple-jwt-login');
  }

  /// Mendapatkan base URL WordPress dari URL endpoint login/register.
  static String getWordPressBaseUrl(String endpointUrl) {
    final wpJsonIndex = endpointUrl.indexOf('/wp-json/');
    if (wpJsonIndex > 0) {
      return endpointUrl.substring(0, wpJsonIndex);
    }
    final uri = Uri.tryParse(endpointUrl);
    if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
      return uri.origin;
    }
    return endpointUrl;
  }

  /// Generate password acak kriptografis untuk auto-register user Google OAuth.
  static String generateSecurePassword({int length = 24}) {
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

  /// Lengkapi profil [user] dari endpoint WordPress `/wp-json/wp/v2/users/me`.
  /// Mengembalikan [user] apa adanya bila fetch gagal (non-fatal).
  static Future<AuthUser> enrichProfileFromWordPress({
    required AuthUser user,
    required String jwt,
    required String sourceUrl,
    Map<String, String>? headers,
    Dio? dio,
  }) async {
    try {
      final baseUrl = getWordPressBaseUrl(
        sourceUrl.isNotEmpty ? sourceUrl : AppInfo.authLoginUrl,
      );
      final userMeUrl = '$baseUrl/wp-json/wp/v2/users/me';
      _log('[AUTH-WP] Fetching WordPress user profile: $userMeUrl');

      final client = dio ?? Dio();
      final response = await client.get(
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
      if (response.statusCode != 200 || response.data is! Map<String, dynamic>) {
        return user;
      }

      final wpData = response.data as Map<String, dynamic>;
      final wpUserId = wpData['id']?.toString();
      final wpDisplayName = wpData['name']?.toString();
      String? wpAvatarUrl;

      if (wpData['avatar_urls'] is Map<String, dynamic>) {
        final avatarUrls = wpData['avatar_urls'] as Map<String, dynamic>;
        wpAvatarUrl = avatarUrls['48']?.toString() ??
            avatarUrls['96']?.toString() ??
            avatarUrls['24']?.toString();
      }

      // Jangan timpa foto profil Google dengan Gravatar WordPress.
      final shouldKeepGooglePhoto =
          user.isGoogleLogin && user.photoUrl != null && user.photoUrl!.isNotEmpty;

      final updated = user.copyWith(
        uid: wpUserId ?? user.uid,
        displayName: wpDisplayName ?? user.displayName,
        photoUrl: shouldKeepGooglePhoto ? user.photoUrl : (wpAvatarUrl ?? user.photoUrl),
      );
      _log('[AUTH-WP] Updated user with WordPress profile (uid: ${updated.uid})');
      return updated;
    } on DioException catch (e) {
      _log('[AUTH-WP] DIO ERROR fetching WordPress user profile: ${e.type} (status: ${e.response?.statusCode})');
      return user;
    } catch (e) {
      _log('[AUTH-WP] ERROR fetching WordPress user profile: ${e.runtimeType}');
      return user;
    }
  }

  /// Menentukan apakah error verifikasi OAuth menandakan user belum terdaftar
  /// (mis. Simple JWT Login `errorCode: 74` atau status 403/404).
  static bool shouldAttemptAutoRegister(DioException e) {
    final statusCode = e.response?.statusCode;
    final responseData = e.response?.data;

    _log('[GAUTH] Checking auto-register eligibility (status: $statusCode)');
    if (statusCode == null || statusCode >= 500) return false;

    if (responseData is Map<String, dynamic>) {
      String message = '';
      int? errorCode;

      if (responseData['data'] is Map<String, dynamic>) {
        final dataMap = responseData['data'] as Map<String, dynamic>;
        message = dataMap['message']?.toString().toLowerCase() ?? '';
        errorCode = dataMap['errorCode'] is int
            ? dataMap['errorCode'] as int
            : int.tryParse(dataMap['errorCode']?.toString() ?? '');
      }

      if (message.isEmpty) {
        message = (responseData['message']?.toString() ??
                responseData['msg']?.toString() ??
                responseData['error']?.toString() ??
                '')
            .toLowerCase();
      }

      _log('[GAUTH] Auto-register check (errorCode: $errorCode)');
      if (errorCode == 74) {
        return true;
      }

      const userNotFoundKeywords = [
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
          return true;
        }
      }
    }

    return statusCode == 403 || statusCode == 404;
  }

  /// Auto-register user baru lewat Simple JWT Login Register API saat Google Sign-In.
  /// Mengembalikan JWT jika plugin mengaktifkan "Force login after register", atau null.
  static Future<String?> registerUserForGoogle({
    required String email,
    String? displayName,
    String? firstName,
    String? lastName,
    Map<String, String>? headers,
    Dio? dio,
  }) async {
    try {
      final registerUrl = AppInfo.authRegisterUrl;
      if (registerUrl.isEmpty) {
        _log('[GAUTH-REG] ERROR: AUTH_REGISTER_URL is empty');
        return null;
      }

      _log('[GAUTH-REG] >>> Auto-registering new user via $registerUrl');

      final payload = <String, dynamic>{
        'email': email,
        'password': generateSecurePassword(),
        'AUTH_CODE': AppInfo.authKey,
        'user_login': email.split('@').first,
      };

      if (displayName != null && displayName.isNotEmpty) {
        payload['display_name'] = displayName;
        payload['nickname'] = displayName;
      }

      final effectiveFirstName = firstName ?? displayName?.split(' ').first;
      final effectiveLastName = lastName ??
          (displayName != null && displayName.contains(' ')
              ? displayName.split(' ').skip(1).join(' ')
              : null);

      if (effectiveFirstName != null && effectiveFirstName.isNotEmpty) {
        payload['first_name'] = effectiveFirstName;
      }
      if (effectiveLastName != null && effectiveLastName.isNotEmpty) {
        payload['last_name'] = effectiveLastName;
      }

      _log('[GAUTH-REG] Payload keys: ${payload.keys.toList()}');

      final client = dio ?? Dio();
      final response = await client.post(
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

      _log('[GAUTH-REG] Response Status: ${response.statusCode}');
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        final responseData = response.data as Map<String, dynamic>;
        if (responseData['success'] == true) {
          _log('[GAUTH-REG] <<< User registered successfully (id: ${responseData['id']})');
          return responseData['jwt']?.toString();
        }
        final errorMsg = responseData['message']?.toString() ??
            (responseData['data'] is Map ? responseData['data']['message']?.toString() : null) ??
            'Registration failed';
        _log('[GAUTH-REG] ERROR: $errorMsg');
      }
      return null;
    } on DioException catch (e) {
      _log('[GAUTH-REG] DIO ERROR: ${e.type} (status: ${e.response?.statusCode})');
      return null;
    } catch (e) {
      _log('[GAUTH-REG] ERROR: ${e.runtimeType}');
      return null;
    }
  }
}
