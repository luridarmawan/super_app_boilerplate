import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Penyimpanan terenkripsi (Android KeyStore / iOS Keychain) untuk kredensial sesi:
/// - JWT / access token (`authTokenKey`)
/// - Cookie sesi Odoo (`odooSessionKey`)
///
/// Data profil non-sensitif tetap disimpan di `SharedPreferences` (`app_saved_user`)
/// tanpa field `jwt`. Bila ada data lama yang masih menyimpan `jwt` atau `odoo_session`
/// di `SharedPreferences`, pembacaan pertama akan memindahkannya otomatis ke secure storage
/// lalu menghapus salinan plaintext-nya.
class SecureSessionStore {
  SecureSessionStore._({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(resetOnError: true),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  static SecureSessionStore _instance = SecureSessionStore._();

  /// Instance bersama aplikasi utama dan semua modul.
  static SecureSessionStore get instance => _instance;

  /// Buat instance kustom (untuk test / dependency injection).
  @visibleForTesting
  factory SecureSessionStore.withStorage(FlutterSecureStorage storage) {
    return SecureSessionStore._(storage: storage);
  }

  /// Ganti instance global di test bila perlu.
  @visibleForTesting
  static void setInstanceForTest(SecureSessionStore store) {
    _instance = store;
  }

  static const String authTokenKey = 'app_auth_token';
  static const String odooSessionKey = 'odoo_session';
  static const String legacySavedUserKey = 'app_saved_user';

  final FlutterSecureStorage _storage;

  static void _log(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }

  /// Hapus field `jwt` sebelum menyimpan profil user ke `SharedPreferences`.
  Map<String, dynamic> stripTokenFromUserJson(Map<String, dynamic> userJson) {
    final copy = Map<String, dynamic>.from(userJson);
    copy.remove('jwt');
    return copy;
  }

  /// Baca JWT/access token dari secure storage, dengan migrasi otomatis dari
  /// `SharedPreferences['app_saved_user'].jwt` bila masih ada sisa versi lama.
  Future<String?> readAuthToken() async {
    try {
      final token = await _storage.read(key: authTokenKey);
      if (token != null && token.isNotEmpty) {
        return token;
      }
    } catch (e) {
      _log('[SECURE-STORE] readAuthToken failed: ${e.runtimeType}');
    }

    // Migrasi sekali pakai dari SharedPreferences versi lama.
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(legacySavedUserKey);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final legacyJwt = map['jwt'] as String?;
      if (legacyJwt != null && legacyJwt.isNotEmpty) {
        await writeAuthToken(legacyJwt);
        return legacyJwt;
      }
    } catch (e) {
      _log('[SECURE-STORE] legacy auth token migration failed: ${e.runtimeType}');
    }
    return null;
  }

  /// Simpan JWT/access token ke secure storage dan pastikan tidak tertinggal di SharedPreferences.
  Future<void> writeAuthToken(String? token) async {
    if (token == null || token.isEmpty) {
      await deleteAuthToken();
      return;
    }
    await _storage.write(key: authTokenKey, value: token);
    await _stripLegacyJwtFromPrefs();
  }

  /// Hapus JWT/access token dari secure storage dan sisa plaintext di SharedPreferences.
  Future<void> deleteAuthToken() async {
    try {
      await _storage.delete(key: authTokenKey);
    } catch (e) {
      _log('[SECURE-STORE] deleteAuthToken failed: ${e.runtimeType}');
    }
    await _stripLegacyJwtFromPrefs();
  }

  /// Baca JSON sesi Odoo dari secure storage, dengan migrasi otomatis dari
  /// `SharedPreferences['odoo_session']` bila masih ada sisa versi lama.
  Future<String?> readOdooSession() async {
    try {
      final raw = await _storage.read(key: odooSessionKey);
      if (raw != null && raw.isNotEmpty) {
        return raw;
      }
    } catch (e) {
      _log('[SECURE-STORE] readOdooSession failed: ${e.runtimeType}');
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(odooSessionKey);
      if (legacy != null && legacy.isNotEmpty) {
        await _storage.write(key: odooSessionKey, value: legacy);
        await prefs.remove(odooSessionKey);
        return legacy;
      }
    } catch (e) {
      _log('[SECURE-STORE] legacy odoo session migration failed: ${e.runtimeType}');
    }
    return null;
  }

  /// Simpan JSON sesi Odoo ke secure storage dan hapus sisa plaintext di SharedPreferences.
  Future<void> writeOdooSession(String? rawJson) async {
    if (rawJson == null || rawJson.isEmpty) {
      await deleteOdooSession();
      return;
    }
    await _storage.write(key: odooSessionKey, value: rawJson);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(odooSessionKey)) {
        await prefs.remove(odooSessionKey);
      }
    } catch (_) {}
  }

  /// Hapus sesi Odoo dari secure storage maupun sisa plaintext di SharedPreferences.
  Future<void> deleteOdooSession() async {
    try {
      await _storage.delete(key: odooSessionKey);
    } catch (e) {
      _log('[SECURE-STORE] deleteOdooSession failed: ${e.runtimeType}');
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(odooSessionKey)) {
        await prefs.remove(odooSessionKey);
      }
    } catch (_) {}
  }

  Future<void> _stripLegacyJwtFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(legacySavedUserKey);
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map.containsKey('jwt')) {
        map.remove('jwt');
        await prefs.setString(legacySavedUserKey, jsonEncode(map));
      }
    } catch (_) {}
  }
}
