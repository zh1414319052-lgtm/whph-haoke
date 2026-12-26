import 'package:acore/acore.dart' hide Container;
import 'package:flutter/material.dart';
import 'package:mediatr/mediatr.dart';
import 'package:whph/core/application/features/tags/queries/get_list_tags_query.dart';
import 'package:whph/core/application/features/tasks/commands/add_task_tag_command.dart';
import 'package:whph/core/application/features/tasks/commands/complete_task_command.dart';
import 'package:whph/core/application/features/tasks/commands/delete_task_command.dart';
import 'package:whph/core/application/features/tasks/commands/save_task_command.dart';
import 'package:whph/core/application/features/tasks/models/task_list_item.dart';
import 'package:whph/core/application/features/tasks/queries/get_list_tasks_query.dart';
import 'package:whph/core/application/features/tasks/queries/get_task_query.dart';
import 'package:whph/core/application/features/tasks/services/abstraction/i_task_recurrence_service.dart';
import 'package:whph/core/domain/shared/utils/logger.dart';
import 'package:whph/main.dart';
import 'package:whph/presentation/ui/features/tasks/services/tasks_service.dart';
import 'package:whph/presentation/ui/shared/constants/app_theme.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_translation_service.dart';
import 'package:whph/presentation/ui/shared/utils/app_locale_resolver.dart';

/// Executes batch operations, overdue postponement, and subtask hierarchy updates.
class TaskBatchService {
  final Mediator _mediator;
  final ITaskRecurrenceService _recurrenceService;
  final TasksService _tasksService;

  TaskBatchService({
    Mediator? mediator,
    ITaskRecurrenceService? recurrenceService,
    TasksService? tasksService,
  })  : _mediator = mediator ?? container.resolve<Mediator>(),
        _recurrenceService = recurrenceService ?? container.resolve<ITaskRecurrenceService>(),
        _tasksService = tasksService ?? container.resolve<TasksService>();

  Future<int> completeTasks(Iterable<String> taskIds) async {
    int count = 0;
    for (final id in taskIds) {
      try {
        await _mediator.send<CompleteTaskCommand, CompleteTaskCommandResponse>(
          CompleteTaskCommand(id: id),
        );
        _tasksService.notifyTaskCompleted(id);
        count++;
      } catch (e, st) {
        Logger.error('TaskBatchService: Failed to complete task $id', error: e, stackTrace: st);
      }
    }
    return count;
  }

  Future<int> rescheduleTasks(Iterable<String> taskIds, DateTime localTargetDay) async {
    int count = 0;
    for (final id in taskIds) {
      try {
        final task = await _mediator.send<GetTaskQuery, GetTaskQueryResponse>(GetTaskQuery(id: id));
        DateTime targetLocal = DateTime(localTargetDay.year, localTargetDay.month, localTargetDay.day);
        if (task.plannedDate != null) {
          final prevLocal = DateTimeHelper.toLocalDateTime(task.plannedDate!);
          if (prevLocal.hour != 0 || prevLocal.minute != 0) {
            targetLocal = DateTime(
              localTargetDay.year,
              localTargetDay.month,
              localTargetDay.day,
              prevLocal.hour,
              prevLocal.minute,
            );
          }
        }
        final plannedUtc = DateTimeHelper.toUtcDateTime(targetLocal);
        DateTime? adjustedDeadline = task.deadlineDate;
        if (adjustedDeadline != null && adjustedDeadline.isBefore(plannedUtc)) {
          adjustedDeadline = plannedUtc;
        }
        await _mediator.send(SaveTaskCommand(
          id: task.id,
          title: task.title,
          priority: task.priority,
          plannedDate: plannedUtc,
          deadlineDate: adjustedDeadline,
          estimatedTime: task.estimatedTime,
          completedAt: task.completedAt,
          description: task.description,
          parentTaskId: task.parentTaskId,
          order: task.order,
          plannedDateReminderTime: task.plannedDateReminderTime,
          plannedDateReminderCustomOffset: task.plannedDateReminderCustomOffset,
          deadlineDateReminderTime: task.deadlineDateReminderTime,
          deadlineDateReminderCustomOffset: task.deadlineDateReminderCustomOffset,
          recurrenceType: task.recurrenceType,
          recurrenceInterval: task.recurrenceInterval,
          recurrenceDays: _recurrenceService.getRecurrenceDays(task),
          recurrenceStartDate: task.recurrenceStartDate,
          recurrenceEndDate: task.recurrenceEndDate,
          recurrenceCount: task.recurrenceCount,
          recurrenceParentId: task.recurrenceParentId,
          recurrenceConfiguration: task.recurrenceConfiguration,
        ));
        _tasksService.notifyTaskUpdated(id);
        count++;
      } catch (e, st) {
        Logger.error('TaskBatchService: Failed to reschedule task $id', error: e, stackTrace: st);
      }
    }
    return count;
  }

