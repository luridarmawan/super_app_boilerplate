import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/core/services/remote_config_service.dart';

void main() {
  setUp(() {
    dotenv.testLoad(fileInput: 'REMOTE_CONFIG_ENABLE=true\n');
    RemoteConfigService.resetForTest();
  });

  tearDown(RemoteConfigService.resetForTest);

  group('RemoteConfigService', () {
    test('returns defaults when no values are configured', () {
      expect(RemoteConfigService.aiProvider, 'carik');
      expect(RemoteConfigService.widgetLocationEnable, isTrue);
      expect(RemoteConfigService.maintenanceMode, isFalse);
      expect(RemoteConfigService.forceUpdate, isFalse);
      expect(RemoteConfigService.isUpdateAvailable, isFalse);
      expect(RemoteConfigService.isUpdateRequired, isFalse);
    });

    test('parses custom config string, bool, int, and double values', () {
      RemoteConfigService.setTestCustomConfig(
        params: {
          'ai_provider': 'custom-ai',
          'maintenance_mode': 'true',
          'latest_version_number': '42',
          'sample_ratio': '0.75',
        },
      );

      expect(RemoteConfigService.aiProvider, 'custom-ai');
      expect(RemoteConfigService.maintenanceMode, isTrue);
      expect(RemoteConfigService.getInt('latest_version_number'), 42);
      expect(RemoteConfigService.getDouble('sample_ratio'), 0.75);
    });

    test('resolves latest and minimum version numbers by priority', () {
      // Current default buildNumber in AppInfo is '1'.
      RemoteConfigService.setTestCustomConfig(
        params: {
          'latest_version': '3.9.0+60',
          'min_version': '3.8.0+50',
        },
      );

      expect(RemoteConfigService.currentVersionNumber, 1);
      expect(RemoteConfigService.latestVersionNumber, 60);
      expect(RemoteConfigService.minimumVersionNumber, 50);
      expect(RemoteConfigService.isUpdateAvailable, isTrue);
      expect(RemoteConfigService.isUpdateRequired, isTrue);
    });

    test('marks update required when force_update is true and newer version exists', () {
      RemoteConfigService.setTestCustomConfig(
        params: {
          'force_update': true,
          'latest_version_number': 10,
          'minimum_version_number': 1,
        },
      );

      expect(RemoteConfigService.isUpdateAvailable, isTrue);
      expect(RemoteConfigService.isUpdateRequired, isTrue);
    });

    test('does not require update when already on latest build even if force_update is true', () {
      RemoteConfigService.setTestCustomConfig(
        params: {
          'force_update': true,
          'latest_version_number': 1,
          'minimum_version_number': 1,
        },
      );

      expect(RemoteConfigService.isUpdateAvailable, isFalse);
      expect(RemoteConfigService.isUpdateRequired, isFalse);
    });

    test('falls back to root versionInfo block when parameters are absent', () {
      RemoteConfigService.setTestCustomConfig(
        versionInfo: {
          'versionNumber': 80,
          'minimumVersionNumber': 70,
        },
      );

      expect(RemoteConfigService.latestVersionNumber, 80);
      expect(RemoteConfigService.minimumVersionNumber, 70);
      expect(RemoteConfigService.isUpdateAvailable, isTrue);
      expect(RemoteConfigService.isUpdateRequired, isTrue);
    });
  });
}
