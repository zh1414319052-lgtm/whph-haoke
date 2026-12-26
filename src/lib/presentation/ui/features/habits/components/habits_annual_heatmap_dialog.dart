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

class _HeatmapHabitSummary {
  final String id;
  final String name;
  final HabitType type;
  final int dailyTarget;

  const _HeatmapHabitSummary({
    required this.id,
    required this.name,
    required this.type,
    required this.dailyTarget,
  });
}

class _DayHabitBreakdown {
  final List<_HeatmapHabitSummary> completedGood;
  final List<_HeatmapHabitSummary> missedGood;
  final List<_HeatmapHabitSummary> violatedBad;

  const _DayHabitBreakdown({
    required this.completedGood,
    required this.missedGood,
    required this.violatedBad,
  });
}

/// Full-screen annual heatmap aggregating all active habits over the past 365 days.
class HabitsAnnualHeatmapDialog extends StatefulWidget {
  const HabitsAnnualHeatmapDialog({super.key});

  static Future<void> show(BuildContext context) {
    return ResponsiveDialogHelper.showResponsiveDialog(
      context: context,
      child: const HabitsAnnualHeatmapDialog(),
      size: DialogSize.max,
    );
  }

  @override
  State<HabitsAnnualHeatmapDialog> createState() => _HabitsAnnualHeatmapDialogState();
}

class _HabitsAnnualHeatmapDialogState extends State<HabitsAnnualHeatmapDialog> {
  final _translationService = container.resolve<ITranslationService>();
  final _scrollController = ScrollController();

  bool _loading = true;
  String? _error;

  List<_HeatmapHabitSummary> _habits = const [];
  // Local day key (yyyy-MM-dd) -> habitId -> status counts
  final Map<String, Map<String, int>> _completeCountsByDay = {};
  final Map<String, Set<String>> _badViolationsByDay = {};

  late DateTime _today;
  late DateTime _gridStartDate;
  late int _totalWeeks;
  late DateTime _selectedDate;

