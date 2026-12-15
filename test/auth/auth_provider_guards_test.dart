import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_app/core/auth/custom_api_provider.dart';
import 'package:super_app/core/auth/firebase_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    dotenv.testLoad(fileInput: 'AUTH_REGISTER_URL=/o/auth/register/\n');
  });

  group('CustomApiAuthProvider.createUserWithEmailAndPassword', () {
    test('fails cleanly when AUTH_REGISTER_URL is not an absolute HTTP(S) URL', () async {
      final provider = CustomApiAuthProvider();
      addTearDown(provider.dispose);

      final result = await provider.createUserWithEmailAndPassword(
        email: 'user@example.com',
        password: 'password123',
        displayName: 'Test User',
      );

      expect(result.success, isFalse);
      expect(result.errorMessage, contains('AUTH_REGISTER_URL'));
      expect(provider.currentUser, isNull);
    });
  });

  group('FirebaseAuthProvider release guard', () {
    test('blocks mock auth operations when running in release mode', () async {
      final provider = FirebaseAuthProvider(isRelease: true);
      addTearDown(provider.dispose);

      final signIn = await provider.signInWithEmailAndPassword(
        email: 'user@example.com',
        password: 'password123',
      );
      final register = await provider.createUserWithEmailAndPassword(
        email: 'user@example.com',
        password: 'password123',
      );
      final google = await provider.signInWithGoogle();
      final reset = await provider.sendPasswordResetEmail('user@example.com');
      final change = await provider.changePassword(
        currentPassword: 'old',
        newPassword: 'new',
      );

      expect(signIn.success, isFalse);
      expect(register.success, isFalse);
      expect(google.success, isFalse);
      expect(reset.success, isFalse);
      expect(change.success, isFalse);
      expect(provider.currentUser, isNull);
    });
  });
}