  Future<int> addTagToTasks(Iterable<String> taskIds, String tagId) async {
    int count = 0;
    for (final id in taskIds) {
      try {
        await _mediator.send(AddTaskTagCommand(taskId: id, tagId: tagId));
        _tasksService.notifyTaskUpdated(id);
        count++;
      } catch (e) {
        // Ignore duplicate-tag errors per item and continue batch
        Logger.debug('TaskBatchService: Skipped adding tag $tagId to task $id: $e');
      }
    }
    return count;
  }

  Future<int> deleteTasks(Iterable<String> taskIds) async {
    int count = 0;
    for (final id in taskIds) {
      try {
        await _mediator.send<DeleteTaskCommand, DeleteTaskCommandResponse>(DeleteTaskCommand(id: id));
        _tasksService.notifyTaskDeleted(id);
        count++;
      } catch (e, st) {
        Logger.error('TaskBatchService: Failed to delete task $id', error: e, stackTrace: st);
      }
    }
    return count;
  }

  Future<List<TaskListItem>> fetchOverdueIncompleteTasks() async {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayEnd = todayStart.subtract(const Duration(milliseconds: 1));
    final result = await _mediator.send<GetListTasksQuery, GetListTasksQueryResponse>(
      GetListTasksQuery(
        pageIndex: 0,
        pageSize: 500,
        filterByCompleted: false,
        filterByPlannedStartDate: DateTime(0),
        filterByPlannedEndDate: yesterdayEnd,
        filterByDeadlineStartDate: DateTime(0),
        filterByDeadlineEndDate: yesterdayEnd,
        filterDateOr: true,
        areParentAndSubTasksIncluded: true,
      ),
    );
    return result.items.where((t) {
      if (t.isCompleted) return false;
      final plannedOverdue = t.plannedDate != null && DateTimeHelper.toLocalDateTime(t.plannedDate!).isBefore(todayStart);
      final deadlineOverdue =
          t.deadlineDate != null && DateTimeHelper.toLocalDateTime(t.deadlineDate!).isBefore(todayStart);
      return plannedOverdue || deadlineOverdue;
    }).toList();
  }

  Future<int> postponeAllOverdueToToday() async {
    final overdue = await fetchOverdueIncompleteTasks();
    if (overdue.isEmpty) return 0;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return rescheduleTasks(overdue.map((t) => t.id), today);
  }

  /// Checks if [candidateParentId] is [taskId] or one of its descendants to avoid cycles.
  Future<bool> wouldCreateCycle(String taskId, String candidateParentId) async {
    if (taskId == candidateParentId) return true;
    String? cursor = candidateParentId;
    final visited = <String>{taskId};
    while (cursor != null && cursor.isNotEmpty) {
      if (!visited.add(cursor)) return true;
      try {
        final parent = await _mediator.send<GetTaskQuery, GetTaskQueryResponse>(GetTaskQuery(id: cursor));
        cursor = parent.parentTaskId;
      } catch (_) {
        break;
      }
    }
    return false;
  }

  /// Sets [taskId]'s parent to [newParentTaskId] (or null to promote to top-level).
  Future<bool> setTaskParent(String taskId, String? newParentTaskId) async {
    if (newParentTaskId != null && await wouldCreateCycle(taskId, newParentTaskId)) {
      return false;
    }
    final task = await _mediator.send<GetTaskQuery, GetTaskQueryResponse>(GetTaskQuery(id: taskId));
    await _mediator.send(SaveTaskCommand(
      id: task.id,
      title: task.title,
      priority: task.priority,
      plannedDate: task.plannedDate,
      deadlineDate: task.deadlineDate,
      estimatedTime: task.estimatedTime,
      completedAt: task.completedAt,
      description: task.description,
      parentTaskId: newParentTaskId,
      order: task.order,
      plannedDateReminderTime: task.plannedDateReminderTime,
      plannedDateReminderCustomOffset: task.plannedDateReminderCustomOffset,
      deadlineDateReminderTime: task.deadlineDateReminderTime,
      deadlineDateReminderCustomOffset: task.deadlineDateReminderCustomOffset,
      recurrenceType: task.recurrenceType,
      recurrenceInterval: task.recurrenceInterval,
      recurrenceDays: _recurrenceService.getRecurrenceDays(task),
      recurrenceStartDate: task.recurrenceStartDate,
      recurrenceEndDate: task.recurrenceEndDate,
      recurrenceCount: task.recurrenceCount,
      recurrenceParentId: task.recurrenceParentId,
      recurrenceConfiguration: task.recurrenceConfiguration,
    ));
    _tasksService.notifyTaskUpdated(taskId);
    if (newParentTaskId != null) {
      _tasksService.notifyTaskUpdated(newParentTaskId);
    }
    return true;
  }
}

