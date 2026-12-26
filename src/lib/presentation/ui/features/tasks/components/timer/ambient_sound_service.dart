import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:mediatr/mediatr.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:whph/core/application/features/settings/commands/save_setting_command.dart';
import 'package:whph/core/application/features/settings/queries/get_setting_query.dart';
import 'package:whph/core/domain/features/settings/setting.dart';
import 'package:whph/core/domain/shared/utils/logger.dart';
import 'package:whph/main.dart';
import 'package:whph/presentation/ui/shared/constants/app_theme.dart';
import 'package:whph/presentation/ui/shared/constants/setting_keys.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_translation_service.dart';
import 'package:whph/presentation/ui/shared/utils/app_locale_resolver.dart';

enum AmbientSoundType {
  off('off', Icons.volume_off_outlined),
  rain('rain', Icons.water_drop_outlined),
  fireplace('fireplace', Icons.local_fire_department_outlined),
  cafe('cafe', Icons.coffee_outlined),
  brownNoise('brown_noise', Icons.graphic_eq_rounded);

  final String storageKey;
  final IconData icon;
  const AmbientSoundType(this.storageKey, this.icon);

  String label(bool isZh) => switch (this) {
        AmbientSoundType.off => isZh ? '关闭' : 'Off',
        AmbientSoundType.rain => isZh ? '细雨声' : 'Rain',
        AmbientSoundType.fireplace => isZh ? '暖炉柴火' : 'Fireplace',
        AmbientSoundType.cafe => isZh ? '静谧咖啡馆' : 'Quiet Cafe',
        AmbientSoundType.brownNoise => isZh ? '深棕专注白噪' : 'Brown Noise',
      };

  static AmbientSoundType fromKey(String? key) {
    return AmbientSoundType.values.firstWhere(
      (e) => e.storageKey == key,
      orElse: () => AmbientSoundType.off,
    );
  }
}

/// Offline procedural ambient white-noise engine for Pomodoro / Marathon focus sessions.
/// Synthesizes seamless looping WAV clips off the UI thread via [Isolate.run] and caches them in temp dir.
class AmbientSoundService extends ChangeNotifier {
  final Mediator _mediator;
  final AudioPlayer _player = AudioPlayer();

  AmbientSoundType _selectedType = AmbientSoundType.off;
  double _volume = 0.45;
  bool _syncWithTimer = true;
  bool _isPlaying = false;
  bool _isLoading = false;
  bool _isDisposed = false;

  AmbientSoundService({Mediator? mediator}) : _mediator = mediator ?? container.resolve<Mediator>();

  AmbientSoundType get selectedType => _selectedType;
  double get volume => _volume;
  bool get syncWithTimer => _syncWithTimer;
  bool get isPlaying => _isPlaying;
  bool get isLoading => _isLoading;

  Future<void> initialize() async {
    try {
      await _player.setReleaseMode(ReleaseMode.loop);
      if (Platform.isAndroid) {
        try {
          await _player.setAudioContext(
            AudioContext(
              android: const AudioContextAndroid(
                audioFocus: AndroidAudioFocus.none,
              ),
            ),
          );
        } catch (_) {}
      }
      final typeSetting = await _mediator.send<GetSettingQuery, Setting?>(
        GetSettingQuery(key: SettingKeys.ambientSoundType),
      );
      final volumeSetting = await _mediator.send<GetSettingQuery, Setting?>(
        GetSettingQuery(key: SettingKeys.ambientSoundVolume),
      );
      final syncSetting = await _mediator.send<GetSettingQuery, Setting?>(
        GetSettingQuery(key: SettingKeys.ambientSoundSyncWithTimer),
      );

      if (_isDisposed) return;
      _selectedType = AmbientSoundType.fromKey(typeSetting?.value);
      final rawVol = volumeSetting?.getValue<int>() ?? 45;
      _volume = (rawVol.clamp(5, 100)) / 100.0;
      _syncWithTimer = syncSetting?.getValue<bool>() ?? true;
      await _player.setVolume(_volume);
      notifyListeners();
    } catch (e, st) {
      Logger.error('AmbientSoundService: Failed to initialize', error: e, stackTrace: st);
    }
  }

  Future<void> setType(AmbientSoundType type, {required bool autoPlayIfActive}) async {
    _selectedType = type;
    notifyListeners();
    unawaited(_saveSetting(SettingKeys.ambientSoundType, type.storageKey, SettingValueType.string));

    if (type == AmbientSoundType.off) {
      await stop();
    } else if (_isPlaying || autoPlayIfActive) {
      await start();
    }
  }

  Future<void> setVolume(double newVolume) async {
    _volume = newVolume.clamp(0.05, 1.0);
    notifyListeners();
    try {
      await _player.setVolume(_volume);
    } catch (_) {}
    unawaited(_saveSetting(SettingKeys.ambientSoundVolume, (_volume * 100).round().toString(), SettingValueType.int));
  }

