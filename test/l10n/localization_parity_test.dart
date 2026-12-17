import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_app/core/l10n/app_localizations.dart';
import 'package:super_app/core/l10n/en_strings.dart';
import 'package:super_app/core/l10n/id_strings.dart';
import 'package:super_app/core/l10n/ko_strings.dart';
import 'package:super_app/core/l10n/tr_strings.dart';

void main() {
  group('Localization key parity', () {
    final locales = <String, Map<String, String>>{
      'en': enStrings,
      'id': idStrings,
      'ko': koStrings,
      'tr': trStrings,
    };

    test('all supported locales contain the exact same key set as English', () {
      final baseline = enStrings.keys.toSet();
      expect(baseline, isNotEmpty);

      for (final entry in locales.entries) {
        final keys = entry.value.keys.toSet();
        final missing = baseline.difference(keys);
        final extra = keys.difference(baseline);
        expect(
          missing,
          isEmpty,
          reason: 'Locale "${entry.key}" is missing keys: $missing',
        );
        expect(
          extra,
          isEmpty,
          reason: 'Locale "${entry.key}" has extra keys not in en: $extra',
        );
      }
    });

    test('no locale has empty translation values', () {
      for (final entry in locales.entries) {
        for (final kv in entry.value.entries) {
          expect(
            kv.value.trim(),
            isNotEmpty,
            reason: 'Locale "${entry.key}" has empty value for key "${kv.key}"',
          );
        }
      }
    });

    test('no locale hardcodes a derived app name or raw Super App in auth strings', () {
      for (final entry in locales.entries) {
        for (final kv in entry.value.entries) {
          expect(
            kv.value,
            isNot(contains('Arrow Sense')),
            reason: 'Locale "${entry.key}" key "${kv.key}" leaks derived app name',
          );
        }
        expect(entry.value['signInToContinue'], contains('{appName}'));
        expect(entry.value['joinSuperApp'], contains('{appName}'));
      }
    });

    test('AppLocalizations interpolates {appName} from APP_NAME', () {
      dotenv.testLoad(fileInput: 'APP_NAME=My Custom App');
      for (final code in locales.keys) {
        final l10n = AppLocalizations(Locale(code));
        expect(l10n.signInToContinue, contains('My Custom App'));
        expect(l10n.signInToContinue, isNot(contains('{appName}')));
        expect(l10n.joinSuperApp, contains('My Custom App'));
        expect(l10n.joinSuperApp, isNot(contains('{appName}')));
      }
    });
  });
}
