import 'dart:ui' show Locale, PlatformDispatcher;

/// Resolves the app's UI and background locale strictly from the first entry
/// of the OS preferred language list (or an explicit user override).
///
/// Rules:
/// - Primary language subtag `zh` (including `zh-CN`, `zh-SG`, `zh-Hans`,
///   `zh-Hant`, `zh-TW`, `zh-HK`, `zh-MO`) -> Simplified Chinese (`zh`).
/// - Primary language subtag `en` -> English (`en`).
/// - Any other primary language or empty list -> English (`en`).
/// - Never scans subsequent candidate locales in the system preference list.
class AppLocaleResolver {
  static const String systemLocaleSentinel = 'system';
  static const String chineseLanguageCode = 'zh';
  static const String englishLanguageCode = 'en';

  /// Normalizes a raw locale tag or language code to its lowercase primary
  /// language subtag (e.g. `zh-Hant-TW` -> `zh`, `en_US` -> `en`).
  static String normalizePrimarySubtag(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final normalized = trimmed.replaceAll('_', '-');
    final primary = normalized.split('-').first.toLowerCase();
    return primary;
  }

  /// Resolves the language code strictly from the FIRST entry of [systemLocales].
  /// Returns `'zh'` for any Chinese variant and `'en'` for English, any other
  /// language, or an empty list.
  static String resolveLanguageCodeFromLocaleList(List<Locale> systemLocales) {
    if (systemLocales.isEmpty) {
      return englishLanguageCode;
    }

    final first = systemLocales.first;
    final primarySubtag = normalizePrimarySubtag(first.languageCode);
    if (primarySubtag == chineseLanguageCode) {
      return chineseLanguageCode;
    }
    return englishLanguageCode;
  }

  /// Resolves the language code strictly from the platform's first preferred locale.
  static String resolveSystemPrimaryLanguageCode([List<Locale>? localesOverride]) {
    final locales = localesOverride ?? PlatformDispatcher.instance.locales;
    return resolveLanguageCodeFromLocaleList(locales);
  }

  /// Resolves the system primary [Locale] (`Locale('zh')` or `Locale('en')`).
  static Locale resolveSystemPrimaryLocale([List<Locale>? localesOverride]) {
    return Locale(resolveSystemPrimaryLanguageCode(localesOverride));
  }

  /// Resolves the effective language code considering an optional explicit
  /// user [manualOverride]. When [manualOverride] is null, empty, or
  /// [systemLocaleSentinel], falls back strictly to the system primary locale.
  static String resolveEffectiveLanguageCode({
    String? manualOverride,
    List<Locale>? systemLocales,
    Iterable<String>? supportedLanguageCodes,
  }) {
    final trimmed = manualOverride?.trim() ?? '';
    if (trimmed.isNotEmpty && trimmed.toLowerCase() != systemLocaleSentinel) {
      final primary = normalizePrimarySubtag(trimmed);
      if (primary == chineseLanguageCode) {
        return chineseLanguageCode;
      }
      if (supportedLanguageCodes == null || supportedLanguageCodes.contains(primary)) {
        return primary.isNotEmpty ? primary : englishLanguageCode;
      }
      return englishLanguageCode;
    }

    return resolveSystemPrimaryLanguageCode(systemLocales);
  }

  static bool isChineseLanguageCode(String languageCode) {
    return normalizePrimarySubtag(languageCode) == chineseLanguageCode;
  }
}
