import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mediatr/mediatr.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:whph/core/application/features/settings/commands/save_setting_command.dart';
import 'package:whph/core/application/features/settings/queries/get_setting_query.dart';
import 'package:whph/core/domain/features/settings/setting.dart';
import 'package:whph/core/domain/shared/utils/logger.dart';
import 'package:whph/main.dart';
import 'package:whph/presentation/ui/shared/components/haoke_update_dialog.dart';
import 'package:whph/presentation/ui/shared/constants/setting_keys.dart';

class HaokeUpdateRelease {
  final String releaseId;
  final String softwareId;
  final int versionCode;
  final String versionName;
  final String publishedAt;
  final String notesZh;
  final String notesEn;
  final String pageUrl;
  final String actionUrl;
  final String sha256;
  final int sizeBytes;

  const HaokeUpdateRelease({
    required this.releaseId,
    required this.softwareId,
    required this.versionCode,
    required this.versionName,
    required this.publishedAt,
    required this.notesZh,
    required this.notesEn,
    required this.pageUrl,
    required this.actionUrl,
    required this.sha256,
    required this.sizeBytes,
  });

  factory HaokeUpdateRelease.fromMap(Map<Object?, Object?> map) {
    return HaokeUpdateRelease(
      releaseId: (map['releaseId'] ?? '').toString(),
      softwareId: (map['softwareId'] ?? '').toString(),
      versionCode: (map['versionCode'] as num?)?.toInt() ?? 0,
      versionName: (map['versionName'] ?? '').toString(),
      publishedAt: (map['publishedAt'] ?? '').toString(),
      notesZh: (map['notesZh'] ?? '').toString(),
      notesEn: (map['notesEn'] ?? '').toString(),
      pageUrl: (map['pageUrl'] ?? '').toString(),
      actionUrl: (map['actionUrl'] ?? '').toString(),
      sha256: (map['sha256'] ?? '').toString(),
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
    );
  }

  String notesForLanguage(String languageCode) {
    final isZh = languageCode.trim().toLowerCase().startsWith('zh');
    final primary = isZh ? notesZh.trim() : notesEn.trim();
    if (primary.isNotEmpty) return primary;
    return isZh ? notesEn.trim() : notesZh.trim();
  }
}

enum HaokeUpdateAvailability {
  available,
  current,
  none,
  withdrawn,
  incompatible,
  throttled,
  suppressed,
  deferred,
  cancelled,
  error,
}

class HaokeUpdateCheckResult {
  final HaokeUpdateAvailability availability;
  final HaokeUpdateRelease? release;
  final int? expiresAtMs;
  final String? errorCode;
  final int? retryAfterMs;

  const HaokeUpdateCheckResult({
    required this.availability,
    this.release,
    this.expiresAtMs,
    this.errorCode,
    this.retryAfterMs,
  });
}

class HaokeUpdateReminderState {
  final String scope;
  final int? lastCheckAtMs;
  final int? promptedVersionCode;
  final int? ignoredVersionCode;
  final int? snoozedVersionCode;
  final int snoozedUntilMs;

  const HaokeUpdateReminderState({
    required this.scope,
    this.lastCheckAtMs,
    this.promptedVersionCode,
    this.ignoredVersionCode,
    this.snoozedVersionCode,
    this.snoozedUntilMs = 0,
  });

  HaokeUpdateReminderState copyWith({
    String? scope,
    int? lastCheckAtMs,
    int? promptedVersionCode,
    int? ignoredVersionCode,
    int? snoozedVersionCode,
    bool clearSnooze = false,
    int? snoozedUntilMs,
  }) {
    return HaokeUpdateReminderState(
      scope: scope ?? this.scope,
      lastCheckAtMs: lastCheckAtMs ?? this.lastCheckAtMs,
      promptedVersionCode: promptedVersionCode ?? this.promptedVersionCode,
      ignoredVersionCode: ignoredVersionCode ?? this.ignoredVersionCode,
      snoozedVersionCode: clearSnooze ? null : (snoozedVersionCode ?? this.snoozedVersionCode),
      snoozedUntilMs: clearSnooze ? 0 : (snoozedUntilMs ?? this.snoozedUntilMs),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'scope': scope,
        if (lastCheckAtMs != null) 'lastCheckAtMs': lastCheckAtMs,
        if (promptedVersionCode != null) 'promptedVersionCode': promptedVersionCode,
        if (ignoredVersionCode != null) 'ignoredVersionCode': ignoredVersionCode,
        if (snoozedVersionCode != null) 'snoozedVersionCode': snoozedVersionCode,
        'snoozedUntilMs': snoozedUntilMs,
      };

  static HaokeUpdateReminderState? tryParse(String raw, String expectedScope) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('INVALID_STORED_STATE');
    }
    if (decoded['scope'] != expectedScope) {
      // Different package/channel/certificate identity -> start isolated fresh state
      return null;
    }
    final snoozedUntil = decoded['snoozedUntilMs'];
    if (snoozedUntil is! int || snoozedUntil < 0) {
      throw const FormatException('INVALID_STORED_STATE');
    }
    return HaokeUpdateReminderState(
      scope: expectedScope,
      lastCheckAtMs: _optInt(decoded['lastCheckAtMs']),
      promptedVersionCode: _optInt(decoded['promptedVersionCode']),
      ignoredVersionCode: _optInt(decoded['ignoredVersionCode']),
      snoozedVersionCode: _optInt(decoded['snoozedVersionCode']),
      snoozedUntilMs: snoozedUntil,
    );
  }

  static int? _optInt(dynamic v) {
    if (v == null) return null;
    if (v is int && v >= 0) return v;
    throw const FormatException('INVALID_STORED_STATE');
  }
}