  Future<void> setSyncWithTimer(bool sync) async {
    _syncWithTimer = sync;
    notifyListeners();
    unawaited(_saveSetting(SettingKeys.ambientSoundSyncWithTimer, sync.toString(), SettingValueType.bool));
  }

  Future<void> start() async {
    if (_isDisposed || _selectedType == AmbientSoundType.off) return;
    _isLoading = true;
    notifyListeners();
    try {
      final wavFile = await _ensureWavFile(_selectedType);
      if (_isDisposed) return;
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.setVolume(_volume);
      await _player.play(DeviceFileSource(wavFile.path));
      _isPlaying = true;
    } catch (e, st) {
      Logger.error('AmbientSoundService: Failed to start playback', error: e, stackTrace: st);
      _isPlaying = false;
    } finally {
      if (!_isDisposed) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> stop() async {
    if (_isDisposed) return;
    try {
      await _player.stop();
    } catch (_) {}
    if (_isPlaying && !_isDisposed) {
      _isPlaying = false;
      notifyListeners();
    }
  }

  Future<void> _saveSetting(String key, String value, SettingValueType type) async {
    try {
      await _mediator.send(SaveSettingCommand(key: key, value: value, valueType: type));
    } catch (e) {
      Logger.error('AmbientSoundService: Failed to save $key: $e');
    }
  }

  Future<File> _ensureWavFile(AmbientSoundType type) async {
    final tempDir = await getTemporaryDirectory();
    final file = File(p.join(tempDir.path, 'whph_ambient_${type.storageKey}_v1.wav'));
    if (await file.exists() && await file.length() > 44) {
      return file;
    }
    final key = type.storageKey;
    final wavBytes = await Isolate.run(() => _synthesizeLoopWavBytes(key));
    await file.writeAsBytes(wavBytes, flush: true);
    return file;
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_player.stop().whenComplete(_player.dispose));
    super.dispose();
  }

  static Future<void> showControlSheet({
    required BuildContext context,
    required AmbientSoundService service,
    required bool isTimerRunning,
  }) {
    final translationService = container.resolve<ITranslationService>();
    final isZh = AppLocaleResolver.isChineseLanguageCode(translationService.getCurrentLanguage(context));
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: service,
          builder: (ctx, _) {
            final theme = Theme.of(ctx);
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppTheme.sizeLarge, 0, AppTheme.sizeLarge, AppTheme.sizeLarge),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.headphones_outlined, color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isZh ? '专注环境白噪音（本地离线）' : 'Focus Ambient Sound (Offline)',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (service.selectedType != AmbientSoundType.off)
                          FilledButton.tonalIcon(
                            onPressed: service.isLoading
                                ? null
                                : () => service.isPlaying ? service.stop() : service.start(),
                            icon: service.isLoading
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : Icon(service.isPlaying ? Icons.pause : Icons.play_arrow, size: 18),
                            label: Text(
                              service.isPlaying
                                  ? (isZh ? '暂停试听' : 'Pause')
                                  : (isZh ? '试听' : 'Preview'),
                            ),
                            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.sizeMedium),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: AmbientSoundType.values.map((type) {
                        final selected = service.selectedType == type;
                        return ChoiceChip(
                          avatar: Icon(type.icon, size: 16),
                          label: Text(type.label(isZh)),
                          selected: selected,
                          onSelected: (_) => service.setType(type, autoPlayIfActive: isTimerRunning),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: AppTheme.sizeMedium),
                    Row(
                      children: [
                        Icon(Icons.volume_down, size: 18, color: theme.colorScheme.onSurfaceVariant),
                        Expanded(
                          child: Slider(
                            value: service.volume,
                            min: 0.05,
                            max: 1.0,
                            divisions: 19,
                            label: '${(service.volume * 100).round()}%',
                            onChanged: service.selectedType == AmbientSoundType.off ? null : service.setVolume,
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          child: Text(
                            '${(service.volume * 100).round()}%',
                            style: AppTheme.bodySmall,
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: service.syncWithTimer,
                      onChanged: service.setSyncWithTimer,
                      title: Text(
                        isZh ? '跟随专注计时器自动启停' : 'Auto start/stop with focus timer',
                        style: AppTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Pure deterministic offline DSP synthesis running inside an isolate.
/// Produces a click-free looping 6-second mono 16-bit PCM WAV file at 22,050 Hz.
Uint8List _synthesizeLoopWavBytes(String presetKey) {
  const int sampleRate = 22050;
  const int durationSeconds = 6;
  const int numSamples = sampleRate * durationSeconds;
  const int fadeSamples = sampleRate ~/ 2; // 0.5s equal-power crossfade overlap
  final int totalGen = numSamples + fadeSamples;

  final rng = Random(presetKey.hashCode ^ 0x5F3759DF);
  final raw = Float64List(totalGen);

  if (presetKey == 'rain') {
    // Voss-McCartney pink noise + soft raindrop impulses
    final b = Float64List(7);
    double dropEnv = 0.0;
    double lp = 0.0;
    for (int i = 0; i < totalGen; i++) {
      final white = rng.nextDouble() * 2.0 - 1.0;
      b[0] = 0.99886 * b[0] + white * 0.0555179;
      b[1] = 0.99332 * b[1] + white * 0.0750759;
      b[2] = 0.96900 * b[2] + white * 0.1538520;
      b[3] = 0.86650 * b[3] + white * 0.3104856;
      b[4] = 0.55000 * b[4] + white * 0.5329522;
      b[5] = -0.7616 * b[5] - white * 0.0168980;
      final pink = (b[0] + b[1] + b[2] + b[3] + b[4] + b[5] + b[6] + white * 0.5362) * 0.11;
      b[6] = white * 0.115926;

      if (rng.nextDouble() < 0.00055) {
        dropEnv = 0.35 + rng.nextDouble() * 0.45;
      }
      dropEnv *= 0.988;
      final sample = pink + dropEnv * white * 0.35;
      lp = lp * 0.45 + sample * 0.55;
      raw[i] = lp * 0.85;
    }
  } else if (presetKey == 'fireplace') {
    // Deep warm rumble + occasional cozy wood crackles
    double brown = 0.0;
    double crackleEnv = 0.0;
    for (int i = 0; i < totalGen; i++) {
      final white = rng.nextDouble() * 2.0 - 1.0;
      brown = (brown + 0.035 * white).clamp(-1.0, 1.0);
      brown *= 0.992;
      final slowMod = 0.78 + 0.22 * sin(2 * pi * i / (sampleRate * 1.5));
      if (rng.nextDouble() < 0.00028) {
        crackleEnv = 0.45 + rng.nextDouble() * 0.5;
      }
      crackleEnv *= 0.965;
      final crackle = crackleEnv * (rng.nextDouble() * 2.0 - 1.0) * 0.4;
      raw[i] = (brown * 2.2 * slowMod + crackle).clamp(-1.0, 1.0) * 0.7;
    }
  } else if (presetKey == 'cafe') {
    // Warm room ambience bed with gentle low-frequency murmur swells
    double lp1 = 0.0;
    double lp2 = 0.0;
    for (int i = 0; i < totalGen; i++) {
      final white = rng.nextDouble() * 2.0 - 1.0;
      lp1 = lp1 * 0.88 + white * 0.12;
      lp2 = lp2 * 0.96 + lp1 * 0.04;
      final t = i / sampleRate;
      final swell = 0.75 + 0.15 * sin(2 * pi * t / 3.0) + 0.10 * sin(2 * pi * t / 2.0 + 1.2);
      final band = (lp1 - lp2) * 1.6 + lp2 * 1.4;
      raw[i] = (band * swell).clamp(-1.0, 1.0) * 0.75;
    }
  } else {
    // Smooth brown noise for deep focus
    double brown = 0.0;
    for (int i = 0; i < totalGen; i++) {
      final white = rng.nextDouble() * 2.0 - 1.0;
      brown = (brown + 0.045 * white).clamp(-1.0, 1.0);
      brown *= 0.988;
      raw[i] = brown * 1.35;
    }
  }

  // Equal-power loop crossfade (blend tail [numSamples..totalGen) into head [0..fadeSamples))
  final looped = Float64List(numSamples);
  for (int i = 0; i < numSamples; i++) {
    if (i < fadeSamples) {
      final ratio = i / fadeSamples;
      final fadeIn = sin(ratio * pi * 0.5);
      final fadeOut = cos(ratio * pi * 0.5);
      looped[i] = raw[i] * fadeIn + raw[numSamples + i] * fadeOut;
    } else {
      looped[i] = raw[i];
    }
  }

  // Soft-normalize to comfortable peak ~0.55 so ambient bed stays gentle
  double peak = 0.001;
  for (int i = 0; i < numSamples; i++) {
    final a = looped[i].abs();
    if (a > peak) peak = a;
  }
  final gain = 0.55 / peak;

  // Build standard 44-byte RIFF/WAVE header + 16-bit PCM little-endian payload
  final int dataSize = numSamples * 2;
  final bytes = ByteData(44 + dataSize);

  void writeAscii(int offset, String s) {
    for (int i = 0; i < s.length; i++) {
      bytes.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  writeAscii(0, 'RIFF');
  bytes.setUint32(4, 36 + dataSize, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little); // PCM chunk size
  bytes.setUint16(20, 1, Endian.little); // AudioFormat = PCM
  bytes.setUint16(22, 1, Endian.little); // Mono
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * 2, Endian.little); // ByteRate
  bytes.setUint16(32, 2, Endian.little); // BlockAlign
  bytes.setUint16(34, 16, Endian.little); // BitsPerSample
  writeAscii(36, 'data');
  bytes.setUint32(40, dataSize, Endian.little);

  for (int i = 0; i < numSamples; i++) {
    final v = (looped[i] * gain * 32767.0).round().clamp(-32768, 32767);
    bytes.setInt16(44 + i * 2, v, Endian.little);
  }

  return bytes.buffer.asUint8List();
}
