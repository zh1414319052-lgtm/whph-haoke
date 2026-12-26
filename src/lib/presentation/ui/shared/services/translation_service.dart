import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization_multi/easy_localization_multi.dart';
import 'package:easy_localization_yaml/easy_localization_yaml.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mediatr/mediatr.dart';
import 'package:whph/core/application/features/settings/commands/save_setting_command.dart';
import 'package:whph/core/application/features/settings/queries/get_setting_query.dart';
import 'package:whph/core/application/features/widget/services/widget_service/widget_service.dart';
import 'package:whph/core/domain/features/settings/setting.dart';
import 'package:whph/main.dart' show container;
import 'package:whph/core/domain/shared/utils/logger.dart';
import 'package:whph/presentation/ui/features/notifications/services/reminder_service.dart';
import 'package:whph/presentation/ui/features/settings/pages/settings_page.dart';
import 'package:whph/presentation/ui/shared/constants/setting_keys.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_translation_service.dart';
import 'package:whph/presentation/ui/shared/services/background_translation_service.dart';
import 'package:whph/presentation/ui/shared/utils/app_locale_resolver.dart';

class TranslationService implements ITranslationService {
  static const _supportedLocales = [
    Locale('cs'), // Czech
    Locale('da'), // Danish
    Locale('de'), // German
    Locale('el'), // Greek
    Locale('en'), // English
    Locale('es'), // Spanish
    Locale('fi'), // Finnish
    Locale('fr'), // French
    Locale('it'), // Italian
    Locale('ja'), // Japanese
    Locale('ko'), // Korean
    Locale('nl'), // Dutch
    Locale('no'), // Norwegian
    Locale('pl'), // Polish
    Locale('pt'), // Portuguese
    Locale('ro'), // Romanian
    Locale('ru'), // Russian
    Locale('sl'), // Slovenian
    Locale('sv'), // Swedish
    Locale('tr'), // Turkish
    Locale('uk'), // Ukrainian
    Locale('zh'), // Chinese
  ];

  static final Set<String> _supportedLanguageCodes = _supportedLocales.map((l) => l.languageCode).toSet();

  String? _manualLocaleOverride;

  /// True when the app dynamically tracks the OS primary preferred language.
  bool get isFollowingSystemLanguage =>
      _manualLocaleOverride == null ||
      _manualLocaleOverride!.isEmpty ||
      _manualLocaleOverride == AppLocaleResolver.systemLocaleSentinel;

  Locale get _effectiveStartLocale => Locale(
        AppLocaleResolver.resolveEffectiveLanguageCode(
          manualOverride: _manualLocaleOverride,
          supportedLanguageCodes: _supportedLanguageCodes,
        ),
      );

  @override
  Future<void> init() async {
    await EasyLocalization.ensureInitialized();
    await _loadManualLocaleOverride();

    // Initialize background translation service and align with effective locale
    await BackgroundTranslationService().initialize();
    await BackgroundTranslationService().syncEffectiveLocale(_effectiveStartLocale.languageCode);
  }

  Future<void> _loadManualLocaleOverride() async {
    try {
      final mediator = container.resolve<Mediator>();
      final response = await mediator.send<GetSettingQuery, GetSettingQueryResponse?>(
        GetSettingQuery(key: SettingKeys.manualLocale),
      );
      final raw = response?.value.trim() ?? '';
      if (raw.isEmpty || raw.toLowerCase() == AppLocaleResolver.systemLocaleSentinel) {
        _manualLocaleOverride = null;
      } else {
        _manualLocaleOverride = AppLocaleResolver.resolveEffectiveLanguageCode(
          manualOverride: raw,
          supportedLanguageCodes: _supportedLanguageCodes,
        );
      }
    } catch (e) {
      _manualLocaleOverride = null;
      Logger.debug('TranslationService: No manual locale override found, following system primary language: $e');
    }
  }

  Future<void> _persistManualLocaleOverride(String? languageCode) async {
    final valueToStore = (languageCode == null ||
            languageCode.trim().isEmpty ||
            languageCode.trim().toLowerCase() == AppLocaleResolver.systemLocaleSentinel)
        ? AppLocaleResolver.systemLocaleSentinel
        : AppLocaleResolver.resolveEffectiveLanguageCode(
            manualOverride: languageCode,
            supportedLanguageCodes: _supportedLanguageCodes,
          );
    _manualLocaleOverride = valueToStore == AppLocaleResolver.systemLocaleSentinel ? null : valueToStore;

    try {
      final mediator = container.resolve<Mediator>();
      await mediator.send<SaveSettingCommand, SaveSettingCommandResponse>(
        SaveSettingCommand(
          key: SettingKeys.manualLocale,
          value: valueToStore,
          valueType: SettingValueType.string,
        ),
      );
    } catch (e) {
      Logger.error('TranslationService: Failed to persist manual locale override: $e');
    }
  }

