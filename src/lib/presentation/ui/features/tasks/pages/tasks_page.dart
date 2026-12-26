import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mediatr/mediatr.dart';
import 'package:whph/core/application/features/tasks/models/task_sort_fields.dart';
import 'package:whph/main.dart';
import 'package:whph/presentation/ui/features/tasks/components/task_list_options.dart';
import 'package:whph/presentation/ui/features/tasks/constants/task_defaults.dart';
import 'package:whph/presentation/ui/features/tasks/components/task_add_button.dart';
import 'package:whph/presentation/ui/features/tasks/components/task_add_floating_button.dart';
import 'package:whph/presentation/ui/features/tasks/components/tasks_list.dart';
import 'package:whph/presentation/ui/features/tasks/models/task_view_mode.dart';
import 'package:whph/presentation/ui/features/tasks/pages/task_details_page.dart';
import 'package:whph/presentation/ui/shared/enums/pagination_mode.dart';
import 'package:whph/presentation/ui/shared/components/loading_overlay.dart';
import 'package:whph/presentation/ui/shared/components/responsive_scaffold_layout.dart';
import 'package:acore/utils/dialog_size.dart';
import 'package:whph/presentation/ui/shared/models/dropdown_option.dart';
import 'package:whph/presentation/ui/shared/components/kebab_menu.dart';
import 'package:whph/presentation/ui/features/tasks/constants/task_translation_keys.dart';
import 'package:whph/presentation/ui/shared/models/sort_config.dart';
import 'package:whph/presentation/ui/shared/models/date_filter_setting.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_translation_service.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_theme_service.dart';
import 'package:acore/utils/responsive_dialog_helper.dart';
import 'package:whph/presentation/ui/shared/components/tour_overlay/tour_overlay.dart';
import 'package:whph/presentation/ui/shared/services/tour_navigation_service.dart';
import 'package:whph/presentation/ui/features/tasks/components/quick_add_task_dialog/quick_add_task_dialog.dart';
import 'package:whph/core/application/features/tasks/commands/complete_task_command.dart';
import 'package:whph/core/domain/shared/utils/logger.dart';
import 'package:whph/core/domain/shared/constants/task_error_ids.dart';
import 'package:whph/presentation/ui/features/tasks/utils/task_group_creation_handler.dart';
import 'package:whph/presentation/ui/features/tasks/components/task_calendar_view.dart';
import 'package:whph/presentation/ui/features/tasks/components/task_batch_and_quick_actions.dart';
import 'package:whph/presentation/ui/features/tasks/services/task_calendar_service.dart';
import 'package:whph/presentation/ui/shared/utils/app_locale_resolver.dart';
import 'package:whph/core/application/features/tasks/models/task_list_item.dart';

class TasksPage extends StatefulWidget {
  static const String route = '/tasks';

  const TasksPage({super.key});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> with AutomaticKeepAliveClientMixin {
  final _translationService = container.resolve<ITranslationService>();
  final _themeService = container.resolve<IThemeService>();
  final _mediator = container.resolve<Mediator>();

  // Tour keys
  final GlobalKey _addTaskButtonKey = GlobalKey();
  final GlobalKey _taskFiltersKey = GlobalKey();
  final GlobalKey<TaskListState> _taskListKey = GlobalKey<TaskListState>();
  final GlobalKey _floatingAddButtonKey = GlobalKey();
  final GlobalKey _mainContentKey = GlobalKey();

  // Multi-select batch mode state
  bool _isSelectionMode = false;
  bool _isBatchBusy = false;
  final Set<String> _selectedTaskIds = <String>{};
  late final TaskBatchService _batchService = TaskBatchService();

  final Completer<void> _pageReadyCompleter = Completer<void>();
  int _loadedComponents = 0;
  static const int _totalComponentsToLoad = 2;

  bool _isTaskListVisible = false;
  bool _isDataLoaded = false;

  // Filter state
  List<String>? _selectedTagIds;
  bool _showCompletedTasks = false;
  bool _showSubTasks = false;
  DateTime? _filterStartDate;
  DateTime? _filterEndDate;
  DateFilterSetting? _dateFilterSetting;
  String? _searchQuery;
  bool _showNoTagsFilter = false;
  SortConfig<TaskSortFields> _sortConfig = TaskDefaults.sorting;
  TaskViewMode _viewMode = TaskViewMode.list;
  TaskCalendarService? _calendarService;

  String? _handledTaskId;
  Timer? _autoRefreshUITimer;
  bool _isLoadingSettings = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _isLoadingSettings = true; // Start with loading flag true
    // Auto-start tour if multi-page tour is active
    _checkAndStartTour();
  }

