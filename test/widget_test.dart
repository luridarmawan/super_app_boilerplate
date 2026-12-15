// Basic Flutter widget test for Super App

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:super_app/core/network/api_client.dart';
import 'package:super_app/core/network/models/base_response.dart';
import 'package:super_app/core/network/repository/campaign_home_repository.dart';
import 'package:super_app/core/services/prefs_service.dart';
import 'package:super_app/main.dart';

class _EmptyCampaignHomeRepository extends CampaignHomeRepository {
  _EmptyCampaignHomeRepository() : super(apiClient: ApiClient(baseUrl: 'https://example.com'));

  @override
  Future<BaseResponse<List<CampaignHomeItem>>> getCampaignHome() async {
    return BaseResponse.success(data: const []);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    dotenv.testLoad(
      fileInput: '''
ENVIRONMENT=development
APP_NAME=Super App Test
ENABLE_SPLASH_SCREEN=false
REMOTE_CONFIG_ENABLE=false
ENABLE_GOOGLE_LOGIN=false
AUTH_LOGIN_WITH_USERNAME_AND_PASSWORD_ENABLE=true
''',
    );
    await PrefsService.initialize();
  });

  testWidgets('App should render without error', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          campaignHomeRepositoryProvider.overrideWithValue(_EmptyCampaignHomeRepository()),
        ],
        child: const SuperApp(),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