/// Bottom action bar displayed during multi-select batch operations on TasksPage.
class TaskBatchActionBar extends StatelessWidget {
  final int selectedCount;
  final bool allSelected;
  final bool isBusy;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onExitSelection;
  final VoidCallback onCompleteSelected;
  final VoidCallback onMoveToToday;
  final VoidCallback onMoveToTomorrow;
  final VoidCallback onAddTag;
  final VoidCallback onDeleteSelected;

  const TaskBatchActionBar({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.isBusy,
    required this.onToggleSelectAll,
    required this.onExitSelection,
    required this.onCompleteSelected,
    required this.onMoveToToday,
    required this.onMoveToTomorrow,
    required this.onAddTag,
    required this.onDeleteSelected,
  });

  @override
  Widget build(BuildContext context) {
    final translationService = container.resolve<ITranslationService>();
    final isZh = AppLocaleResolver.isChineseLanguageCode(translationService.getCurrentLanguage(context));
    final theme = Theme.of(context);
    final hasSelection = selectedCount > 0 && !isBusy;

    return Material(
      elevation: 8,
      color: theme.colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppTheme.sizeSmall, vertical: AppTheme.sizeSmall),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: isZh ? '退出多选' : 'Exit Selection',
                    onPressed: isBusy ? null : onExitSelection,
                  ),
                  Expanded(
                    child: Text(
                      isZh ? '已选择 $selectedCount 项任务' : '$selectedCount selected',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: isBusy ? null : onToggleSelectAll,
                    icon: Icon(allSelected ? Icons.deselect : Icons.select_all, size: 18),
                    label: Text(allSelected ? (isZh ? '取消全选' : 'Clear') : (isZh ? '全选' : 'All')),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _BatchChipButton(
                      icon: Icons.check_circle_outline,
                      label: isZh ? '完成' : 'Complete',
                      onPressed: hasSelection ? onCompleteSelected : null,
                    ),
                    const SizedBox(width: 8),
                    _BatchChipButton(
                      icon: Icons.today,
                      label: isZh ? '改到今天' : 'Today',
                      onPressed: hasSelection ? onMoveToToday : null,
                    ),
                    const SizedBox(width: 8),
                    _BatchChipButton(
                      icon: Icons.wb_twilight,
                      label: isZh ? '改到明天' : 'Tomorrow',
                      onPressed: hasSelection ? onMoveToTomorrow : null,
                    ),
                    const SizedBox(width: 8),
                    _BatchChipButton(
                      icon: Icons.label_outline,
                      label: isZh ? '加标签' : 'Tag',
                      onPressed: hasSelection ? onAddTag : null,
                    ),
                    const SizedBox(width: 8),
                    _BatchChipButton(
                      icon: Icons.delete_outline,
                      label: isZh ? '删除' : 'Delete',
                      isDestructive: true,
                      onPressed: hasSelection ? onDeleteSelected : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BatchChipButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool isDestructive;

  const _BatchChipButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FilledButton.tonalIcon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        foregroundColor: isDestructive ? colorScheme.error : null,
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }
}

/// Compact banner shown on TodayPage when incomplete overdue tasks exist.
class OverdueTasksBanner extends StatelessWidget {
  final int overdueCount;
  final bool isBusy;
  final VoidCallback onPostponeAll;

  const OverdueTasksBanner({
    super.key,
    required this.overdueCount,
    required this.isBusy,
    required this.onPostponeAll,
  });

  @override
  Widget build(BuildContext context) {
    if (overdueCount <= 0) return const SizedBox.shrink();
    final translationService = container.resolve<ITranslationService>();
    final isZh = AppLocaleResolver.isChineseLanguageCode(translationService.getCurrentLanguage(context));
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.only(bottom: AppTheme.sizeSmall),
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.sizeMedium, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: colorScheme.error.withValues(alpha: 0.32)),
      ),
      child: Row(
        children: [
          Icon(Icons.history_toggle_off, size: 17, color: colorScheme.error),
          const SizedBox(width: AppTheme.sizeSmall),
          Expanded(
            child: Text(
              isZh ? '$overdueCount 项逾期未完成任务待处理' : '$overdueCount overdue incomplete tasks',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          TextButton(
            onPressed: isBusy ? null : onPostponeAll,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: colorScheme.error,
              textStyle: const TextStyle(fontWeight: FontWeight.w800, decoration: TextDecoration.underline),
            ),
            child: isBusy
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(isZh ? '全部顺延' : 'Move to Today'),
          ),
        ],
      ),
    );
  }
}

/// Dialog to select a tag for batch-tagging multiple tasks.
class BatchTagPickerDialog extends StatefulWidget {
  const BatchTagPickerDialog({super.key});