abstract class IHaokeUpdateTransport {
  Future<String> resolveScope();
  Future<HaokeUpdateCheckResult> fetchAndVerify();
  Future<void> cancel();
}

abstract class IHaokeUpdateStore {
  Future<String?> readRaw();
  Future<void> writeRaw(String raw);
}

class MethodChannelHaokeUpdateTransport implements IHaokeUpdateTransport {
  static const MethodChannel _channel = MethodChannel('me.ahmetcetinkaya.whph/haoke_updates');

  @override
  Future<String> resolveScope() async {
    final map = await _channel.invokeMapMethod<Object?, Object?>('getInstalledIdentity');
    if (map == null) return '85c992edba86fc20|me.ahmetcetinkaya.whph|Android|stable';
    return '${map['softwareId']}|${map['applicationId']}|${map['platform']}|${map['channel']}|${map['certificateSha256']}';
  }

  @override
  Future<HaokeUpdateCheckResult> fetchAndVerify() async {
    final map = await _channel.invokeMapMethod<Object?, Object?>('checkForUpdates');
    if (map == null) {
      return const HaokeUpdateCheckResult(
        availability: HaokeUpdateAvailability.error,
        errorCode: 'UNAVAILABLE',
      );
    }
    final availabilityStr = (map['availability'] ?? 'error').toString();
    final expiresAtMs = (map['expiresAtMs'] as num?)?.toInt();
    final errorCode = map['errorCode']?.toString();
    final relRaw = map['release'];
    final release = relRaw is Map<Object?, Object?> ? HaokeUpdateRelease.fromMap(relRaw) : null;

    final availability = switch (availabilityStr) {
      'available' => HaokeUpdateAvailability.available,
      'current' => HaokeUpdateAvailability.current,
      'none' => HaokeUpdateAvailability.none,
      'withdrawn' => HaokeUpdateAvailability.withdrawn,
      'incompatible' => HaokeUpdateAvailability.incompatible,
      _ => HaokeUpdateAvailability.error,
    };

    return HaokeUpdateCheckResult(
      availability: availability,
      release: release,
      expiresAtMs: expiresAtMs,
      errorCode: errorCode,
    );
  }

  @override
  Future<void> cancel() async {
    try {
      await _channel.invokeMethod<bool>('cancelCheck');
    } catch (_) {}
  }
}

class MediatorHaokeUpdateStore implements IHaokeUpdateStore {
  final Mediator Function() _mediatorProvider;

  MediatorHaokeUpdateStore({Mediator Function()? mediatorProvider})
      : _mediatorProvider = mediatorProvider ?? (() => container.resolve<Mediator>());

  @override
  Future<String?> readRaw() async {
    final setting = await _mediatorProvider().send<GetSettingQuery, Setting?>(
      GetSettingQuery(key: SettingKeys.haokeUpdateState),
    );
    if (setting == null || setting.value.trim().isEmpty) return null;
    return setting.value;
  }

  @override
  Future<void> writeRaw(String raw) async {
    await _mediatorProvider().send(
      SaveSettingCommand(
        key: SettingKeys.haokeUpdateState,
        value: raw,
        valueType: SettingValueType.string,
      ),
    );
  }
}

class _ActiveOffer {
  final HaokeUpdateRelease release;
  final int expiresAtMs;
  final int generation;

  const _ActiveOffer({
    required this.release,
    required this.expiresAtMs,
    required this.generation,
  });
}

