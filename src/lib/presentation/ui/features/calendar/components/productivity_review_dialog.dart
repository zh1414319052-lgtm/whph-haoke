import 'package:acore/acore.dart' hide Container;
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:whph/core/domain/features/habits/habit_record_status.dart';
import 'package:whph/core/domain/features/habits/habit_type.dart';
import 'package:whph/core/domain/shared/utils/logger.dart';
import 'package:whph/infrastructure/persistence/shared/contexts/drift/drift_app_context.dart';
import 'package:whph/main.dart';
import 'package:whph/presentation/ui/shared/constants/app_theme.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_translation_service.dart';
import 'package:whph/presentation/ui/shared/utils/app_locale_resolver.dart';

enum _ReviewRange { today, week }

class _RankedDurationItem {
  final String name;
  final int seconds;

  const _RankedDurationItem({required this.name, required this.seconds});
}

class _ReviewSnapshot {
  final int tasksCompleted;
  final int tasksRemainingDue;
  final int tasksOverdue;
  final int activeGoodHabits;
  final int habitCheckIns;
  final double habitCompletionRate;
  final int taskFocusSeconds;
  final int habitFocusSeconds;
  final int appUsageTotalSeconds;
  final List<_RankedDurationItem> topApps;
  final List<_RankedDurationItem> topTags;

  const _ReviewSnapshot({
    required this.tasksCompleted,
    required this.tasksRemainingDue,
    required this.tasksOverdue,
    required this.activeGoodHabits,
    required this.habitCheckIns,
    required this.habitCompletionRate,
    required this.taskFocusSeconds,
    required this.habitFocusSeconds,
    required this.appUsageTotalSeconds,
    required this.topApps,
    required this.topTags,
  });

  int get totalFocusSeconds => taskFocusSeconds + habitFocusSeconds;
}

/// Offline daily and weekly productivity review dialog ("Work Hard, Play Hard" balance).
class ProductivityReviewDialog extends StatefulWidget {
  const ProductivityReviewDialog({super.key});

  static Future<void> show(BuildContext context) {
    return ResponsiveDialogHelper.showResponsiveDialog(
      context: context,
      child: const ProductivityReviewDialog(),
      size: DialogSize.max,
    );
  }

  @override
  State<ProductivityReviewDialog> createState() => _ProductivityReviewDialogState();
}

class _ProductivityReviewDialogState extends State<ProductivityReviewDialog> {
  final _translationService = container.resolve<ITranslationService>();
  _ReviewRange _range = _ReviewRange.today;
  bool _loading = true;
  String? _error;
  _ReviewSnapshot? _snapshot;

  @override
  void initState() {
    super.initState();
    _loadReview();
  }

  Future<void> _loadReview() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final db = AppDatabase.instance();
      final now = DateTime.now();
      final todayStartLocal = DateTime(now.year, now.month, now.day);
      final daysCount = _range == _ReviewRange.today ? 1 : 7;
      final rangeStartLocal = todayStartLocal.subtract(Duration(days: daysCount - 1));
      final rangeEndLocal = todayStartLocal.add(const Duration(days: 1));

      final rangeStartUtc = rangeStartLocal.toUtc();
      final rangeEndUtc = rangeEndLocal.toUtc();
      final todayStartUtc = todayStartLocal.toUtc();

      // 1. Tasks stats
      final completedTasksRow = await db.customSelect(
        '''
        SELECT COUNT(*) AS cnt
        FROM task_table
        WHERE deleted_date IS NULL
          AND completed_at IS NOT NULL
          AND completed_at >= ?
          AND completed_at < ?
        ''',
        variables: [Variable<DateTime>(rangeStartUtc), Variable<DateTime>(rangeEndUtc)],
        readsFrom: {db.taskTable},
      ).getSingle();
      final tasksCompleted = completedTasksRow.read<int>('cnt');

      final remainingDueRow = await db.customSelect(
        '''
        SELECT COUNT(*) AS cnt
        FROM task_table
        WHERE deleted_date IS NULL
          AND completed_at IS NULL
          AND (
            (planned_date IS NOT NULL AND planned_date >= ? AND planned_date < ?)
            OR (deadline_date IS NOT NULL AND deadline_date >= ? AND deadline_date < ?)
          )
        ''',
        variables: [
          Variable<DateTime>(rangeStartUtc),
          Variable<DateTime>(rangeEndUtc),
          Variable<DateTime>(rangeStartUtc),
          Variable<DateTime>(rangeEndUtc),
        ],
        readsFrom: {db.taskTable},
      ).getSingle();
      final tasksRemainingDue = remainingDueRow.read<int>('cnt');

