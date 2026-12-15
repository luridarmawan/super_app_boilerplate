import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:module_interface/module_interface.dart' show SecureSessionStore;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('SecureSessionStore', () {
    test('stores and deletes auth token in secure storage without leaving plaintext in prefs', () async {
      final prefs = await SharedPreferences.getInstance();
      final safeJson = SecureSessionStore.instance.stripTokenFromUserJson({
        'uid': 'u1',
        'email': 'a@b.com',
        'jwt': 'secret-jwt',
      });
      await prefs.setString('app_saved_user', jsonEncode(safeJson));
      await SecureSessionStore.instance.writeAuthToken('secret-jwt');

      final storedMap = jsonDecode(prefs.getString('app_saved_user')!) as Map<String, dynamic>;
      expect(storedMap.containsKey('jwt'), isFalse);
      expect(await SecureSessionStore.instance.readAuthToken(), 'secret-jwt');

      await SecureSessionStore.instance.deleteAuthToken();
      expect(await SecureSessionStore.instance.readAuthToken(), isNull);
    });

    test('migrates legacy JWT from SharedPreferences to secure storage and strips plaintext', () async {
      SharedPreferences.setMockInitialValues({
        'app_saved_user': jsonEncode({
          'uid': 'legacy-1',
          'email': 'legacy@example.com',
          'jwt': 'legacy-jwt-token',
        }),
      });

      final token = await SecureSessionStore.instance.readAuthToken();
      expect(token, 'legacy-jwt-token');

      final prefs = await SharedPreferences.getInstance();
      final updatedMap = jsonDecode(prefs.getString('app_saved_user')!) as Map<String, dynamic>;
      expect(updatedMap['uid'], 'legacy-1');
      expect(updatedMap.containsKey('jwt'), isFalse);

      // Subsequent read serves directly from secure storage.
      expect(await SecureSessionStore.instance.readAuthToken(), 'legacy-jwt-token');
    });

    test('migrates legacy Odoo session from SharedPreferences to secure storage and removes plaintext', () async {
      const legacySession = '{"baseUrl":"https://erp.example.id","db":"erp","uid":7,"token":"sid-legacy"}';
      SharedPreferences.setMockInitialValues({
        'odoo_session': legacySession,
      });

      final restored = await SecureSessionStore.instance.readOdooSession();
      expect(restored, legacySession);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('odoo_session'), isNull);

      await SecureSessionStore.instance.deleteOdooSession();
      expect(await SecureSessionStore.instance.readOdooSession(), isNull);
    });
  });
}