/// Manages Haoke signed client update checks, bounded foreground retries, and reminder state.
class HaokeUpdateService {
  static const int dayMs = 86400000;
  static const int automaticDebounceMs = 60000;
  static const List<Duration> retryBackoffs = <Duration>[
    Duration(minutes: 1),
    Duration(minutes: 5),
  ];

  static final HaokeUpdateService instance = HaokeUpdateService();

  final IHaokeUpdateTransport _transport;
  final IHaokeUpdateStore _store;
  final int Function() _nowMs;
  final bool Function() _isSupportedPlatform;

  bool _foreground = false;
  bool _canPrompt = false;
  bool _disposed = false;
  bool _dialogShowing = false;
  int _generation = 0;
  int _sessionRetryCount = 0;
  String? _cachedScope;
  Timer? _retryTimer;
  Future<HaokeUpdateCheckResult>? _inFlight;
  bool _inFlightManual = false;
  _ActiveOffer? _activeOffer;
  Future<void> _stateSerial = Future<void>.value();

  HaokeUpdateService({
    IHaokeUpdateTransport? transport,
    IHaokeUpdateStore? store,
    int Function()? nowMs,
    bool Function()? isSupportedPlatform,
  })  : _transport = transport ?? MethodChannelHaokeUpdateTransport(),
        _store = store ?? MediatorHaokeUpdateStore(),
        _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _isSupportedPlatform = isSupportedPlatform ?? (() => Platform.isAndroid);

  bool get isSupported => _isSupportedPlatform();
  bool get hasPendingRetry => _retryTimer != null;

  void setLifecycle({required bool foreground, required bool canPrompt}) {
    if (_disposed) return;
    final changed = _foreground != foreground || _canPrompt != canPrompt;
    _foreground = foreground;
    _canPrompt = canPrompt;
    if (changed && (!foreground || !canPrompt)) {
      cancelPending();
    } else if (foreground && canPrompt) {
      // Fresh foreground visit resets bounded retry budget for transient errors.
      _sessionRetryCount = 0;
    }
  }

  void cancelPending() {
    _generation++;
    _retryTimer?.cancel();
    _retryTimer = null;
    _activeOffer = null;
    if (_inFlight != null) {
      unawaited(_transport.cancel());
    }
  }

  void dispose() {
    cancelPending();
    _disposed = true;
  }

  bool _isSuppressed(HaokeUpdateReminderState state, int versionCode, int now) {
    if (state.ignoredVersionCode == versionCode) return true;
    if (state.snoozedVersionCode == null || state.snoozedVersionCode == versionCode) {
      if (state.snoozedUntilMs > now) return true;
      if (state.snoozedVersionCode == versionCode && state.snoozedUntilMs > 0) {
        // Explicit 24h "Later" snooze expired -> re-arm this version once!
        return false;
      }
    }
    return state.promptedVersionCode == versionCode;
  }

