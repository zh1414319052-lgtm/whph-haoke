import 'dart:io';
import 'dart:typed_data';

import 'package:mediatr/mediatr.dart';
import 'package:path/path.dart' as p;
import 'package:whph/core/application/features/settings/commands/export_data_command.dart';
import 'package:whph/core/application/features/settings/commands/import_data_command.dart';
import 'package:whph/core/application/features/settings/commands/save_setting_command.dart';
import 'package:whph/core/application/features/settings/queries/get_setting_query.dart';
import 'package:whph/core/application/shared/services/abstraction/i_application_directory_service.dart';
import 'package:whph/core/domain/features/settings/setting.dart';
import 'package:whph/core/domain/shared/utils/logger.dart';
import 'package:whph/main.dart';
import 'package:whph/presentation/ui/shared/constants/setting_keys.dart';

class AutoBackupConfig {
  final bool enabled;
  final int intervalDays;
  final int retentionCount;
  final DateTime? lastRunAt;

  const AutoBackupConfig({
    required this.enabled,
    required this.intervalDays,
    required this.retentionCount,
    this.lastRunAt,
  });
}

class LocalBackupEntry {
  final File file;
  final String fileName;
  final DateTime modifiedAt;
  final int sizeBytes;

  const LocalBackupEntry({
    required this.file,
    required this.fileName,
    required this.modifiedAt,
    required this.sizeBytes,
  });
}

/// Manages local scheduled `.whph` auto-backups with automatic retention pruning and one-tap restore.
class AutoBackupService {
  static const String _backupDirName = 'WHPH_AutoBackups';
  static const String _filePrefix = 'whph_autobackup_';
  static bool _isRunning = false;

  final Mediator _mediator;
  final IApplicationDirectoryService _appDirService;

  AutoBackupService({
    Mediator? mediator,
    IApplicationDirectoryService? appDirService,
  })  : _mediator = mediator ?? container.resolve<Mediator>(),
        _appDirService = appDirService ?? container.resolve<IApplicationDirectoryService>();

