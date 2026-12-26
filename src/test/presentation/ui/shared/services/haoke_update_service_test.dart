import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:whph/presentation/ui/shared/services/haoke_update_service.dart';

class _FakeStore implements IHaokeUpdateStore {
  String? raw;
  bool failWrite = false;

  @override
  Future<String?> readRaw() async => raw;

  @override
  Future<void> writeRaw(String value) async {
    if (failWrite) throw StateError('disk full');
    raw = value;
  }
}

class _FakeTransport implements IHaokeUpdateTransport {
  String scope = '85c992edba86fc20|me.ahmetcetinkaya.whph|Android|stable|cert1';
  int fetchCount = 0;
  int cancelCount = 0;
  Future<HaokeUpdateCheckResult> Function()? onFetch;

  @override
  Future<String> resolveScope() async => scope;

  @override
  Future<HaokeUpdateCheckResult> fetchAndVerify() {
    fetchCount++;
    return onFetch!();
  }

  @override
  Future<void> cancel() async {
    cancelCount++;
  }
}

HaokeUpdateRelease _release(int versionCode, String versionName) => HaokeUpdateRelease(
      releaseId: 'rel-$versionCode',
      softwareId: '85c992edba86fc20',
      versionCode: versionCode,
      versionName: versionName,
      publishedAt: '2026-12-26T00:00:00.000Z',
      notesZh: '优化体验',
      notesEn: 'Improvements',
      pageUrl: 'https://haoke.org/software/85c992edba86fc20/releases/v2/Android/stable/rel-$versionCode',
      actionUrl: 'https://haoke.org/api/client-updates/v2/releases/85c992edba86fc20/Android/stable/rel-$versionCode/download',
      sha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      sizeBytes: 30000000,
    );