  Future<T> _mutateState<T>(
    FutureOr<T> Function(HaokeUpdateReminderState state, void Function(HaokeUpdateReminderState) setNext) action,
  ) {
    final completer = Completer<T>();
    _stateSerial = _stateSerial.then((_) async {
      try {
        final scope = _cachedScope ??= await _transport.resolveScope();
        final raw = await _store.readRaw();
        HaokeUpdateReminderState state;
        if (raw == null) {
          state = HaokeUpdateReminderState(scope: scope);
        } else {
          state = HaokeUpdateReminderState.tryParse(raw, scope) ?? HaokeUpdateReminderState(scope: scope);
        }
        HaokeUpdateReminderState? updated;
        final result = await action(state, (next) => updated = next);
        if (updated != null) {
          await _store.writeRaw(jsonEncode(updated!.toJson()));
        }
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<HaokeUpdateCheckResult> check({bool manual = false}) {
    if (_disposed || !isSupported) {
      return Future<HaokeUpdateCheckResult>.value(
        const HaokeUpdateCheckResult(availability: HaokeUpdateAvailability.deferred),
      );
    }
    if (!manual && (!_foreground || !_canPrompt)) {
      return Future<HaokeUpdateCheckResult>.value(
        const HaokeUpdateCheckResult(availability: HaokeUpdateAvailability.deferred),
      );
    }
    if (_inFlight != null) {
      if (manual) _inFlightManual = true;
      return _inFlight!;
    }

    _retryTimer?.cancel();
    _retryTimer = null;
    _activeOffer = null;
    _inFlightManual = manual;
    final myGen = _generation;

    final future = _runCheck(myGen);
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
        _inFlightManual = false;
      }
    });
    return future;
  }

  Future<HaokeUpdateCheckResult> _runCheck(int myGen) async {
    bool isStillValid() => !_disposed && myGen == _generation && (_inFlightManual || (_foreground && _canPrompt));

    try {
      HaokeUpdateCheckResult? throttledResult;
      await _mutateState<void>((state, setNext) {
        if (!isStillValid()) return;
        final now = _nowMs();
        final last = state.lastCheckAtMs;
        if (!_inFlightManual && last != null) {
          final elapsed = now - last;
          if (elapsed >= 0 && elapsed < automaticDebounceMs) {
            throttledResult = HaokeUpdateCheckResult(
              availability: HaokeUpdateAvailability.throttled,
              retryAfterMs: automaticDebounceMs - elapsed,
            );
            return;
          }
        }
        setNext(state.copyWith(lastCheckAtMs: now));
      });

      if (!isStillValid()) {
        return const HaokeUpdateCheckResult(availability: HaokeUpdateAvailability.cancelled);
      }
      if (throttledResult != null) {
        return throttledResult!;
      }

      final remote = await _transport.fetchAndVerify();
      if (!isStillValid()) {
        return const HaokeUpdateCheckResult(availability: HaokeUpdateAvailability.cancelled);
      }
      if (remote.availability == HaokeUpdateAvailability.error) {
        return remote;
      }
      if (remote.availability != HaokeUpdateAvailability.available || remote.release == null) {
        _sessionRetryCount = 0;
        return remote;
      }

      final release = remote.release!;
      final expiresAtMs = remote.expiresAtMs ?? 0;
      if (expiresAtMs <= _nowMs()) {
        return const HaokeUpdateCheckResult(
          availability: HaokeUpdateAvailability.error,
          errorCode: 'EXPIRED_OR_FUTURE',
        );
      }

      bool suppressed = false;
      await _mutateState<void>((state, _) {
        suppressed = _isSuppressed(state, release.versionCode, _nowMs());
      });

      if (!isStillValid()) {
        return const HaokeUpdateCheckResult(availability: HaokeUpdateAvailability.cancelled);
      }
      _sessionRetryCount = 0;

      if (!_inFlightManual && suppressed) {
        return const HaokeUpdateCheckResult(availability: HaokeUpdateAvailability.suppressed);
      }

      _activeOffer = _ActiveOffer(
        release: release,
        expiresAtMs: expiresAtMs,
        generation: myGen,
      );
      return HaokeUpdateCheckResult(
        availability: HaokeUpdateAvailability.available,
        release: release,
        expiresAtMs: expiresAtMs,
      );
    } catch (e, st) {
      Logger.error('HaokeUpdateService: check failed', error: e, stackTrace: st);
      if (!isStillValid()) {
        return const HaokeUpdateCheckResult(availability: HaokeUpdateAvailability.cancelled);
      }
      return const HaokeUpdateCheckResult(
        availability: HaokeUpdateAvailability.error,
        errorCode: 'UNAVAILABLE',
      );
    }
  }

  /// Presents the currently verified offer, persisting acknowledged version strictly at the
  /// synchronous UI presentation boundary (rolling back if route/lifecycle turns unsafe).
  Future<bool> present(
    void Function(HaokeUpdateRelease release) showUi, {
    bool manual = false,
  }) async {
    final offer = _activeOffer;
    if (offer == null) return false;
    bool ready() =>
        identical(_activeOffer, offer) &&
        !_disposed &&
        offer.generation == _generation &&
        offer.expiresAtMs > _nowMs() &&
        (manual || (_foreground && _canPrompt));

    if (!ready()) return false;

    try {
      return await _mutateState<bool>((state, _) async {
        if (!ready()) return false;
        if (!manual && _isSuppressed(state, offer.release.versionCode, _nowMs())) {
          return false;
        }
        final previousRaw = jsonEncode(state.toJson());
        final next = state.copyWith(
          promptedVersionCode: offer.release.versionCode,
          clearSnooze: true,
        );
        await _store.writeRaw(jsonEncode(next.toJson()));
        if (!ready()) {
          await _store.writeRaw(previousRaw);
          return false;
        }
        try {
          showUi(offer.release);
          return true;
        } catch (e) {
          await _store.writeRaw(previousRaw);
          rethrow;
        }
      });
    } catch (e, st) {
      Logger.error('HaokeUpdateService: failed to persist presentation state', error: e, stackTrace: st);
      return false;
    }
  }

  Future<void> ignoreVersion(int versionCode) async {
    await _mutateState<void>((state, setNext) {
      setNext(state.copyWith(ignoredVersionCode: versionCode, clearSnooze: true));
    });
    if (_activeOffer?.release.versionCode == versionCode) {
      _activeOffer = null;
    }
  }

  Future<void> snoozeVersion(int versionCode) async {
    final until = _nowMs() + dayMs;
    await _mutateState<void>((state, setNext) {
      setNext(state.copyWith(snoozedVersionCode: versionCode, snoozedUntilMs: until));
    });
    if (_activeOffer?.release.versionCode == versionCode) {
      _activeOffer = null;
    }
  }

  static bool isTrustedHaokeReleaseUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.scheme != 'https') return false;
    if (uri.host != 'haoke.org' && uri.host != 'www.haoke.org') return false;
    if (uri.hasPort || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) return false;
    return uri.path.startsWith('/software/') || uri.path.startsWith('/api/client-updates/v2/releases/');
  }

  Future<bool> openVerifiedReleasePage(HaokeUpdateRelease release) async {
    final targetUrl = isTrustedHaokeReleaseUrl(release.pageUrl) ? release.pageUrl : release.actionUrl;
    if (!isTrustedHaokeReleaseUrl(targetUrl)) return false;
    return launchUrl(Uri.parse(targetUrl), mode: LaunchMode.externalApplication);
  }

  /// Triggers a quiet foreground automatic check with bounded session retries (1m -> 5m).
  Future<void> triggerAutomaticCheck(GlobalKey<NavigatorState> navigatorKey) async {
    if (!isSupported || _disposed || !_foreground || !_canPrompt || _dialogShowing) return;

    final result = await check(manual: false);
    if (_disposed || !_foreground || !_canPrompt) return;

    if (result.availability == HaokeUpdateAvailability.available && result.release != null) {
      final navContext = navigatorKey.currentContext;
      if (navContext == null || !navContext.mounted || _dialogShowing) return;
      await _presentDialog(navContext, manual: false);
      return;
    }

    if ((result.availability == HaokeUpdateAvailability.error ||
            result.availability == HaokeUpdateAvailability.throttled) &&
        _sessionRetryCount < retryBackoffs.length) {
      final delay = result.availability == HaokeUpdateAvailability.throttled && result.retryAfterMs != null
          ? Duration(milliseconds: result.retryAfterMs!.clamp(5000, 300000))
          : retryBackoffs[_sessionRetryCount];
      _sessionRetryCount++;
      _retryTimer?.cancel();
      _retryTimer = Timer(delay, () {
        _retryTimer = null;
        if (!_disposed && _foreground && _canPrompt) {
          unawaited(triggerAutomaticCheck(navigatorKey));
        }
      });
    }
  }

  /// User-initiated check from Settings > About (bypasses debounce & reminder suppression,
  /// never bypasses Ed25519 signature, identity, expiry, or anti-rollback checks).
  Future<void> checkManual(BuildContext context, {required bool isChinese}) async {
    if (!isSupported) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await check(manual: true);
    if (!context.mounted) return;

    if (result.availability == HaokeUpdateAvailability.available && result.release != null) {
      await _presentDialog(context, manual: true);
      return;
    }

    final message = switch (result.availability) {
      HaokeUpdateAvailability.current ||
      HaokeUpdateAvailability.none ||
      HaokeUpdateAvailability.withdrawn =>
        isChinese ? '当前已是最新浩科版' : 'You are on the latest Haoke edition',
      HaokeUpdateAvailability.incompatible =>
        isChinese ? '发现新版本，但暂不兼容当前设备系统或架构' : 'A newer release exists, but it is not compatible with this device',
      HaokeUpdateAvailability.cancelled || HaokeUpdateAvailability.deferred => null,
      _ => isChinese ? '检查更新失败，请稍后重试' : 'Could not check for updates right now. Please try again later.',
    };

    if (message != null && messenger != null) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _presentDialog(BuildContext context, {required bool manual}) async {
    if (_dialogShowing || !context.mounted) return;
    await present(
      (release) {
        if (!context.mounted || _dialogShowing) return;
        _dialogShowing = true;
        unawaited(
          showDialog<void>(
            context: context,
            barrierDismissible: true,
            builder: (dialogContext) => HaokeUpdateDialog(
              release: release,
              onOpenReleasePage: () async {
                Navigator.of(dialogContext).pop();
                await openVerifiedReleasePage(release);
              },
              onLater: () async {
                Navigator.of(dialogContext).pop();
                await snoozeVersion(release.versionCode);
              },
              onIgnore: () async {
                Navigator.of(dialogContext).pop();
                await ignoreVersion(release.versionCode);
              },
            ),
          ).whenComplete(() {
            _dialogShowing = false;
          }),
        );
      },
      manual: manual,
    );
  }
}