      final overdueRow = await db.customSelect(
        '''
        SELECT COUNT(*) AS cnt
        FROM task_table
        WHERE deleted_date IS NULL
          AND completed_at IS NULL
          AND (
            (planned_date IS NOT NULL AND planned_date < ?)
            OR (deadline_date IS NOT NULL AND deadline_date < ?)
          )
        ''',
        variables: [Variable<DateTime>(todayStartUtc), Variable<DateTime>(todayStartUtc)],
        readsFrom: {db.taskTable},
      ).getSingle();
      final tasksOverdue = overdueRow.read<int>('cnt');

      // 2. Habits stats
      final activeHabitsRow = await db.customSelect(
        '''
        SELECT COUNT(*) AS cnt
        FROM habit_table
        WHERE deleted_date IS NULL AND archived_date IS NULL AND type = ?
        ''',
        variables: [Variable<int>(HabitType.good.id)],
        readsFrom: {db.habitTable},
      ).getSingle();
      final activeGoodHabits = activeHabitsRow.read<int>('cnt');

      final habitRecordsRow = await db.customSelect(
        '''
        SELECT COUNT(*) AS cnt
        FROM habit_record_table hr
        INNER JOIN habit_table h ON h.id = hr.habit_id
        WHERE hr.deleted_date IS NULL
          AND h.deleted_date IS NULL
          AND h.archived_date IS NULL
          AND h.type = ?
          AND hr.status = ?
          AND hr.occurred_at >= ?
          AND hr.occurred_at < ?
        ''',
        variables: [
          Variable<int>(HabitType.good.id),
          Variable<int>(HabitRecordStatus.complete.index),
          Variable<DateTime>(rangeStartUtc),
          Variable<DateTime>(rangeEndUtc),
        ],
        readsFrom: {db.habitRecordTable, db.habitTable},
      ).getSingle();
      final habitCheckIns = habitRecordsRow.read<int>('cnt');
      final expectedCheckIns = activeGoodHabits * daysCount;
      final habitCompletionRate = expectedCheckIns > 0 ? (habitCheckIns / expectedCheckIns).clamp(0.0, 1.0) : 0.0;

      // 3. Focus time (Task + Habit time records)
      final taskTimeRow = await db.customSelect(
        '''
        SELECT COALESCE(SUM(duration), 0) AS total
        FROM task_time_record_table
        WHERE deleted_date IS NULL
          AND created_date >= ?
          AND created_date < ?
        ''',
        variables: [Variable<DateTime>(rangeStartUtc), Variable<DateTime>(rangeEndUtc)],
        readsFrom: {db.taskTimeRecordTable},
      ).getSingle();
      final taskFocusSeconds = (taskTimeRow.data['total'] as num?)?.round() ?? 0;

      final habitTimeRow = await db.customSelect(
        '''
        SELECT COALESCE(SUM(duration), 0) AS total
        FROM habit_time_record_table
        WHERE deleted_date IS NULL
          AND COALESCE(occurred_at, created_date) >= ?
          AND COALESCE(occurred_at, created_date) < ?
        ''',
        variables: [Variable<DateTime>(rangeStartUtc), Variable<DateTime>(rangeEndUtc)],
        readsFrom: {db.habitTimeRecordTable},
      ).getSingle();
      final habitFocusSeconds = (habitTimeRow.data['total'] as num?)?.round() ?? 0;

      // 4. App Usage total & top 5 apps
      final appUsageTotalRow = await db.customSelect(
        '''
        SELECT COALESCE(SUM(duration), 0) AS total
        FROM app_usage_time_record_table
        WHERE deleted_date IS NULL
          AND usage_date >= ?
          AND usage_date < ?
        ''',
        variables: [Variable<DateTime>(rangeStartUtc), Variable<DateTime>(rangeEndUtc)],
        readsFrom: {db.appUsageTimeRecordTable},
      ).getSingle();
      final appUsageTotalSeconds = (appUsageTotalRow.data['total'] as num?)?.round() ?? 0;

