import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/build_release.dart';

void main() {
  group('parseBuildCommand', () {
    test('returns null for empty arguments', () {
      expect(parseBuildCommand([]), isNull);
    });

    test('parses standard flutter build arguments', () {
      final cmd = parseBuildCommand(['appbundle', '--release']);
      expect(cmd, isNotNull);
      expect(cmd!.executable, 'flutter');
      expect(cmd.arguments, ['build', 'appbundle', '--release']);
      expect(cmd.isShorebird, isFalse);
    });

    test('returns null when --shorebird has no subcommand', () {
      expect(parseBuildCommand(['--shorebird']), isNull);
    });

    test('parses shorebird release and patch commands', () {
      final releaseCmd = parseBuildCommand([
        '--shorebird',
        'release',
        'android',
        '--artifact',
        'apk',
      ]);
      expect(releaseCmd, isNotNull);
      expect(releaseCmd!.executable, 'shorebird');
      expect(releaseCmd.arguments, ['release', 'android', '--artifact', 'apk']);
      expect(releaseCmd.isShorebird, isTrue);

      final patchCmd = parseBuildCommand(['--shorebird', 'patch', 'ios']);
      expect(patchCmd, isNotNull);
      expect(patchCmd!.executable, 'shorebird');
      expect(patchCmd.arguments, ['patch', 'ios']);
      expect(patchCmd.isShorebird, isTrue);
    });
  });

  group('validateShorebirdConfig', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('build_release_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('fails when shorebird.yaml does not exist', () {
      final error = validateShorebirdConfig(tempDir);
      expect(error, isNotNull);
      expect(error, contains('shorebird.yaml'));
    });

    test('fails when app_id still contains placeholder', () {
      File(
        '${tempDir.path}/shorebird.yaml',
      ).writeAsStringSync('app_id: [your-shorebird-app-id]\n');

      final error = validateShorebirdConfig(tempDir);
      expect(error, isNotNull);
      expect(error, contains('app_id'));
    });

    test('fails when app_id is commented out or empty', () {
      File(
        '${tempDir.path}/shorebird.yaml',
      ).writeAsStringSync('# app_id: 1234\napp_id:\n');

      final error = validateShorebirdConfig(tempDir);
      expect(error, isNotNull);
      expect(error, contains('app_id'));
    });

    test('fails when pubspec.yaml does not list shorebird.yaml asset', () {
      File(
        '${tempDir.path}/shorebird.yaml',
      ).writeAsStringSync('app_id: 41cfb71f-216e-455e-8749-976905d8bdf9\n');
      File('${tempDir.path}/pubspec.yaml').writeAsStringSync('''
name: demo_app
flutter:
  assets:
    - .env
    # - shorebird.yaml
''');

      final error = validateShorebirdConfig(tempDir);
      expect(error, isNotNull);
      expect(error, contains('pubspec.yaml'));
    });

    test('passes when shorebird.yaml and pubspec.yaml are valid', () {
      File(
        '${tempDir.path}/shorebird.yaml',
      ).writeAsStringSync('app_id: "41cfb71f-216e-455e-8749-976905d8bdf9" # ok\n');
      File('${tempDir.path}/pubspec.yaml').writeAsStringSync('''
name: demo_app
flutter:
  assets:
    - .env
    - shorebird.yaml
''');

      expect(validateShorebirdConfig(tempDir), isNull);
    });
  });

  group('stripDemoCredentials', () {
    test('removes active and commented demo credential lines only', () {
      const env = '''
APP_NAME="Super App"
USERNAME_DEFAULT=demo@example.com
# PASSWORD_DEFAULT=secret123
API_BASE_URL=https://api.example.com
''';

      final result = stripDemoCredentials(env);
      expect(result.removedCount, 2);
      expect(result.content, contains('APP_NAME="Super App"'));
      expect(result.content, contains('API_BASE_URL=https://api.example.com'));
      expect(result.content, isNot(contains('USERNAME_DEFAULT')));
      expect(result.content, isNot(contains('PASSWORD_DEFAULT')));
    });
  });
}
