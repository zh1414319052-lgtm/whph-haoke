import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:whph/core/domain/shared/constants/app_info.dart';
import 'package:whph/presentation/ui/shared/utils/app_locale_resolver.dart';

void main() {
  group('AppLocaleResolver', () {
    test('maps any Chinese primary locale variant to Simplified Chinese (zh)', () {
      for (final locale in const [
        Locale('zh'),
        Locale('zh', 'CN'),
        Locale('zh', 'SG'),
        Locale('zh', 'TW'),
        Locale('zh', 'HK'),
        Locale('zh', 'MO'),
        Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW'),
      ]) {
        expect(
          AppLocaleResolver.resolveLanguageCodeFromLocaleList([locale, const Locale('en', 'US')]),
          equals('zh'),
          reason: 'Expected zh for primary locale $locale',
        );
      }
    });

    test('maps English and non-zh/non-en primary locales to English without scanning fallback Chinese', () {
      expect(
        AppLocaleResolver.resolveLanguageCodeFromLocaleList(const [Locale('en', 'US'), Locale('zh', 'CN')]),
        equals('en'),
      );
      expect(
        AppLocaleResolver.resolveLanguageCodeFromLocaleList(const [Locale('ja', 'JP'), Locale('zh', 'TW')]),
        equals('en'),
      );
      expect(
        AppLocaleResolver.resolveLanguageCodeFromLocaleList(const [Locale('de', 'DE'), Locale('zh', 'CN')]),
        equals('en'),
      );
      expect(
        AppLocaleResolver.resolveLanguageCodeFromLocaleList(const []),
        equals('en'),
      );
    });

    test('honors manual override unless set to system sentinel', () {
      const zhSystem = [Locale('zh', 'CN')];
      const enSystem = [Locale('en', 'US')];

      expect(
        AppLocaleResolver.resolveEffectiveLanguageCode(
          manualOverride: AppLocaleResolver.systemLocaleSentinel,
          systemLocales: zhSystem,
        ),
        equals('zh'),
      );
      expect(
        AppLocaleResolver.resolveEffectiveLanguageCode(
          manualOverride: null,
          systemLocales: enSystem,
        ),
        equals('en'),
      );
      expect(
        AppLocaleResolver.resolveEffectiveLanguageCode(
          manualOverride: 'en',
          systemLocales: zhSystem,
        ),
        equals('en'),
      );
      expect(
        AppLocaleResolver.resolveEffectiveLanguageCode(
          manualOverride: 'zh-TW',
          systemLocales: enSystem,
        ),
        equals('zh'),
      );
    });

    test('switches display app name by language code', () {
      expect(AppInfo.displayNameForLanguage('zh'), equals('努力工作尽情玩效率管家'));
      expect(AppInfo.displayNameForLanguage('zh-TW'), equals('努力工作尽情玩效率管家'));
      expect(AppInfo.displayNameForLanguage('en'), equals('Work Hard Play Hard'));
      expect(AppInfo.shortDisplayNameForLanguage('zh'), equals('努力工作尽情玩效率管家'));
      expect(AppInfo.shortDisplayNameForLanguage('en'), equals('WHPH'));
    });
  });
}