  static Future<String?> show(BuildContext context) {
    return showDialog<String>(
      context: context,
      builder: (_) => const BatchTagPickerDialog(),
    );
  }

  @override
  State<BatchTagPickerDialog> createState() => _BatchTagPickerDialogState();
}

class _BatchTagPickerDialogState extends State<BatchTagPickerDialog> {
  final _mediator = container.resolve<Mediator>();
  final _translationService = container.resolve<ITranslationService>();
  List<TagListItem> _tags = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadTags();
  }

  Future<void> _loadTags() async {
    try {
      final res = await _mediator.send<GetListTagsQuery, GetListTagsQueryResponse>(
        GetListTagsQuery(pageIndex: 0, pageSize: 200, showArchived: false),
      );
      if (mounted) {
        setState(() {
          _tags = res.items;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isZh = AppLocaleResolver.isChineseLanguageCode(_translationService.getCurrentLanguage(context));
    return AlertDialog(
      title: Text(isZh ? '选择要批量添加的标签' : 'Choose Tag to Add'),
      content: SizedBox(
        width: 340,
        height: 320,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _tags.isEmpty
                ? Center(child: Text(isZh ? '暂无可用标签' : 'No tags available'))
                : ListView.builder(
                    itemCount: _tags.length,
                    itemBuilder: (context, index) {
                      final tag = _tags[index];
                      return ListTile(
                        leading: const Icon(Icons.label_outline),
                        title: Text(tag.name),
                        onTap: () => Navigator.of(context).pop(tag.id),
                      );
                    },
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(isZh ? '取消' : 'Cancel'),
        ),
      ],
    );
  }
}

/// Dialog to convert an existing task into a subtask of another task (or promote to top-level).
class ParentTaskPickerDialog extends StatefulWidget {
  final String currentTaskId;
  final String? currentParentTaskId;

  const ParentTaskPickerDialog({
    super.key,
    required this.currentTaskId,
    this.currentParentTaskId,
  });

  static Future<String?> show(
    BuildContext context, {
    required String currentTaskId,
    String? currentParentTaskId,
  }) {
    return showDialog<String?>(
      context: context,
      builder: (_) => ParentTaskPickerDialog(
        currentTaskId: currentTaskId,
        currentParentTaskId: currentParentTaskId,
      ),
    );
  }

  /// Sentinel returned when user explicitly chooses "Promote to top-level task".
  static const String clearParentSentinel = '__CLEAR_PARENT__';

  @override
  State<ParentTaskPickerDialog> createState() => _ParentTaskPickerDialogState();
}

class _ParentTaskPickerDialogState extends State<ParentTaskPickerDialog> {
  final _mediator = container.resolve<Mediator>();
  final _translationService = container.resolve<ITranslationService>();
  final _searchController = TextEditingController();
  List<TaskListItem> _candidates = [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadCandidates();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadCandidates() async {
    try {
      final res = await _mediator.send<GetListTasksQuery, GetListTasksQueryResponse>(
        GetListTasksQuery(
          pageIndex: 0,
          pageSize: 200,
          filterByCompleted: false,
          areParentAndSubTasksIncluded: true,
        ),
      );
      if (mounted) {
        setState(() {
          _candidates = res.items.where((t) => t.id != widget.currentTaskId).toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isZh = AppLocaleResolver.isChineseLanguageCode(_translationService.getCurrentLanguage(context));
    final filtered = _query.trim().isEmpty
        ? _candidates
        : _candidates.where((t) => t.title.toLowerCase().contains(_query.trim().toLowerCase())).toList();

    return AlertDialog(
      title: Text(isZh ? '选择父任务（设为子任务）' : 'Convert to Subtask of...'),
      content: SizedBox(
        width: 360,
        height: 380,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: isZh ? '搜索目标父任务...' : 'Search parent task...',
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            if (widget.currentParentTaskId != null) ...[
              const SizedBox(height: 8),
              ListTile(
                dense: true,
                leading: const Icon(Icons.north_west),
                title: Text(isZh ? '移为顶级任务（取消父任务）' : 'Move to Top-Level (Remove Parent)'),
                onTap: () => Navigator.of(context).pop(ParentTaskPickerDialog.clearParentSentinel),
              ),
              const Divider(height: 1),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? Center(child: Text(isZh ? '没有可选的父任务' : 'No matching tasks'))
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final task = filtered[index];
                            final isCurrentParent = task.id == widget.currentParentTaskId;
                            return ListTile(
                              dense: true,
                              leading: Icon(
                                isCurrentParent ? Icons.check_circle : Icons.subdirectory_arrow_right,
                                color: isCurrentParent ? Theme.of(context).colorScheme.primary : null,
                              ),
                              title: Text(task.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              onTap: () => Navigator.of(context).pop(task.id),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(isZh ? '取消' : 'Cancel'),
        ),
      ],
    );
  }
}