      final topAppRows = await db.customSelect(
        '''
        SELECT COALESCE(NULLIF(TRIM(au.display_name), ''), au.name) AS app_name,
               COALESCE(SUM(autr.duration), 0) AS total_sec
        FROM app_usage_time_record_table autr
        INNER JOIN app_usage_table au ON au.id = autr.app_usage_id
        WHERE autr.deleted_date IS NULL
          AND au.deleted_date IS NULL
          AND autr.usage_date >= ?
          AND autr.usage_date < ?
        GROUP BY au.id, app_name
        HAVING total_sec > 0
        ORDER BY total_sec DESC
        LIMIT 5
        ''',
        variables: [Variable<DateTime>(rangeStartUtc), Variable<DateTime>(rangeEndUtc)],
        readsFrom: {db.appUsageTimeRecordTable, db.appUsageTable},
      ).get();

      final topApps = topAppRows
          .map((r) => _RankedDurationItem(
                name: r.read<String>('app_name'),
                seconds: (r.data['total_sec'] as num?)?.round() ?? 0,
              ))
          .toList();

      // 5. Top 5 tags combining task time + app usage time
      final topTagRows = await db.customSelect(
        '''
        SELECT tag_name, SUM(sec) AS total_sec
        FROM (
          SELECT t.name AS tag_name, COALESCE(SUM(ttr.duration), 0) AS sec
          FROM task_time_record_table ttr
          INNER JOIN task_tag_table tt ON tt.task_id = ttr.task_id AND tt.deleted_date IS NULL
          INNER JOIN tag_table t ON t.id = tt.tag_id AND t.deleted_date IS NULL
          WHERE ttr.deleted_date IS NULL AND ttr.created_date >= ? AND ttr.created_date < ?
          GROUP BY t.id, t.name
          UNION ALL
          SELECT t.name AS tag_name, COALESCE(SUM(autr.duration), 0) AS sec
          FROM app_usage_time_record_table autr
          INNER JOIN app_usage_tag_table aut ON aut.app_usage_id = autr.app_usage_id AND aut.deleted_date IS NULL
          INNER JOIN tag_table t ON t.id = aut.tag_id AND t.deleted_date IS NULL
          WHERE autr.deleted_date IS NULL AND autr.usage_date >= ? AND autr.usage_date < ?
          GROUP BY t.id, t.name
        )
        GROUP BY tag_name
        HAVING total_sec > 0
        ORDER BY total_sec DESC
        LIMIT 5
        ''',
        variables: [
          Variable<DateTime>(rangeStartUtc),
          Variable<DateTime>(rangeEndUtc),
          Variable<DateTime>(rangeStartUtc),
          Variable<DateTime>(rangeEndUtc),
        ],
        readsFrom: {
          db.taskTimeRecordTable,
          db.taskTagTable,
          db.appUsageTimeRecordTable,
          db.appUsageTagTable,
          db.tagTable,
        },
      ).get();

      final topTags = topTagRows
          .map((r) => _RankedDurationItem(
                name: r.read<String>('tag_name'),
                seconds: (r.data['total_sec'] as num?)?.round() ?? 0,
              ))
          .toList();