  int _totalCheckInDays = 0;
  int _currentStreak = 0;
  int _bestStreak = 0;
  double _thirtyDayRate = 0.0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    _selectedDate = _today;
    // Align grid start to Monday ~52 weeks ago so columns form full Mon..Sun weeks
    final approxStart = _today.subtract(const Duration(days: 364));
    _gridStartDate = approxStart.subtract(Duration(days: approxStart.weekday - 1));
    final totalDays = _today.difference(_gridStartDate).inDays + 1;
    _totalWeeks = (totalDays / 7).ceil();
    _loadData();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _loadData() async {
    try {
      final db = AppDatabase.instance();
      final habitRows = await db.customSelect(
        '''
        SELECT id, name, type, has_goal, daily_target
        FROM habit_table
        WHERE deleted_date IS NULL AND archived_date IS NULL
        ORDER BY "order" ASC, created_date ASC
        ''',
        readsFrom: {db.habitTable},
      ).get();

      final habits = habitRows.map((row) {
        final hasGoal = (row.data['has_goal'] == 1 || row.data['has_goal'] == true);
        final rawTarget = row.read<int?>('daily_target') ?? 1;
        return _HeatmapHabitSummary(
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          type: HabitType.fromId(row.read<int?>('type')),
          dailyTarget: hasGoal && rawTarget > 0 ? rawTarget : 1,
        );
      }).toList();

      final startUtc = _gridStartDate.subtract(const Duration(days: 1)).toUtc();
      final recordRows = await db.customSelect(
        '''
        SELECT habit_id, occurred_at, status
        FROM habit_record_table
        WHERE deleted_date IS NULL AND occurred_at >= ?
        ''',
        variables: [Variable<DateTime>(startUtc)],
        readsFrom: {db.habitRecordTable},
      ).get();

      _completeCountsByDay.clear();
      _badViolationsByDay.clear();

      final activeIds = habits.map((h) => h.id).toSet();
      final habitById = {for (final h in habits) h.id: h};

      for (final row in recordRows) {
        final habitId = row.read<String>('habit_id');
        if (!activeIds.contains(habitId)) continue;
        final occurredAtUtc = row.read<DateTime>('occurred_at');
        final localDate = DateTimeHelper.toLocalDateTime(occurredAtUtc);
        final localDay = DateTime(localDate.year, localDate.month, localDate.day);
        if (localDay.isBefore(_gridStartDate) || localDay.isAfter(_today)) continue;

        final key = _dayKey(localDay);
        final statusIndex = row.read<int?>('status') ?? HabitRecordStatus.complete.index;
        final habit = habitById[habitId]!;

        if (habit.type == HabitType.good && statusIndex == HabitRecordStatus.complete.index) {
          final dayMap = _completeCountsByDay.putIfAbsent(key, () => {});
          dayMap[habitId] = (dayMap[habitId] ?? 0) + 1;
        } else if (habit.type == HabitType.bad && statusIndex == HabitRecordStatus.notDone.index) {
          _badViolationsByDay.putIfAbsent(key, () => <String>{}).add(habitId);
        }
      }

      _computeStats(habits);

      if (mounted) {
        setState(() {
          _habits = habits;
          _loading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
          }
        });
      }
    } catch (e, st) {
      Logger.error('HabitsAnnualHeatmapDialog: failed to load heatmap data', error: e, stackTrace: st);
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  void _computeStats(List<_HeatmapHabitSummary> habits) {
    final goodHabits = habits.where((h) => h.type == HabitType.good).toList();
    int totalCompletedHabitDays = 0;
    int bestStreak = 0;
    int runningStreak = 0;

    final start365 = _today.subtract(const Duration(days: 364));
    for (int i = 0; i <= 364; i++) {
      final day = start365.add(Duration(days: i));
      final completed = _completedGoodCountOn(day, goodHabits);
      totalCompletedHabitDays += completed;
      if (completed > 0) {
        runningStreak++;
        if (runningStreak > bestStreak) bestStreak = runningStreak;
      } else {
        runningStreak = 0;
      }
    }

    // Current streak allows today not completed yet if yesterday was active
    int currentStreak = 0;
    DateTime cursor = _today;
    if (_completedGoodCountOn(cursor, goodHabits) == 0) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    while (!cursor.isBefore(start365) && _completedGoodCountOn(cursor, goodHabits) > 0) {
      currentStreak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    // 30-day average completion rate across active good habits
    double thirtyDayRate = 0.0;
    if (goodHabits.isNotEmpty) {
      int sumCompleted = 0;
      for (int i = 0; i < 30; i++) {
        sumCompleted += _completedGoodCountOn(_today.subtract(Duration(days: i)), goodHabits);
      }
      thirtyDayRate = (sumCompleted / (goodHabits.length * 30.0)).clamp(0.0, 1.0);
    }

    _totalCheckInDays = totalCompletedHabitDays;
    _currentStreak = currentStreak;
    _bestStreak = bestStreak;
    _thirtyDayRate = thirtyDayRate;
  }

  int _completedGoodCountOn(DateTime day, List<_HeatmapHabitSummary> goodHabits) {
    final dayMap = _completeCountsByDay[_dayKey(day)];
    if (dayMap == null || dayMap.isEmpty) return 0;
    int count = 0;
    for (final h in goodHabits) {
      if ((dayMap[h.id] ?? 0) >= h.dailyTarget) {
        count++;
      }
    }
    return count;
  }

  int _intensityLevel(DateTime day) {
    final goodHabits = _habits.where((h) => h.type == HabitType.good).toList();
    if (goodHabits.isEmpty) return 0;
    final count = _completedGoodCountOn(day, goodHabits);
    if (count <= 0) return 0;
    final ratio = count / goodHabits.length;
    if (ratio >= 0.99) return 4;
    if (ratio >= 0.66) return 3;
    if (ratio >= 0.33) return 2;
    return 1;
  }

  Color _colorForLevel(BuildContext context, int level) {
    final primary = Theme.of(context).colorScheme.primary;
    final empty = Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.6);
    switch (level) {
      case 0:
        return empty;
      case 1:
        return primary.withValues(alpha: 0.28);
      case 2:
        return primary.withValues(alpha: 0.52);
      case 3:
        return primary.withValues(alpha: 0.76);
      default:
        return primary;
    }
  }

  _DayHabitBreakdown _breakdownFor(DateTime day) {
    final key = _dayKey(day);
    final dayMap = _completeCountsByDay[key] ?? const {};
    final badViolations = _badViolationsByDay[key] ?? const {};

    final completedGood = <_HeatmapHabitSummary>[];
    final missedGood = <_HeatmapHabitSummary>[];
    final violatedBad = <_HeatmapHabitSummary>[];

    for (final h in _habits) {
      if (h.type == HabitType.good) {
        if ((dayMap[h.id] ?? 0) >= h.dailyTarget) {
          completedGood.add(h);
        } else {
          missedGood.add(h);
        }
      } else if (badViolations.contains(h.id)) {
        violatedBad.add(h);
      }
    }

    return _DayHabitBreakdown(
      completedGood: completedGood,
      missedGood: missedGood,
      violatedBad: violatedBad,
    );
  }

  String _monthLabel(int month, bool isZh) {
    if (isZh) return '$month月';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return months[(month - 1).clamp(0, 11)];
  }

  @override
  Widget build(BuildContext context) {
    final isZh = AppLocaleResolver.isChineseLanguageCode(_translationService.getCurrentLanguage(context));
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isZh ? '全习惯年度热力图' : 'Habits Annual Heatmap',
          style: AppTheme.headlineSmall,
        ),
        elevation: 0,
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!))
                : _habits.isEmpty
                    ? Center(
                        child: Text(
                          isZh ? '暂无活跃习惯，创建习惯后即可查看年度热力图。' : 'No active habits yet.',
                          style: theme.textTheme.bodyMedium,
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(AppTheme.sizeLarge),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildKpiStrip(context, isZh),
                            const SizedBox(height: AppTheme.sizeLarge),
                            _buildHeatmapCard(context, isZh),
                            const SizedBox(height: AppTheme.sizeLarge),
                            _buildSelectedDayCard(context, isZh),
                          ],
                        ),
                      ),
      ),
    );
  }

  Widget _buildKpiStrip(BuildContext context, bool isZh) {
    final goodCount = _habits.where((h) => h.type == HabitType.good).length;
    final items = [
      (
        icon: Icons.repeat_rounded,
        label: isZh ? '活跃习惯' : 'Active Habits',
        value: '$goodCount',
      ),
      (
        icon: Icons.check_circle_outline,
        label: isZh ? '365天打卡' : '365d Check-ins',
        value: '$_totalCheckInDays',
      ),
      (
        icon: Icons.local_fire_department_outlined,
        label: isZh ? '当前 / 最长连胜' : 'Streak (Cur/Best)',
        value: isZh ? '$_currentStreak天 / $_bestStreak天' : '${_currentStreak}d / ${_bestStreak}d',
      ),
      (
        icon: Icons.trending_up_rounded,
        label: isZh ? '近30天完成率' : '30d Rate',
        value: '${(_thirtyDayRate * 100).round()}%',
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossCount = constraints.maxWidth >= 600 ? 4 : 2;
        final itemWidth = (constraints.maxWidth - AppTheme.sizeSmall * (crossCount - 1)) / crossCount;
        return Wrap(
          spacing: AppTheme.sizeSmall,
          runSpacing: AppTheme.sizeSmall,
          children: items.map((item) {
            return SizedBox(
              width: itemWidth,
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
                          Icon(item.icon, size: 16, color: Theme.of(context).colorScheme.primary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.label,
                              style: AppTheme.bodySmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.value,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildHeatmapCard(BuildContext context, bool isZh) {
    const double cellSize = 14.0;
    const double cellGap = 3.0;
    final weekdayLabels = isZh ? ['一', '', '三', '', '五', '', '日'] : ['M', '', 'W', '', 'F', '', 'S'];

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
                Expanded(
                  child: Text(
                    isZh ? '过去 52 周总览（点击任意日期查看明细）' : 'Past 52 Weeks (tap any day for details)',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.sizeSmall),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Weekday labels column
                Padding(
                  padding: const EdgeInsets.only(top: 18, right: 6),
                  child: Column(
                    children: List.generate(7, (row) {
                      return SizedBox(
                        height: cellSize + cellGap,
                        child: Center(
                          child: Text(
                            weekdayLabels[row],
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                // Scrollable weeks grid
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    scrollDirection: Axis.horizontal,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Month header row
                        Row(
                          children: List.generate(_totalWeeks, (weekIdx) {
                            final weekStart = _gridStartDate.add(Duration(days: weekIdx * 7));
                            final prevWeekStart =
                                weekIdx > 0 ? _gridStartDate.add(Duration(days: (weekIdx - 1) * 7)) : null;
                            final showMonth = prevWeekStart == null || weekStart.month != prevWeekStart.month;
                            return SizedBox(
                              width: cellSize + cellGap,
                              height: 18,
                              child: showMonth
                                  ? OverflowBox(
                                      maxWidth: 36,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        _monthLabel(weekStart.month, isZh),
                                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                              fontSize: 10,
                                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                    )
                                  : null,
                            );
                          }),
                        ),
                        // 7 rows x N weeks
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: List.generate(_totalWeeks, (weekIdx) {
                            return Column(
                              children: List.generate(7, (dayIdx) {
                                final date = _gridStartDate.add(Duration(days: weekIdx * 7 + dayIdx));
                                final isFuture = date.isAfter(_today);
                                final isSelected = DateTimeHelper.isSameDay(date, _selectedDate);
                                final level = isFuture ? -1 : _intensityLevel(date);

                                return GestureDetector(
                                  onTap: isFuture ? null : () => setState(() => _selectedDate = date),
                                  child: Container(
                                    width: cellSize,
                                    height: cellSize,
                                    margin: const EdgeInsets.only(right: cellGap, bottom: cellGap),
                                    decoration: BoxDecoration(
                                      color: isFuture ? Colors.transparent : _colorForLevel(context, level),
                                      borderRadius: BorderRadius.circular(3),
                                      border: isSelected
                                          ? Border.all(
                                              color: Theme.of(context).colorScheme.onSurface,
                                              width: 1.5,
                                            )
                                          : null,
                                    ),
                                  ),
                                );
                              }),
                            );
                          }),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.sizeSmall),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  isZh ? '少' : 'Less',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                const SizedBox(width: 6),
                for (int level = 0; level <= 4; level++)
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: _colorForLevel(context, level),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                const SizedBox(width: 6),
                Text(
                  isZh ? '多' : 'More',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedDayCard(BuildContext context, bool isZh) {
    final breakdown = _breakdownFor(_selectedDate);
    final totalGood = breakdown.completedGood.length + breakdown.missedGood.length;
    final dateStr =
        '${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}';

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
                Icon(Icons.event_note_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  isZh ? '$dateStr 打卡明细' : '$dateStr Details',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Text(
                  '${breakdown.completedGood.length} / $totalGood',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.sizeMedium),
            if (breakdown.completedGood.isNotEmpty) ...[
              Text(
                isZh ? '已完成 (${breakdown.completedGood.length})' : 'Completed (${breakdown.completedGood.length})',
                style: AppTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: breakdown.completedGood
                    .map((h) => Chip(
                          avatar: const Icon(Icons.check_circle, size: 16, color: Colors.green),
                          label: Text(h.name, style: AppTheme.bodySmall),
                          visualDensity: VisualDensity.compact,
                        ))
                    .toList(),
              ),
              const SizedBox(height: AppTheme.sizeMedium),
            ],
            if (breakdown.missedGood.isNotEmpty) ...[
              Text(
                isZh ? '未完成 (${breakdown.missedGood.length})' : 'Not Completed (${breakdown.missedGood.length})',
                style: AppTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: breakdown.missedGood
                    .map((h) => Chip(
                          avatar: Icon(Icons.radio_button_unchecked,
                              size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          label: Text(h.name, style: AppTheme.bodySmall),
                          visualDensity: VisualDensity.compact,
                        ))
                    .toList(),
              ),
            ],
            if (breakdown.violatedBad.isNotEmpty) ...[
              const SizedBox(height: AppTheme.sizeMedium),
              Text(
                isZh ? '戒除习惯破戒记录 (${breakdown.violatedBad.length})' : 'Bad Habit Slips (${breakdown.violatedBad.length})',
                style: AppTheme.labelMedium.copyWith(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: breakdown.violatedBad
                    .map((h) => Chip(
                          avatar: Icon(Icons.close, size: 16, color: Theme.of(context).colorScheme.error),
                          label: Text(h.name, style: AppTheme.bodySmall),
                          visualDensity: VisualDensity.compact,
                        ))
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
