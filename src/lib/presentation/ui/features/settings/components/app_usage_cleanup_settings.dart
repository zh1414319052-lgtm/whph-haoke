import 'dart:io';

import 'package:acore/acore.dart' hide Container;
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:whph/core/application/shared/services/abstraction/i_application_directory_service.dart';
import 'package:whph/core/domain/shared/utils/logger.dart';
import 'package:whph/infrastructure/persistence/shared/contexts/drift/drift_app_context.dart';
import 'package:whph/main.dart';
import 'package:whph/presentation/ui/features/settings/components/settings_menu_tile.dart';
import 'package:whph/presentation/ui/shared/constants/app_theme.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_theme_service.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_translation_service.dart';
import 'package:whph/presentation/ui/shared/utils/app_locale_resolver.dart';

/// Advanced settings entry for inspecting SQLite size and compacting/cleaning old App Usage history.
class AppUsageCleanupSettings extends StatelessWidget {
  const AppUsageCleanupSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final translationService = container.resolve<ITranslationService>();
    final themeService = container.resolve<IThemeService>();

    return StreamBuilder<void>(
      stream: themeService.themeChanges,
      builder: (context, _) {
        final isZh = AppLocaleResolver.isChineseLanguageCode(translationService.getCurrentLanguage(context));
        return SettingsMenuTile(
          icon: Icons.cleaning_services_outlined,
          title: isZh ? '应用使用历史瘦身与数据库整理' : 'Usage History Compaction & DB Cleanup',
          subtitle: isZh
              ? '按日归档压缩或清理久远应用使用明细，并执行 VACUUM 回收存储空间'
              : 'Roll up or prune old app usage rows and VACUUM the local SQLite database',
          onTap: () => ResponsiveDialogHelper.showResponsiveDialog(
            context: context,
            child: const _AppUsageCleanupDialog(),
            size: DialogSize.large,
          ),
          isActive: true,
        );
      },
    );
  }
}

class _AppUsageCleanupDialog extends StatefulWidget {
  const _AppUsageCleanupDialog();

  @override
  State<_AppUsageCleanupDialog> createState() => _AppUsageCleanupDialogState();
}

class _AppUsageCleanupDialogState extends State<_AppUsageCleanupDialog> {
  final _translationService = container.resolve<ITranslationService>();

  bool _loading = true;
  bool _processing = false;
  int _selectedDays = 90;

  int _dbSizeBytes = 0;
  int _totalUsageRows = 0;
  int _oldUsageRows = 0;
  DateTime? _oldestUsageDate;
  String? _lastResultBanner;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<File> _resolveDbFile() async {
    final appDir = await container.resolve<IApplicationDirectoryService>().getApplicationDirectory();
    final fileName = kDebugMode ? 'debug_$databaseName' : databaseName;
    return File(p.join(appDir.path, fileName));
  }