void main() {
  group('HaokeUpdateService policy', () {
    test('enforces 1-minute automatic debounce while manual bypasses debounce', () async {
      var now = 1700000000000;
      final store = _FakeStore();
      final transport = _FakeTransport()
        ..onFetch = () async => HaokeUpdateCheckResult(
              availability: HaokeUpdateAvailability.none,
              expiresAtMs: now + 3600000,
            );

      final service = HaokeUpdateService(
        transport: transport,
        store: store,
        nowMs: () => now,
        isSupportedPlatform: () => true,
      );
      service.setLifecycle(foreground: true, canPrompt: true);

      final first = await service.check(manual: false);
      expect(first.availability, HaokeUpdateAvailability.none);
      expect(transport.fetchCount, 1);

      // Rapid revisit 15s later -> throttled
      now += 15000;
      final second = await service.check(manual: false);
      expect(second.availability, HaokeUpdateAvailability.throttled);
      expect(transport.fetchCount, 1);

      // Manual check bypasses 1-minute debounce
      final manual = await service.check(manual: true);
      expect(manual.availability, HaokeUpdateAvailability.none);
      expect(transport.fetchCount, 2);

      // After >60s -> automatic check allowed again (no 24h lock after success!)
      now += 61000;
      final third = await service.check(manual: false);
      expect(third.availability, HaokeUpdateAvailability.none);
      expect(transport.fetchCount, 3);
      service.dispose();
    });

    test('acknowledges version at present() boundary across restarts and allows newer versions', () async {
      var now = 1700000000000;
      final store = _FakeStore();
      var offered = _release(93, '0.24.4-haoke.4');
      final transport = _FakeTransport()
        ..onFetch = () async => HaokeUpdateCheckResult(
              availability: HaokeUpdateAvailability.available,
              release: offered,
              expiresAtMs: now + 3600000,
            );

      final service1 = HaokeUpdateService(
        transport: transport,
        store: store,
        nowMs: () => now,
        isSupportedPlatform: () => true,
      );
      service1.setLifecycle(foreground: true, canPrompt: true);

      final res1 = await service1.check(manual: false);
      expect(res1.availability, HaokeUpdateAvailability.available);

      // Fail closed if storage fails during present()
      store.failWrite = true;
      var shownCount = 0;
      final failedPresent = await service1.present((_) => shownCount++, manual: false);
      expect(failedPresent, isFalse);
      expect(shownCount, 0);

      // Storage recovers -> present() succeeds and persists acknowledged version
      store.failWrite = false;
      final okPresent = await service1.present((_) => shownCount++, manual: false);
      expect(okPresent, isTrue);
      expect(shownCount, 1);
      service1.dispose();

      // Simulate restart with fresh service instance sharing the same persistent store
      now += 120000;
      final service2 = HaokeUpdateService(
        transport: transport,
        store: store,
        nowMs: () => now,
        isSupportedPlatform: () => true,
      );
      service2.setLifecycle(foreground: true, canPrompt: true);

      // Same versionCode 93 is suppressed automatically after restart
      final afterRestart = await service2.check(manual: false);
      expect(afterRestart.availability, HaokeUpdateAvailability.suppressed);

      // Manual check still displays it
      final manualCheck = await service2.check(manual: true);
      expect(manualCheck.availability, HaokeUpdateAvailability.available);

      // Newer versionCode 94 becomes eligible automatically
      offered = _release(94, '0.24.5-haoke.1');
      now += 120000;
      final newer = await service2.check(manual: false);
      expect(newer.availability, HaokeUpdateAvailability.available);
      expect(newer.release?.versionCode, 94);
      service2.dispose();
    });

    test('Later snoozes 24h and re-arms; Ignore suppresses permanently', () async {
      var now = 1700000000000;
      final store = _FakeStore();
      final rel93 = _release(93, '0.24.4-haoke.4');
      final transport = _FakeTransport()
        ..onFetch = () async => HaokeUpdateCheckResult(
              availability: HaokeUpdateAvailability.available,
              release: rel93,
              expiresAtMs: now + 72 * 3600000,
            );

      final service = HaokeUpdateService(
        transport: transport,
        store: store,
        nowMs: () => now,
        isSupportedPlatform: () => true,
      );
      service.setLifecycle(foreground: true, canPrompt: true);

      expect((await service.check(manual: false)).availability, HaokeUpdateAvailability.available);
      expect(await service.present((_) {}, manual: false), isTrue);
      await service.snoozeVersion(93);

      // 12 hours later -> still snoozed
      now += 12 * 3600000;
      expect((await service.check(manual: false)).availability, HaokeUpdateAvailability.suppressed);

      // 25 hours later -> re-armed!
      now += 13 * 3600000;
      expect((await service.check(manual: false)).availability, HaokeUpdateAvailability.available);

      // Ignore suppresses indefinitely even 48h later
      await service.ignoreVersion(93);
      now += 48 * 3600000;
      expect((await service.check(manual: false)).availability, HaokeUpdateAvailability.suppressed);

      // Manual check still bypasses ignore
      expect((await service.check(manual: true)).availability, HaokeUpdateAvailability.available);
      service.dispose();
    });

    test('single-flight check cancels cleanly on background lifecycle transition', () async {
      final store = _FakeStore();
      final completer = Completer<HaokeUpdateCheckResult>();
      final transport = _FakeTransport()..onFetch = () => completer.future;

      final service = HaokeUpdateService(
        transport: transport,
        store: store,
        nowMs: () => 1700000000000,
        isSupportedPlatform: () => true,
      );
      service.setLifecycle(foreground: true, canPrompt: true);

      final f1 = service.check(manual: false);
      final f2 = service.check(manual: false);
      await Future<void>.delayed(Duration.zero);
      expect(transport.fetchCount, 1);

      // Leave foreground mid-flight
      service.setLifecycle(foreground: false, canPrompt: false);
      expect(transport.cancelCount, 1);

      completer.complete(const HaokeUpdateCheckResult(availability: HaokeUpdateAvailability.none));
      final r1 = await f1;
      final r2 = await f2;
      expect(r1.availability, HaokeUpdateAvailability.cancelled);
      expect(r2.availability, HaokeUpdateAvailability.cancelled);
      service.dispose();
    });

    test('validates trusted haoke.org release URLs strictly', () {
      expect(
        HaokeUpdateService.isTrustedHaokeReleaseUrl(
          'https://haoke.org/software/85c992edba86fc20/releases/v2/Android/stable/rel-1',
        ),
        isTrue,
      );
      expect(
        HaokeUpdateService.isTrustedHaokeReleaseUrl(
          'http://haoke.org/software/85c992edba86fc20/releases/v2/Android/stable/rel-1',
        ),
        isFalse,
      );
      expect(
        HaokeUpdateService.isTrustedHaokeReleaseUrl(
          'https://evil.example/software/85c992edba86fc20/releases/v2/Android/stable/rel-1',
        ),
        isFalse,
      );
      expect(
        HaokeUpdateService.isTrustedHaokeReleaseUrl(
          'https://haoke.org/software/85c992edba86fc20/releases/v2/Android/stable/rel-1?redirect=evil',
        ),
        isFalse,
      );
    });
  });
}