  void _checkAndStartTour() async {
    if (TourNavigationService.isMultiPageTourActive && TourNavigationService.currentTourIndex == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _pageReadyCompleter.future;
        if (mounted) {
          _startTour(isMultiPageTour: true);
        }
      });
      return;
    }

    final tourAlreadyDone = await TourNavigationService.isTourCompletedOrSkipped();
    if (tourAlreadyDone) return;
  }

  void _componentLoaded() {
    _loadedComponents++;
    if (_loadedComponents >= _totalComponentsToLoad && !_pageReadyCompleter.isCompleted) {
      _pageReadyCompleter.complete();
    }
  }

  // Cache for auto-refresh dates to prevent constant recalculation
  DateTime? _cachedAutoRefreshStartDate;
  DateTime? _cachedAutoRefreshEndDate;
  DateTime? _lastAutoRefreshCheck;

  /// Get effective filter start date (calculated from DateFilterSetting if available)
  DateTime? get _effectiveFilterStartDate {
    if (_dateFilterSetting?.isQuickSelection == true && _dateFilterSetting?.isAutoRefreshEnabled == true) {
      _updateAutoRefreshCacheIfNeeded();
      return _cachedAutoRefreshStartDate ?? _filterStartDate;
    }
    return _filterStartDate;
  }

  /// Get effective filter end date (calculated from DateFilterSetting if available)
  DateTime? get _effectiveFilterEndDate {
    if (_dateFilterSetting?.isQuickSelection == true && _dateFilterSetting?.isAutoRefreshEnabled == true) {
      _updateAutoRefreshCacheIfNeeded();
      return _cachedAutoRefreshEndDate ?? _filterEndDate;
    }
    return _filterEndDate;
  }

  void _updateAutoRefreshCacheIfNeeded() {
    final now = DateTime.now();
    // Update cache only if minute has changed (for "this_minute") or if this is first check
    if (_lastAutoRefreshCheck == null ||
        now.minute != _lastAutoRefreshCheck!.minute ||
        now.hour != _lastAutoRefreshCheck!.hour ||
        now.day != _lastAutoRefreshCheck!.day) {
      final currentRange = _dateFilterSetting!.calculateCurrentDateRange();
      _cachedAutoRefreshStartDate = currentRange.startDate;
      _cachedAutoRefreshEndDate = currentRange.endDate;
      _lastAutoRefreshCheck = now;

      // Don't call setState - let TaskList handle its own refresh
    }
  }

  Future<void> _openDetails(String taskId) async {
    await ResponsiveDialogHelper.showResponsiveDialog(
      context: context,
      child: TaskDetailsPage(
        taskId: taskId,
        hideSidebar: true,
      ),
      size: DialogSize.max,
    );
  }

  void _onFilterTags(List<DropdownOption<String>> tagOptions, bool isNoneSelected) {
    if (mounted) {
      setState(() {
        _selectedTagIds = tagOptions.isEmpty ? null : tagOptions.map((option) => option.value).toList();
        _showNoTagsFilter = isNoneSelected;
      });
      _updateCalendarFilters();
    }
  }

  void _onDateFilterChange(DateTime? start, DateTime? end) {
    if (mounted) {
      setState(() {
        _filterStartDate = start;
        _filterEndDate = end;
      });
    }
  }

  void _onDateFilterSettingChange(DateFilterSetting? setting) {
    if (mounted) {
      setState(() {
        _dateFilterSetting = setting;
        // Also update the legacy fields for backward compatibility
        if (setting != null) {
          final currentRange = setting.calculateCurrentDateRange();
          _filterStartDate = currentRange.startDate;
          _filterEndDate = currentRange.endDate;
        } else {
          _filterStartDate = null;
          _filterEndDate = null;
        }
      });
    }

    // Skip auto-refresh setup during settings loading to prevent unsaved changes
    if (!_isLoadingSettings) {
      _setupAutoRefreshUI();
    }
  }

  void _onSearchChange(String? query) {
    if (mounted) {
      setState(() {
        _searchQuery = query;
      });
      _updateCalendarFilters();
    }
  }

  void _onCompletedTasksToggle(bool showCompleted) {
    if (mounted) {
      setState(() {
        _showCompletedTasks = showCompleted;
      });
      _updateCalendarFilters();
    }
  }

  void _onSubTasksToggle(bool showSubTasks) {
    if (mounted) {
      setState(() {
        _showSubTasks = showSubTasks;
      });
    }
  }

  void _onSortConfigChange(SortConfig<TaskSortFields> newConfig) {
    if (!mounted) return;
    setState(() {
      _sortConfig = newConfig;
    });
    _updateCalendarFilters();
  }

  void _updateCalendarFilters() {
    if (_calendarService == null || _viewMode != TaskViewMode.calendar) return;
    _calendarService!.setFilters(
      tags: _showNoTagsFilter ? [] : _selectedTagIds,
      noTags: _showNoTagsFilter,
      showCompleted: _showCompletedTasks,
      search: _searchQuery,
      sortBy: _sortConfig.orderOptions,
      groupBy: _sortConfig.groupOption,
      enableGrouping: _sortConfig.enableGrouping,
    );
    _calendarService!.reloadWithFilters();
  }

  void _onViewModeChange(TaskViewMode mode) {
    if (!mounted) return;
    setState(() {
      _viewMode = mode;

      _sortConfig = TaskDefaults.sortConfigForViewMode(mode, _sortConfig);

      if (mode == TaskViewMode.calendar) {
        _calendarService ??= container.resolve<TaskCalendarService>();
        _updateCalendarFilters();
      }
    });
  }

  void _onSettingsLoaded() {
    if (!mounted) return;
    setState(() {
      _isTaskListVisible = true;
      _isLoadingSettings = false;
    });
    _componentLoaded();
    _setupAutoRefreshUI();
  }

  void _onDataListed(int count) {
    if (mounted) {
      setState(() {
        _isDataLoaded = true;
      });
      _componentLoaded();
    }
  }

  Future<void> _onTaskCompleted(String taskId) async {
    try {
      await _mediator.send<CompleteTaskCommand, CompleteTaskCommandResponse>(
        CompleteTaskCommand(id: taskId),
      );
    } catch (e, stackTrace) {
      Logger.error(
        '[$TaskErrorIds.swipeGestureFailed] Failed to complete task from swipe',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  void _onAddToGroup(String groupKey) {
    TaskGroupCreationHandler.handle(
      context: context,
      input: TaskGroupCreationInput(
        groupKey: groupKey,
        groupField: _sortConfig.groupOption?.field ?? _sortConfig.orderOptions.firstOrNull?.field,
        searchQuery: _searchQuery,
        defaultTagIds: _selectedTagIds,
        showNoTagsFilter: _showNoTagsFilter,
        defaultPlannedDate: _filterStartDate,
        defaultDeadlineDate: _filterEndDate,
      ),
    );
  }

  bool get _isPageFullyLoaded {
    return _isTaskListVisible && _isDataLoaded;
  }

  void _setupAutoRefreshUI() {
    _autoRefreshUITimer?.cancel();

    // Setup minimal timer only for auto-refresh enabled quick selections
    if (_dateFilterSetting?.isQuickSelection == true && _dateFilterSetting?.isAutoRefreshEnabled == true) {
      _autoRefreshUITimer = Timer.periodic(const Duration(minutes: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }

        // CRITICAL: Don't change any widget properties, just call build
        // This should not trigger didUpdateWidget since no properties change
        if (mounted) {
          // Force a rebuild without changing state
          setState(() {}); // Empty setState - no actual state change
        }
      });
    }
  }

  @override
  void dispose() {
    _autoRefreshUITimer?.cancel();
    _calendarService?.reset();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Check if we have arguments to show task details
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map<String, dynamic> && (args.containsKey('taskId'))) {
      final taskId = args['taskId'] as String;

      // Only handle the task if we haven't already handled it or if it's a new navigation
      if (_handledTaskId != taskId) {
        _handledTaskId = taskId;

        // Schedule the dialog to open after the build is complete
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _openDetails(taskId);
          }
        });
      }
    } else {
      // Check if we have a route name that includes a task ID
      final routeName = ModalRoute.of(context)?.settings.name;
      if (routeName != null && routeName.startsWith('/tasks/') && routeName != '/tasks/details') {
        final taskId = routeName.substring('/tasks/'.length);

        // Only handle the task if we haven't already handled it
        if (_handledTaskId != taskId) {
          _handledTaskId = taskId;

          // Schedule the dialog to open after the build is complete
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openDetails(taskId);
          });
        }
      }
    }
  }

  void _enterSelectionMode([TaskListItem? initialTask]) {
    setState(() {
      _isSelectionMode = true;
      if (initialTask != null) {
        _selectedTaskIds.add(initialTask.id);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedTaskIds.clear();
    });
  }

  void _toggleTaskSelection(TaskListItem task) {
    setState(() {
      if (_selectedTaskIds.contains(task.id)) {
        _selectedTaskIds.remove(task.id);
      } else {
        _selectedTaskIds.add(task.id);
      }
    });
  }

  void _toggleSelectAll() {
    final loaded = _taskListKey.currentState?.loadedTasks ?? const <TaskListItem>[];
    final loadedIds = loaded.map((t) => t.id).toSet();
    setState(() {
      if (loadedIds.isNotEmpty && _selectedTaskIds.length >= loadedIds.length) {
        _selectedTaskIds.clear();
      } else {
        _selectedTaskIds
          ..clear()
          ..addAll(loadedIds);
      }
    });
  }

  Future<void> _runBatchOperation(
    Future<int> Function(List<String> ids) action,
    String Function(int count, bool isZh) messageBuilder,
  ) async {
    if (_selectedTaskIds.isEmpty || _isBatchBusy) return;
    final ids = _selectedTaskIds.toList();
    final isZh = AppLocaleResolver.isChineseLanguageCode(_translationService.getCurrentLanguage(context));
    setState(() => _isBatchBusy = true);
    try {
      final affected = await action(ids);
      if (!mounted) return;
      _exitSelectionMode();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(messageBuilder(affected, isZh))),
      );
    } finally {
      if (mounted) setState(() => _isBatchBusy = false);
    }
  }

  Future<void> _handleBatchDelete() async {
    if (_selectedTaskIds.isEmpty) return;
    final isZh = AppLocaleResolver.isChineseLanguageCode(_translationService.getCurrentLanguage(context));
    final count = _selectedTaskIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isZh ? '批量删除任务' : 'Delete Selected Tasks'),
        content: Text(
          isZh ? '确定要删除选中的 $count 项任务吗？此操作无法撤销。' : 'Delete $count selected tasks? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isZh ? '取消' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            child: Text(isZh ? '删除' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runBatchOperation(
      _batchService.deleteTasks,
      (n, zh) => zh ? '已删除 $n 项任务' : 'Deleted $n tasks',
    );
  }

  Future<void> _handleBatchAddTag() async {
    if (_selectedTaskIds.isEmpty) return;
    final tagId = await BatchTagPickerDialog.show(context);
    if (tagId == null || !mounted) return;
    await _runBatchOperation(
      (ids) => _batchService.addTagToTasks(ids, tagId),
      (n, zh) => zh ? '已为 $n 项任务添加标签' : 'Added tag to $n tasks',
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    const String tasksListOptionsSettingsKeySuffix = "TASKS_PAGE";
    final isZh = AppLocaleResolver.isChineseLanguageCode(_translationService.getCurrentLanguage(context));
    final loadedCount = _taskListKey.currentState?.loadedTasks.length ?? 0;

    return ResponsiveScaffoldLayout(
      title: _translationService.translate(TaskTranslationKeys.tasksPageTitle),
      appBarActions: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_viewMode == TaskViewMode.list)
              IconButton(
                icon: Icon(_isSelectionMode ? Icons.close : Icons.checklist_rtl),
                tooltip: _isSelectionMode
                    ? (isZh ? '退出批量选择' : 'Exit Multi-Select')
                    : (isZh ? '批量操作' : 'Batch Select'),
                color: _isSelectionMode ? _themeService.primaryColor : null,
                onPressed: _isSelectionMode ? _exitSelectionMode : () => _enterSelectionMode(),
              ),
            TaskAddButton(
              key: _addTaskButtonKey,
              onTaskCreated: (taskId, taskData) {
                // The task will be added through the event system
              },
              buttonColor: _themeService.primaryColor,
              initialTagIds: _showNoTagsFilter ? [] : _selectedTagIds,
              initialTitle: _searchQuery,
              initialPlannedDate: _filterStartDate,
              initialDeadlineDate: _filterEndDate,
              initialCompleted: _showCompletedTasks,
            ),
            KebabMenu(
              helpTitleKey: TaskTranslationKeys.tasksHelpTitle,
              helpMarkdownContentKey: TaskTranslationKeys.tasksHelpContent,
              onStartTour: _startIndividualTour,
            ),
          ],
        ),
      ],
      // Add floating action button for mobile devices (hidden during batch action bar)
      floatingActionButton: _isSelectionMode
          ? null
          : TaskAddFloatingButton(
        key: _floatingAddButtonKey,
        initialTagIds: _showNoTagsFilter ? [] : _selectedTagIds,
        initialTitle: _searchQuery,
        initialPlannedDate: _filterStartDate,
        initialDeadlineDate: _filterEndDate,
        initialCompleted: _showCompletedTasks,
      ),
      builder: (context) => LoadingOverlay(
        isLoading: !_isPageFullyLoaded,
        child: Column(
          key: _mainContentKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Filters with Completed Tasks Toggle
            TaskListOptions(
              key: _taskFiltersKey,
              selectedTagIds: _selectedTagIds,
              showNoTagsFilter: _showNoTagsFilter,
              selectedStartDate: _filterStartDate,
              selectedEndDate: _filterEndDate,
              dateFilterSetting: _dateFilterSetting,
              onTagFilterChange: _onFilterTags,
              onDateFilterChange: _onDateFilterChange,
              onDateFilterSettingChange: _onDateFilterSettingChange,
              onSearchChange: _onSearchChange,
              showCompletedTasks: _showCompletedTasks,
              onCompletedTasksToggle: _onCompletedTasksToggle,
              showSubTasks: _showSubTasks,
              onSubTasksToggle: _onSubTasksToggle,
              showTagFilter: true,
              showDateFilter: true,
              showSearchFilter: true,
              showCompletedTasksToggle: true,
              showSubTasksToggle: true,
              hasItems: true,
              sortConfig: _sortConfig,
              onSortChange: _onSortConfigChange,
              settingKeyVariantSuffix: tasksListOptionsSettingsKeySuffix,
              onSettingsLoaded: _onSettingsLoaded,
              viewMode: _viewMode,
              onViewModeChange: _onViewModeChange,
            ),

            // Task List / Calendar View
            if (_isTaskListVisible)
              Expanded(
                child: _viewMode == TaskViewMode.calendar && _calendarService != null
                    ? TaskCalendarView(
                        calendarService: _calendarService!,
                        onOpenDetails: _openDetails,
                        onCreateTask: (date) {
                          QuickAddTaskDialog.show(
                            context: context,
                            initialPlannedDate: date,
                          );
                        },
                        onInitialLoadComplete: () => _onDataListed(0),
                      )
                    : TaskList(
                        key: _taskListKey,
                        filterByCompleted: _showCompletedTasks,
                        filterByTags: _showNoTagsFilter ? [] : _selectedTagIds,
                        filterNoTags: _showNoTagsFilter,
                        filterByPlannedStartDate: _effectiveFilterStartDate,
                        filterByPlannedEndDate: _effectiveFilterEndDate,
                        filterByDeadlineStartDate: _effectiveFilterStartDate,
                        filterByDeadlineEndDate: _effectiveFilterEndDate,
                        filterDateOr: true,
                        includeNullDates: _dateFilterSetting?.includeNullDates ?? false,
                        search: _searchQuery,
                        includeSubTasks: _showSubTasks,
                        onClickTask: (task) => _openDetails(task.id),
                        onList: _onDataListed,
                        onTaskCompleted: _onTaskCompleted,
                        enableReordering: !_showCompletedTasks && _sortConfig.useCustomOrder,
                        sortConfig: _sortConfig,
                        useParentScroll: false,
                        paginationMode: PaginationMode.infinityScroll,
                        viewMode: _viewMode,
                        onAddToGroup: _onAddToGroup,
                        isSelectionMode: _isSelectionMode,
                        selectedTaskIds: _selectedTaskIds,
                        onToggleTaskSelection: _toggleTaskSelection,
                        onTaskLongPress: (task) => _enterSelectionMode(task),
                      ),
              ),
            if (_isSelectionMode)
              TaskBatchActionBar(
                selectedCount: _selectedTaskIds.length,
                allSelected: loadedCount > 0 && _selectedTaskIds.length >= loadedCount,
                isBusy: _isBatchBusy,
                onToggleSelectAll: _toggleSelectAll,
                onExitSelection: _exitSelectionMode,
                onCompleteSelected: () => _runBatchOperation(
                  _batchService.completeTasks,
                  (n, zh) => zh ? '已完成 $n 项任务' : 'Completed $n tasks',
                ),
                onMoveToToday: () {
                  final now = DateTime.now();
                  _runBatchOperation(
                    (ids) => _batchService.rescheduleTasks(ids, DateTime(now.year, now.month, now.day)),
                    (n, zh) => zh ? '已将 $n 项任务改期到今天' : 'Moved $n tasks to Today',
                  );
                },
                onMoveToTomorrow: () {
                  final tomorrow = DateTime.now().add(const Duration(days: 1));
                  _runBatchOperation(
                    (ids) => _batchService.rescheduleTasks(ids, DateTime(tomorrow.year, tomorrow.month, tomorrow.day)),
                    (n, zh) => zh ? '已将 $n 项任务改期到明天' : 'Moved $n tasks to Tomorrow',
                  );
                },
                onAddTag: _handleBatchAddTag,
                onDeleteSelected: _handleBatchDelete,
              ),
          ],
        ),
      ),
    );
  }

  void _startTour({bool isMultiPageTour = false}) {
    final tourSteps = [
      // 1. Page introduce
      TourStep(
        title: _translationService.translate(TaskTranslationKeys.tourTaskManagementTitle),
        description: _translationService.translate(TaskTranslationKeys.tourTaskManagementDescription),
        icon: Icons.check_circle_outline,
        targetKey: _mainContentKey,
        position: TourPosition.bottom,
      ),
      // 2. Add task button introduce
      TourStep(
        title: _translationService.translate(TaskTranslationKeys.tourAddTasksTitle),
        description: _translationService.translate(TaskTranslationKeys.tourAddTasksDescription),
        targetKey: _addTaskButtonKey,
        position: TourPosition.bottom,
      ),
      // 3. Tasks list introduce
      TourStep(
        title: _translationService.translate(TaskTranslationKeys.tourYourTasksTitle),
        description: _translationService.translate(TaskTranslationKeys.tourYourTasksDescription),
        targetKey: _taskListKey,
        position: TourPosition.top,
      ),
      // 4. List options introduce
      TourStep(
        title: _translationService.translate(TaskTranslationKeys.tourFilterSearchTitle),
        description: _translationService.translate(TaskTranslationKeys.tourFilterSearchDescription),
        targetKey: _taskFiltersKey,
        position: TourPosition.bottom,
      ),
    ];

    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      builder: (overlayContext) => TourOverlay(
        steps: tourSteps,
        onComplete: () {
          Navigator.of(overlayContext).pop();
          if (isMultiPageTour) {
            TourNavigationService.onPageTourCompleted(overlayContext);
          }
        },
        onSkip: () async {
          if (isMultiPageTour) {
            await TourNavigationService.skipMultiPageTour();
          }
          if (overlayContext.mounted) Navigator.of(overlayContext).pop();
        },
        onBack: isMultiPageTour && TourNavigationService.canNavigateBack
            ? () => TourNavigationService.navigateBackInTour(overlayContext)
            : null,
        showBackButton: isMultiPageTour,
        isFinalPageOfTour: !isMultiPageTour || TourNavigationService.currentTourIndex == 5, // Notes page is final
        translationService: _translationService,
      ),
    );
  }

  void _startIndividualTour() {
    _startTour(isMultiPageTour: false);
  }
}