  Future<void> _loadStats() async {
    try {
      final db = AppDatabase.instance();
      final dbFile = await _resolveDbFile();
      final dbSize = await dbFile.exists() ? await dbFile.length() : 0;

      final totalRow = await db.customSelect(
        'SELECT COUNT(*) AS cnt FROM app_usage_time_record_table WHERE deleted_date IS NULL',
        readsFrom: {db.appUsageTimeRecordTable},
      ).getSingle();
      final totalCount = totalRow.read<int>('cnt');

      final cutoffUtc = DateTime.now().subtract(Duration(days: _selectedDays)).toUtc();
      final oldRow = await db.customSelect(
        'SELECT COUNT(*) AS cnt FROM app_usage_time_record_table WHERE deleted_date IS NULL AND usage_date < ?',
        variables: [Variable<DateTime>(cutoffUtc)],
        readsFrom: {db.appUsageTimeRecordTable},
      ).getSingle();
      final oldCount = oldRow.read<int>('cnt');

      final oldestRow = await db.customSelect(
        'SELECT usage_date FROM app_usage_time_record_table WHERE deleted_date IS NULL ORDER BY usage_date ASC LIMIT 1',
        readsFrom: {db.appUsageTimeRecordTable},
      ).getSingleOrNull();
      final oldestDate = oldestRow?.read<DateTime?>('usage_date');

      if (mounted) {
        setState(() {
          _dbSizeBytes = dbSize;
          _totalUsageRows = totalCount;
          _oldUsageRows = oldCount;
          _oldestUsageDate = oldestDate != null ? DateTimeHelper.toLocalDateTime(oldestDate) : null;
          _loading = false;
        });
      }
    } catch (e, st) {
      Logger.error('AppUsageCleanupDialog: Failed to load stats', error: e, stackTrace: st);
      if (mounted) setState(() => _loading = false);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Future<bool> _confirmAction({required String title, required String message, required bool isZh}) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isZh ? '取消' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isZh ? '确认执行' : 'Confirm'),
          ),
        ],
      ),
    );
    return result == true;
  }

  /// Compacts records older than [_selectedDays] into 1 daily summary row per (app_usage_id, local day),
  /// then runs VACUUM to reclaim SQLite file space.
  Future<void> _compactOldRecords(bool isZh) async {
    if (_processing) return;
    final ok = await _confirmAction(
      title: isZh ? '按日汇总压缩旧记录' : 'Compact Old Records by Day',
      message: isZh
          ? '将 $_selectedDays 天前的 $_oldUsageRows 条应用使用明细按“应用 + 日期”合并为每日 1 条汇总记录（总时长完全保留），并压缩数据库体积。是否继续？'
          : 'Merge $_oldUsageRows app usage records older than $_selectedDays days into one daily total row per app (preserving total durations), then run VACUUM. Continue?',
      isZh: isZh,
    );
    if (!ok || !mounted) return;

    setState(() => _processing = true);
    try {
      final db = AppDatabase.instance();
      final beforeSize = _dbSizeBytes;
      final cutoffUtc = DateTime.now().subtract(Duration(days: _selectedDays)).toUtc();

      final rows = await db.customSelect(
        '''
        SELECT id, app_usage_id, duration, usage_date
        FROM app_usage_time_record_table
        WHERE deleted_date IS NULL AND usage_date < ?
        ORDER BY usage_date ASC
        ''',
        variables: [Variable<DateTime>(cutoffUtc)],
        readsFrom: {db.appUsageTimeRecordTable},
      ).get();

      final grouped = <String, List<({String id, int duration})>>{};
      for (final r in rows) {
        final appUsageId = r.read<String>('app_usage_id');
        final dtLocal = DateTimeHelper.toLocalDateTime(r.read<DateTime>('usage_date'));
        final dayKey = '$appUsageId|${dtLocal.year}-${dtLocal.month}-${dtLocal.day}';
        grouped.putIfAbsent(dayKey, () => []).add((
          id: r.read<String>('id'),
          duration: r.read<int>('duration'),
        ));
      }

      int mergedDeleted = 0;
      final nowUtc = DateTime.now().toUtc();
      await db.transaction(() async {
        for (final group in grouped.values) {
          if (group.length <= 1) continue;
          final keeper = group.first;
          final totalDuration = group.fold<int>(0, (acc, e) => acc + e.duration);
          await db.customUpdate(
            'UPDATE app_usage_time_record_table SET duration = ?, modified_date = ? WHERE id = ?',
            variables: [Variable<int>(totalDuration), Variable<DateTime>(nowUtc), Variable<String>(keeper.id)],
            updates: {db.appUsageTimeRecordTable},
          );
          final toDeleteIds = group.skip(1).map((e) => e.id).toList();
          // Delete in chunks of 400 to stay well below SQLite variable limit
          for (int i = 0; i < toDeleteIds.length; i += 400) {
            final chunk = toDeleteIds.skip(i).take(400).toList();
            final placeholders = List.filled(chunk.length, '?').join(',');
            await db.customUpdate(
              'DELETE FROM app_usage_time_record_table WHERE id IN ($placeholders)',
              variables: chunk.map((id) => Variable<String>(id)).toList(),
              updates: {db.appUsageTimeRecordTable},
            );
            mergedDeleted += chunk.length;
          }
        }
      });

      await db.customStatement('VACUUM');
      await _loadStats();
      final savedBytes = (beforeSize - _dbSizeBytes).clamp(0, beforeSize);
      if (mounted) {
        setState(() {
          _lastResultBanner = isZh
              ? '按日汇总压缩完成：合并移除 $mergedDeleted 条冗余明细，回收 ${_formatBytes(savedBytes)} 空间。'
              : 'Compaction complete: removed $mergedDeleted redundant rows, reclaimed ${_formatBytes(savedBytes)}.';
          _processing = false;
        });
      }
    } catch (e, st) {
      Logger.error('AppUsageCleanupDialog: Compaction failed', error: e, stackTrace: st);
      if (mounted) {
        setState(() {
          _lastResultBanner = isZh ? '压缩失败：$e' : 'Compaction failed: $e';
          _processing = false;
        });
      }
    }
  }

  /// Permanently purges app usage records older than [_selectedDays] and runs VACUUM.
  Future<void> _purgeOldRecords(bool isZh) async {
    if (_processing) return;
    final ok = await _confirmAction(
      title: isZh ? '清理久远应用使用明细' : 'Delete Old Usage Records',
      message: isZh
          ? '将永久删除 $_selectedDays 天前的 $_oldUsageRows 条应用使用记录（不可撤销，建议先自动备份），并执行 VACUUM 整理数据库。是否继续？'
          : 'Permanently delete $_oldUsageRows app usage records older than $_selectedDays days (cannot be undone) and VACUUM the database. Continue?',
      isZh: isZh,
    );
    if (!ok || !mounted) return;

    setState(() => _processing = true);
    try {
      final db = AppDatabase.instance();
      final beforeSize = _dbSizeBytes;
      final cutoffUtc = DateTime.now().subtract(Duration(days: _selectedDays)).toUtc();
      final deleted = await db.customUpdate(
        'DELETE FROM app_usage_time_record_table WHERE usage_date < ?',
        variables: [Variable<DateTime>(cutoffUtc)],
        updates: {db.appUsageTimeRecordTable},
      );
      await db.customStatement('VACUUM');
      await _loadStats();
      final savedBytes = (beforeSize - _dbSizeBytes).clamp(0, beforeSize);
      if (mounted) {
        setState(() {
          _lastResultBanner = isZh
              ? '清理完成：删除 $deleted 条旧记录，回收 ${_formatBytes(savedBytes)} 空间。'
              : 'Cleanup complete: deleted $deleted old rows, reclaimed ${_formatBytes(savedBytes)}.';
          _processing = false;
        });
      }
    } catch (e, st) {
      Logger.error('AppUsageCleanupDialog: Purge failed', error: e, stackTrace: st);
      if (mounted) {
        setState(() {
          _lastResultBanner = isZh ? '清理失败：$e' : 'Cleanup failed: $e';
          _processing = false;
        });
      }
    }
  }

  Future<void> _vacuumOnly(bool isZh) async {
    if (_processing) return;
    setState(() => _processing = true);
    try {
      final beforeSize = _dbSizeBytes;
      await AppDatabase.instance().customStatement('VACUUM');
      await _loadStats();
      final savedBytes = (beforeSize - _dbSizeBytes).clamp(0, beforeSize);
      if (mounted) {
        setState(() {
          _lastResultBanner = isZh
              ? '数据库 VACUUM 整理完成，回收 ${_formatBytes(savedBytes)}。'
              : 'Database VACUUM finished, reclaimed ${_formatBytes(savedBytes)}.';
          _processing = false;
        });
      }
    } catch (e, st) {
      Logger.error('AppUsageCleanupDialog: VACUUM failed', error: e, stackTrace: st);
      if (mounted) {
        setState(() {
          _lastResultBanner = isZh ? 'VACUUM 失败：$e' : 'VACUUM failed: $e';
          _processing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isZh = AppLocaleResolver.isChineseLanguageCode(_translationService.getCurrentLanguage(context));
    final theme = Theme.of(context);
    final oldestStr = _oldestUsageDate == null
        ? (isZh ? '无记录' : 'None')
        : '${_oldestUsageDate!.year}-${_oldestUsageDate!.month.toString().padLeft(2, '0')}-${_oldestUsageDate!.day.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isZh ? '应用使用历史瘦身与数据库整理' : 'Usage History & DB Compaction',
          style: AppTheme.headlineSmall,
        ),
        elevation: 0,
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(AppTheme.sizeLarge),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Card(
                      elevation: 0,
                      color: AppTheme.surface1,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.containerBorderRadius),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppTheme.sizeMedium),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isZh ? '当前数据库状态' : 'Current Database Stats',
                              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: AppTheme.sizeSmall),
                            _StatRow(
                              label: isZh ? 'SQLite 数据库体积' : 'SQLite File Size',
                              value: _formatBytes(_dbSizeBytes),
                            ),
                            _StatRow(
                              label: isZh ? '应用使用记录总条数' : 'Total App Usage Rows',
                              value: '$_totalUsageRows',
                            ),
                            _StatRow(
                              label: isZh ? '最早记录日期' : 'Oldest Record Date',
                              value: oldestStr,
                            ),
                            _StatRow(
                              label: isZh ? '超过 $_selectedDays 天的记录数' : 'Rows Older Than $_selectedDays Days',
                              value: '$_oldUsageRows',
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTheme.sizeLarge),
                    Text(
                      isZh ? '选择时间范围（处理早于以下天数的历史记录）' : 'Target Age Cutoff',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: AppTheme.sizeSmall),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [30, 90, 180, 365].map((days) {
                        return ChoiceChip(
                          label: Text(isZh ? '$days 天前' : '${days}d+ old'),
                          selected: _selectedDays == days,
                          onSelected: _processing
                              ? null
                              : (_) {
                                  setState(() => _selectedDays = days);
                                  _loadStats();
                                },
                        );
                      }).toList(),
                    ),
                    if (_lastResultBanner != null) ...[
                      const SizedBox(height: AppTheme.sizeLarge),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppTheme.sizeMedium),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(AppTheme.containerBorderRadius),
                        ),
                        child: Text(_lastResultBanner!, style: AppTheme.bodySmall),
                      ),
                    ],
                    const SizedBox(height: AppTheme.sizeLarge),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _processing || _oldUsageRows == 0 ? null : () => _compactOldRecords(isZh),
                        icon: _processing
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.compress),
                        label: Text(
                          isZh ? '按日汇总归档压缩（推荐 · 保留总时长）' : 'Compact by Day (Recommended · Keeps Totals)',
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTheme.sizeSmall),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _processing ? null : () => _vacuumOnly(isZh),
                        icon: const Icon(Icons.storage_outlined),
                        label: Text(isZh ? '仅整理数据库碎片 (VACUUM)' : 'Run VACUUM Only'),
                      ),
                    ),
                    const SizedBox(height: AppTheme.sizeSmall),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
                        onPressed: _processing || _oldUsageRows == 0 ? null : () => _purgeOldRecords(isZh),
                        icon: const Icon(Icons.delete_sweep_outlined),
                        label: Text(isZh ? '永久删除 $_selectedDays 天前使用明细' : 'Delete Records Older Than $_selectedDays Days'),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  final String label;
  final String value;

  const _StatRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppTheme.bodySmall)),
          Text(value, style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
