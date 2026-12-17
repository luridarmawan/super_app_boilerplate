import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/core/network/api_config.dart';

void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('ApiConfig.browserUserAgent', () {
    test('returns iOS Safari user-agent on iOS', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final ua = ApiConfig.browserUserAgent;
      expect(ua, contains('iPhone'));
      expect(ua, isNot(contains('Android')));
    });

    test('returns Android Chrome user-agent on Android', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final ua = ApiConfig.browserUserAgent;
      expect(ua, contains('Android'));
      expect(ua, isNot(contains('iPhone')));
    });

    test('returns macOS user-agent on macOS', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final ua = ApiConfig.browserUserAgent;
      expect(ua, contains('Macintosh'));
    });
  });
}