  Future<Directory> getBackupDirectory() async {
    final appDir = await _appDirService.getApplicationDirectory();
    final dir = Directory(p.join(appDir.path, _backupDirName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<AutoBackupConfig> loadConfig() async {
    try {
      final enabledSetting = await _mediator.send<GetSettingQuery, Setting?>(
        GetSettingQuery(key: SettingKeys.autoBackupEnabled),
      );
      final intervalSetting = await _mediator.send<GetSettingQuery, Setting?>(
        GetSettingQuery(key: SettingKeys.autoBackupIntervalDays),
      );
      final retentionSetting = await _mediator.send<GetSettingQuery, Setting?>(
        GetSettingQuery(key: SettingKeys.autoBackupRetentionCount),
      );
      final lastRunSetting = await _mediator.send<GetSettingQuery, Setting?>(
        GetSettingQuery(key: SettingKeys.autoBackupLastRunTimestamp),
      );

      final enabled = enabledSetting?.getValue<bool>() ?? false;
      final intervalDays = (intervalSetting?.getValue<int>() ?? 3).clamp(1, 30);
      final retentionCount = (retentionSetting?.getValue<int>() ?? 5).clamp(1, 30);
      DateTime? lastRun;
      if (lastRunSetting != null && lastRunSetting.value.trim().isNotEmpty) {
        lastRun = DateTime.tryParse(lastRunSetting.value.trim());
      }

      return AutoBackupConfig(
        enabled: enabled,
        intervalDays: intervalDays,
        retentionCount: retentionCount,
        lastRunAt: lastRun,
      );
    } catch (e, st) {
      Logger.error('AutoBackupService: Failed to load config', error: e, stackTrace: st);
      return const AutoBackupConfig(enabled: false, intervalDays: 3, retentionCount: 5);
    }
  }

  Future<void> saveConfig({
    required bool enabled,
    required int intervalDays,
    required int retentionCount,
  }) async {
    await _mediator.send(SaveSettingCommand(
      key: SettingKeys.autoBackupEnabled,
      value: enabled.toString(),
      valueType: SettingValueType.bool,
    ));
    await _mediator.send(SaveSettingCommand(
      key: SettingKeys.autoBackupIntervalDays,
      value: intervalDays.clamp(1, 30).toString(),
      valueType: SettingValueType.int,
    ));
    await _mediator.send(SaveSettingCommand(
      key: SettingKeys.autoBackupRetentionCount,
      value: retentionCount.clamp(1, 30).toString(),
      valueType: SettingValueType.int,
    ));
  }

  /// Runs a background auto-backup if enabled and due. Safe to call unawaited after app startup.
  Future<bool> runIfDue() async {
    if (_isRunning) return false;
    try {
      final config = await loadConfig();
      if (!config.enabled) return false;

      final now = DateTime.now();
      if (config.lastRunAt != null) {
        final elapsed = now.difference(config.lastRunAt!);
        if (elapsed < Duration(days: config.intervalDays)) {
          return false;
        }
      }

      await createBackupNow(retentionCount: config.retentionCount);
      return true;
    } catch (e, st) {
      Logger.error('AutoBackupService: Scheduled backup failed', error: e, stackTrace: st);
      return false;
    }
  }

  /// Creates an immediate `.whph` local auto-backup and prunes excess old copies.
  Future<LocalBackupEntry> createBackupNow({int? retentionCount}) async {
    if (_isRunning) {
      throw StateError('Backup is already running');
    }
    _isRunning = true;
    try {
      final effectiveRetention = retentionCount ?? (await loadConfig()).retentionCount;
      final response = await _mediator.send<ExportDataCommand, ExportDataCommandResponse>(
        ExportDataCommand(ExportDataFileOptions.backup),
      );
      if (response.fileContent is! Uint8List) {
        throw StateError('Expected Uint8List from ExportDataCommand(backup)');
      }
      final bytes = response.fileContent as Uint8List;
      final dir = await getBackupDirectory();
      final now = DateTime.now();
      final ts = '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final fileName = '$_filePrefix$ts.whph';
      final outFile = File(p.join(dir.path, fileName));
      await outFile.writeAsBytes(bytes, flush: true);

      await _mediator.send(SaveSettingCommand(
        key: SettingKeys.autoBackupLastRunTimestamp,
        value: now.toIso8601String(),
        valueType: SettingValueType.string,
      ));

      await _pruneOldBackups(dir, effectiveRetention);
      final stat = await outFile.stat();
      Logger.info('AutoBackupService: Created backup ${outFile.path} (${stat.size} bytes)');

      return LocalBackupEntry(
        file: outFile,
        fileName: fileName,
        modifiedAt: stat.modified,
        sizeBytes: stat.size,
      );
    } finally {
      _isRunning = false;
    }
  }

  Future<void> _pruneOldBackups(Directory dir, int retentionCount) async {
    try {
      final entries = await listBackups();
      if (entries.length <= retentionCount) return;
      for (final old in entries.skip(retentionCount)) {
        try {
          if (await old.file.exists()) {
            await old.file.delete();
            Logger.info('AutoBackupService: Pruned old backup ${old.fileName}');
          }
        } catch (e) {
          Logger.warning('AutoBackupService: Failed to delete old backup ${old.fileName}: $e');
        }
      }
    } catch (e) {
      Logger.warning('AutoBackupService: Failed to prune old backups: $e');
    }
  }

  Future<List<LocalBackupEntry>> listBackups() async {
    try {
      final dir = await getBackupDirectory();
      if (!await dir.exists()) return [];
      final entries = <LocalBackupEntry>[];
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.whph')) {
          final stat = await entity.stat();
          entries.add(LocalBackupEntry(
            file: entity,
            fileName: p.basename(entity.path),
            modifiedAt: stat.modified,
            sizeBytes: stat.size,
          ));
        }
      }
      entries.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
      return entries;
    } catch (e, st) {
      Logger.error('AutoBackupService: Failed to list backups', error: e, stackTrace: st);
      return [];
    }
  }

  Future<void> restoreBackup(File backupFile, ImportStrategy strategy) async {
    final bytes = await backupFile.readAsBytes();
    await _mediator.send<ImportDataCommand, ImportDataCommandResponse>(
      ImportDataCommand(bytes, strategy),
    );
  }

  Future<void> deleteBackup(File backupFile) async {
    if (await backupFile.exists()) {
      await backupFile.delete();
    }
  }
}
