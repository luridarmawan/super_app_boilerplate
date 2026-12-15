import 'custom_api_provider.dart';

/// Auth provider khusus WordPress dengan plugin Simple JWT Login.
///
/// Mewarisi alur REST JWT dari [CustomApiAuthProvider] dengan aktivasi eksplisit
/// enrichment profil WordPress (`/wp-json/wp/v2/users/me`) dan auto-register Google
/// (Simple JWT Login `errorCode: 74` + `AUTH_CODE`).
///
/// Konfigurasi `.env`: `AUTH_PROVIDER="simpleJwtLogin"`.
class SimpleJwtLoginAuthProvider extends CustomApiAuthProvider {
  SimpleJwtLoginAuthProvider({
    super.baseUrl,
    super.headers,
  }) : super(enableWordPressIntegration: true);
}