  Future<void> _refreshAuxiliaryLocaleConsumers() async {
    try {
      final reminderService = container.resolve<ReminderService>();
      await reminderService.refreshAllRemindersForLanguageChange();
    } catch (e) {
      Logger.error('TranslationService: Failed to refresh reminders for language change: $e');
    }

    try {
      final widgetService = container.resolve<WidgetService>();
      await widgetService.updateWidget();
    } catch (e) {
      Logger.debug('TranslationService: Skipping widget refresh on language change: $e');
    }
  }

  /// Re-applies the OS primary preferred language when the user has not chosen
  /// a manual override (for example, on `didChangeLocales`).
  Future<void> syncWithSystemLocale(BuildContext context, [List<Locale>? localesOverride]) async {
    if (!isFollowingSystemLanguage) return;

    final targetLocale = AppLocaleResolver.resolveSystemPrimaryLocale(localesOverride);
    await BackgroundTranslationService().syncEffectiveLocale(targetLocale.languageCode);

    if (context.mounted && context.locale.languageCode != targetLocale.languageCode) {
      await context.setLocale(targetLocale);
      await _refreshAuxiliaryLocaleConsumers();
    }
  }

  @override
  String translate(String key, {Map<String, String>? namedArgs}) {
    String translation = key.tr(namedArgs: namedArgs);

    // If EasyLocalization failed (translation equals key), try background service
    if (translation == key) {
      final backgroundTranslation = BackgroundTranslationService().translate(key, namedArgs: namedArgs);
      if (backgroundTranslation != key) {
        return backgroundTranslation;
      }

      if (kDebugMode) {
        Logger.error('[Error] [TranslationService] Translation not found for key: $key');
      }
    }

    return translation;
  }

  @override
  Future<void> changeLanguage(BuildContext context, String languageCode) async {
    await changeLanguageWithoutNavigation(context, languageCode);

    if (context.mounted) Navigator.of(context).pushReplacementNamed(SettingsPage.route);
  }

  @override
  Future<void> changeLanguageWithoutNavigation(BuildContext context, String languageCode) async {
    final isSystemSelection = languageCode.trim().isEmpty ||
        languageCode.trim().toLowerCase() == AppLocaleResolver.systemLocaleSentinel;

    await _persistManualLocaleOverride(isSystemSelection ? null : languageCode);

    final targetCode = AppLocaleResolver.resolveEffectiveLanguageCode(
      manualOverride: _manualLocaleOverride,
      supportedLanguageCodes: _supportedLanguageCodes,
    );

    if (context.mounted) {
      await context.setLocale(Locale(targetCode));
    }

    // Sync locale for background notifications and widgets without freezing system detection
    await BackgroundTranslationService().syncEffectiveLocale(targetCode);
    await _refreshAuxiliaryLocaleConsumers();
  }

  @override
  String getCurrentLanguage(BuildContext context) => context.locale.languageCode;

  @override
  Widget wrapWithTranslations(Widget child) {
    return EasyLocalization(
      supportedLocales: _supportedLocales,
      path: 'null',
      startLocale: _effectiveStartLocale,
      fallbackLocale: const Locale('en'),
      saveLocale: false,
      useOnlyLangCode: true,
      assetLoader: MultiAssetLoader([
        YamlAssetLoader(directory: 'lib/presentation/ui/shared/assets/locales'),
        YamlAssetLoader(directory: 'lib/presentation/ui/features/about/assets/locales'),
        YamlAssetLoader(directory: 'lib/presentation/ui/features/app_usages/assets/locales'),
        YamlAssetLoader(directory: 'lib/presentation/ui/features/calendar/assets/locales'),
        YamlAssetLoader(directory: 'lib/presentation/ui/features/habits/assets/locales'),
        YamlAssetLoader(directory: 'lib/presentation/ui/features/notes/assets/locales'),
        YamlAssetLoader(directory: 'lib/presentation/ui/features/settings/assets/locales'),
        YamlAssetLoader(directory: 'lib/presentation/ui/features/tags/assets/locales'),
        YamlAssetLoader(directory: 'lib/presentation/ui/features/sync/assets/locales'),
        YamlAssetLoader(directory: 'lib/presentation/ui/features/tasks/assets/locales'),
      ]),
      child: child,
    );
  }
}