      if (mounted) {
        setState(() {
          _snapshot = _ReviewSnapshot(
            tasksCompleted: tasksCompleted,
            tasksRemainingDue: tasksRemainingDue,
            tasksOverdue: tasksOverdue,
            activeGoodHabits: activeGoodHabits,
            habitCheckIns: habitCheckIns,
            habitCompletionRate: habitCompletionRate,
            taskFocusSeconds: taskFocusSeconds,
            habitFocusSeconds: habitFocusSeconds,
            appUsageTotalSeconds: appUsageTotalSeconds,
            topApps: topApps,
            topTags: topTags,
          );
          _loading = false;
        });
      }
    } catch (e, st) {
      Logger.error('ProductivityReviewDialog: failed to load review', error: e, stackTrace: st);
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  String _formatDuration(int totalSeconds, bool isZh) {
    if (totalSeconds <= 0) return isZh ? '0 分钟' : '0m';
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    if (hours > 0 && minutes > 0) {
      return isZh ? '$hours小时$minutes分' : '${hours}h ${minutes}m';
    }
    if (hours > 0) {
      return isZh ? '$hours小时' : '${hours}h';
    }
    if (minutes > 0) {
      return isZh ? '$minutes分钟' : '${minutes}m';
    }
    return isZh ? '<1分钟' : '<1m';
  }

  @override
  Widget build(BuildContext context) {
    final isZh = AppLocaleResolver.isChineseLanguageCode(_translationService.getCurrentLanguage(context));
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isZh ? '效率复盘（努力工作 · 尽情玩）' : 'Productivity Review',
          style: AppTheme.headlineSmall,
        ),
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTheme.sizeLarge, AppTheme.sizeSmall, AppTheme.sizeLarge, 0),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<_ReviewRange>(
                  segments: [
                    ButtonSegment(
                      value: _ReviewRange.today,
                      icon: const Icon(Icons.today, size: 18),
                      label: Text(isZh ? '今日复盘' : 'Today'),
                    ),
                    ButtonSegment(
                      value: _ReviewRange.week,
                      icon: const Icon(Icons.date_range, size: 18),
                      label: Text(isZh ? '近 7 天周报' : 'Last 7 Days'),
                    ),
                  ],
                  selected: {_range},
                  onSelectionChanged: (sel) {
                    if (sel.isNotEmpty && sel.first != _range) {
                      setState(() => _range = sel.first);
                      _loadReview();
                    }
                  },
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!))
                      : _buildBody(context, theme, isZh, _snapshot!),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ThemeData theme, bool isZh, _ReviewSnapshot snap) {
    final totalTaskScope = snap.tasksCompleted + snap.tasksRemainingDue;
    final taskRatio = totalTaskScope > 0 ? snap.tasksCompleted / totalTaskScope : (snap.tasksCompleted > 0 ? 1.0 : 0.0);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.sizeLarge),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top 4 KPI summary cards
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 600 ? 4 : 2;
              final w = (constraints.maxWidth - AppTheme.sizeSmall * (cols - 1)) / cols;
              final cards = [
                (
                  icon: Icons.task_alt,
                  title: isZh ? '已完成任务' : 'Tasks Done',
                  value: '${snap.tasksCompleted}',
                  sub: isZh ? '待办 ${snap.tasksRemainingDue} · 逾期 ${snap.tasksOverdue}' : 'Due ${snap.tasksRemainingDue} · Overdue ${snap.tasksOverdue}',
                ),
                (
                  icon: Icons.repeat_rounded,
                  title: isZh ? '习惯打卡' : 'Habit Check-ins',
                  value: '${snap.habitCheckIns}',
                  sub: isZh
                      ? '完成率 ${(snap.habitCompletionRate * 100).round()}%'
                      : 'Rate ${(snap.habitCompletionRate * 100).round()}%',
                ),
                (
                  icon: Icons.timer_outlined,
                  title: isZh ? '专注投入' : 'Focus Logged',
                  value: _formatDuration(snap.totalFocusSeconds, isZh),
                  sub: isZh
                      ? '任务 ${_formatDuration(snap.taskFocusSeconds, true)} / 习惯 ${_formatDuration(snap.habitFocusSeconds, true)}'
                      : 'Task ${_formatDuration(snap.taskFocusSeconds, false)} / Habit ${_formatDuration(snap.habitFocusSeconds, false)}',
                ),
                (
                  icon: Icons.phone_android,
                  title: isZh ? '应用使用时长' : 'Screen Usage',
                  value: _formatDuration(snap.appUsageTotalSeconds, isZh),
                  sub: isZh ? '统计周期屏幕记录' : 'Tracked app duration',
                ),
              ];
              return Wrap(
                spacing: AppTheme.sizeSmall,
                runSpacing: AppTheme.sizeSmall,
                children: cards.map((c) {
                  return SizedBox(
                    width: w,
                    child: Card(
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
                            Row(
                              children: [
                                Icon(c.icon, size: 16, color: theme.colorScheme.primary),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(c.title, style: AppTheme.bodySmall, overflow: TextOverflow.ellipsis),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              c.value,
                              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              c.sub,
                              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: AppTheme.sizeLarge),

          // Progress Bars Card
          Card(
            elevation: 0,
            color: AppTheme.surface1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.containerBorderRadius)),
            child: Padding(
              padding: const EdgeInsets.all(AppTheme.sizeMedium),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isZh ? '目标达成进度' : 'Execution Progress',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: AppTheme.sizeMedium),
                  _buildProgressLine(
                    context,
                    label: isZh ? '任务达成率' : 'Task Completion',
                    trailing: '${(taskRatio * 100).round()}%',
                    ratio: taskRatio,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: AppTheme.sizeMedium),
                  _buildProgressLine(
                    context,
                    label: isZh ? '习惯执行率' : 'Habit Consistency',
                    trailing: '${(snap.habitCompletionRate * 100).round()}%',
                    ratio: snap.habitCompletionRate,
                    color: Colors.green,
                  ),
                ],
              ),
            ),
          ),

          if (snap.topApps.isNotEmpty) ...[
            const SizedBox(height: AppTheme.sizeLarge),
            _buildRankedListCard(
              context,
              icon: Icons.apps_rounded,
              title: isZh ? '应用使用 Top 5' : 'Top 5 Apps Used',
              items: snap.topApps,
              totalSeconds: snap.appUsageTotalSeconds,
              isZh: isZh,
            ),
          ],

          if (snap.topTags.isNotEmpty) ...[
            const SizedBox(height: AppTheme.sizeLarge),
            _buildRankedListCard(
              context,
              icon: Icons.label_outline,
              title: isZh ? '标签时间分布（工作 vs 娱乐）' : 'Time by Tag (Work vs Leisure)',
              items: snap.topTags,
              totalSeconds: snap.topTags.fold(0, (a, b) => a + b.seconds),
              isZh: isZh,
            ),
          ],

          const SizedBox(height: AppTheme.sizeLarge),
          _buildInsightCard(context, snap, isZh),
        ],
      ),
    );
  }

  Widget _buildProgressLine(
    BuildContext context, {
    required String label,
    required String trailing,
    required double ratio,
    required Color color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: AppTheme.bodyMedium)),
            Text(trailing, style: AppTheme.labelLarge.copyWith(fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            minHeight: 8,
            color: color,
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ),
      ],
    );
  }

  Widget _buildRankedListCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required List<_RankedDurationItem> items,
    required int totalSeconds,
    required bool isZh,
  }) {
    final maxSeconds = items.first.seconds > 0 ? items.first.seconds : 1;
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: AppTheme.surface1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.containerBorderRadius)),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.sizeMedium),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: AppTheme.sizeMedium),
            for (final item in items) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(item.name, style: AppTheme.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatDuration(item.seconds, isZh),
                    style: AppTheme.bodySmall.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: (item.seconds / maxSeconds).clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: AppTheme.sizeSmall),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInsightCard(BuildContext context, _ReviewSnapshot snap, bool isZh) {
    final tips = <String>[];
    if (snap.tasksOverdue > 0) {
      tips.add(isZh
          ? '当前还有 ${snap.tasksOverdue} 项逾期未完成任务，建议在「今日」页顶部一键顺延或拆分处理。'
          : 'You have ${snap.tasksOverdue} overdue tasks — consider postponing them to Today or breaking them down.');
    }
    if (snap.totalFocusSeconds > 0 && snap.appUsageTotalSeconds > 0) {
      final focusShare = ((snap.totalFocusSeconds / (snap.totalFocusSeconds + snap.appUsageTotalSeconds)) * 100).round();
      tips.add(isZh
          ? '已记录的专注时长占总记录时间的 $focusShare%，保持工作与放松的节奏平衡。'
          : 'Logged focus accounts for $focusShare% of combined tracked time.');
    }
    if (snap.habitCheckIns > 0) {
      tips.add(isZh
          ? '本周期累计完成 ${snap.habitCheckIns} 次习惯打卡，继续保持连胜势头！'
          : 'Logged ${snap.habitCheckIns} habit check-ins in this period — keep the momentum going!');
    }
    if (tips.isEmpty) {
      tips.add(isZh
          ? '开始完成任务、打卡习惯或开启番茄专注计时，这里将自动生成你的专属效率复盘。'
          : 'Complete tasks, check in habits, or run focus sessions to populate your productivity summary.');
    }

    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.containerBorderRadius)),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.sizeMedium),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  isZh ? '复盘小结' : 'Review Highlights',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.sizeSmall),
            for (final tip in tips)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• $tip', style: AppTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}
