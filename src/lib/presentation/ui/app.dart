import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:whph/core/application/features/settings/services/auto_backup_service.dart';
import 'package:whph/core/domain/shared/constants/app_info.dart';
import 'package:whph/presentation/ui/app/services/app_initialization_service.dart';
import 'package:whph/presentation/ui/app/services/app_lifecycle_service.dart';
import 'package:whph/presentation/ui/shared/constants/app_routes.dart';
import 'package:acore/acore.dart';
import 'package:mediatr/mediatr.dart';
import 'package:whph/core/application/shared/services/abstraction/i_setup_service.dart';
import 'package:whph/presentation/ui/features/about/services/abstraction/i_support_dialog_service.dart';
import 'package:whph/presentation/ui/features/about/services/abstraction/i_changelog_dialog_service.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_system_tray_service.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_theme_service.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_translation_service.dart';
import 'package:whph/presentation/ui/shared/services/background_translation_service.dart';
import 'package:whph/presentation/ui/shared/services/translation_service.dart';
import 'package:whph/presentation/ui/shared/state/app_startup_error_state.dart';
import 'package:whph/presentation/ui/shared/widgets/startup_error_screen.dart';
import 'package:whph/presentation/ui/shared/services/startup_error_reporter_service.dart';
import 'package:whph/presentation/ui/shared/utils/context_manager.dart';
import 'package:whph/presentation/ui/shared/services/mcp_runtime_service.dart';
import 'package:whph/presentation/ui/shared/services/haoke_update_service.dart';

class App extends StatefulWidget {
  const App({
    super.key,
    required this.navigatorKey,
    required this.container,
    this.startupErrorState,
    this.initialRoute,
  });

  static final GlobalKey repaintBoundaryKey = GlobalKey();

  final GlobalKey<NavigatorState> navigatorKey;
  final IContainer container;
  final AppStartupErrorState? startupErrorState;
  final String? initialRoute;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> with WidgetsBindingObserver {
  late final AppInitializationService _initializationService;
  late final AppLifecycleService _lifecycleService;
  late final IThemeService _themeService;
  late final ITranslationService _translationService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _initializationService = AppInitializationService(
      widget.container.resolve<Mediator>(),
      widget.container.resolve<ISupportDialogService>(),
      widget.container.resolve<IChangelogDialogService>(),
      widget.container.resolve<ISetupService>(),
    );

    _lifecycleService = AppLifecycleService(
      widget.container.resolve<ISystemTrayService>(),
      widget.container.resolve<McpRuntimeService>(),
    );

    _themeService = widget.container.resolve<IThemeService>();
    _translationService = widget.container.resolve<ITranslationService>();

    _lifecycleService.initialize();
    _initializeApp();
  }

  @override
  void dispose() {
    HaokeUpdateService.instance.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _lifecycleService.dispose();
    ContextManager.clearContext();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      HaokeUpdateService.instance.setLifecycle(foreground: true, canPrompt: true);
      unawaited(HaokeUpdateService.instance.triggerAutomaticCheck(widget.navigatorKey));
    } else {
      HaokeUpdateService.instance.setLifecycle(foreground: false, canPrompt: false);
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    super.didChangeLocales(locales);
    if (!mounted) return;
    final service = _translationService;
    if (service is TranslationService) {
      service.syncWithSystemLocale(context, locales);
    }
  }

  /// Initialize app-level services and dialogs
  void _initializeApp() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _waitForNavigatorContext();
    });
  }

  /// Wait for navigator context to be available before initializing
  void _waitForNavigatorContext() {
    if (widget.navigatorKey.currentContext != null) {
      _runInitialization();
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.navigatorKey.currentContext != null) {
        _runInitialization();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.navigatorKey.currentContext != null) {
            _runInitialization();
          }
        });
      }
    });
  }

  /// Run initialization once context is available
  Future<void> _runInitialization() async {
    final navContext = widget.navigatorKey.currentContext;
    if (navContext != null) {
      ContextManager.setContext(navContext);
    }
    await _initializationService.initializeApp(widget.navigatorKey);
    await _syncCurrentLocaleForNotifications();
    // Run local scheduled auto-backup lazily in the background without blocking startup
    unawaited(Future<void>.delayed(const Duration(seconds: 4), () async {
      try {
        await AutoBackupService().runIfDue();
      } catch (_) {}
    }));
    // Trigger quiet foreground Haoke signed update check once UI is settled
    unawaited(Future<void>.delayed(const Duration(seconds: 2), () async {
      if (!mounted) return;
      HaokeUpdateService.instance.setLifecycle(foreground: true, canPrompt: true);
      await HaokeUpdateService.instance.triggerAutomaticCheck(widget.navigatorKey);
    }));
  }

  /// Sync the active locale to background translation cache without freezing system locale detection
  Future<void> _syncCurrentLocaleForNotifications() async {
    try {
      if (!mounted) return;
      final service = _translationService;
      if (service is TranslationService) {
        await service.syncWithSystemLocale(context);
      }
      if (!mounted) return;
      await BackgroundTranslationService().syncEffectiveLocale(context.locale.languageCode);
    } catch (e) {
      // Error handled silently to not block app initialization
    }
  }

  @override
  Widget build(BuildContext context) {
    final startupErrorState = widget.startupErrorState ?? AppStartupErrorState();
    if (startupErrorState.hasStartupError) {
      final backgroundTranslationService = BackgroundTranslationService();
      final errorReporter = StartupErrorReporterService(startupErrorState, backgroundTranslationService);

      return StartupErrorScreen(
        errorState: startupErrorState,
        translationService: backgroundTranslationService,
        onReportError: errorReporter.reportError,
      );
    }

    return StreamBuilder<void>(
      stream: _themeService.themeChanges,
      builder: (context, snapshot) {
        final activeTheme = _themeService.themeData;
        final isDark = activeTheme.brightness == Brightness.dark;
        final overlayStyle = SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: isDark ? const Color(0xFF211D19) : const Color(0xFFFFFDF8),
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
        );
        SystemChrome.setSystemUIOverlayStyle(overlayStyle);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlayStyle,
          child: RepaintBoundary(
            key: App.repaintBoundaryKey,
            child: MaterialApp(
              navigatorKey: widget.navigatorKey,
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              locale: context.locale,
              title: AppInfo.displayNameForLanguage(context.locale.languageCode),
              theme: activeTheme,
              debugShowCheckedModeBanner: false,
              onGenerateRoute: AppRoutes.onGenerateRoute,
              initialRoute: widget.initialRoute ?? AppRoutes.defaultRouteName,
              onGenerateInitialRoutes: AppRoutes.buildInitialRoutes,
            ),
          ),
        );
      },
    );
  }
}
