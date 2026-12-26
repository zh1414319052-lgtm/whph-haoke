import 'package:flutter/material.dart';
import 'dart:async';
import 'package:mediatr/mediatr.dart';
import 'package:whph/core/application/features/tags/queries/get_list_tags_query.dart';
import 'package:whph/presentation/ui/shared/utils/async_error_handler.dart';
import 'package:whph/presentation/ui/shared/constants/setting_keys.dart';
import 'package:whph/main.dart';
import 'package:whph/presentation/ui/features/tags/components/tag_select_dropdown.dart';
import 'package:whph/presentation/ui/features/tags/constants/tag_translation_keys.dart';
import 'package:whph/presentation/ui/shared/components/persistent_list_options_base.dart';
import 'package:whph/presentation/ui/shared/components/save_button.dart';
import 'package:whph/presentation/ui/shared/constants/app_theme.dart';
import 'package:whph/presentation/ui/shared/constants/shared_translation_keys.dart';
import 'package:whph/presentation/ui/shared/models/dropdown_option.dart';
import 'package:whph/presentation/ui/shared/services/abstraction/i_translation_service.dart';
import 'package:whph/presentation/ui/features/tags/constants/tag_ui_constants.dart';
import 'package:whph/presentation/ui/features/calendar/models/today_page_list_option_settings.dart';
import 'package:whph/presentation/ui/shared/utils/app_locale_resolver.dart';

class TodayPageListOptions extends PersistentListOptionsBase {
  final List<String>? selectedTagIds;
  final bool showNoTagsFilter;
  final Function(List<String>?, bool)? onFilterChange;
  final bool hideNonReminderDayHabits;
  final ValueChanged<bool>? onHideNonReminderDayHabitsChanged;

  const TodayPageListOptions({
    super.key,
    this.selectedTagIds,
    this.showNoTagsFilter = false,
    this.onFilterChange,
    this.hideNonReminderDayHabits = false,
    this.onHideNonReminderDayHabitsChanged,
    super.onSettingsLoaded,
    super.showSaveButton = true,
    super.hasUnsavedChanges = false,
    super.settingKeyVariantSuffix,
  });

  @override
  State<TodayPageListOptions> createState() => _TodayPageListOptionsState();
}

class _TodayPageListOptionsState extends PersistentListOptionsBaseState<TodayPageListOptions> {
  final Mediator _mediator = container.resolve<Mediator>();
  final ITranslationService _translationService = container.resolve<ITranslationService>();

  @override
  void initSettingKey() {
    settingKey = widget.settingKeyVariantSuffix != null
        ? "${SettingKeys.todayPageListOptionsSettings}_${widget.settingKeyVariantSuffix}"
        : SettingKeys.todayPageListOptionsSettings;
  }

  @override
  Future<void> loadSavedListOptionSettings() async {
    final savedSettings = await filterSettingsManager.loadFilterSettings(
      settingKey: settingKey,
    );

    if (savedSettings != null && mounted) {
      final filterSettings = TodayPageListOptionSettings.fromJson(savedSettings);

      if (filterSettings.selectedTagIds != null && filterSettings.selectedTagIds!.isNotEmpty) {
        final query = GetListTagsQuery(
          pageIndex: 0,
          pageSize: filterSettings.selectedTagIds!.length,
          filterByTags: filterSettings.selectedTagIds!,
        );

        final tagResult = await _mediator.send<GetListTagsQuery, GetListTagsQueryResponse>(query);

        if (tagResult.items.isNotEmpty) {
          widget.onFilterChange?.call(filterSettings.selectedTagIds, filterSettings.showNoTagsFilter);
        }
      } else if (filterSettings.showNoTagsFilter) {
        widget.onFilterChange?.call(null, true);
      }
    }

    if (mounted) {
      setState(() {
        isSettingLoaded = true;
      });
    }
    widget.onSettingsLoaded?.call();
  }

  @override
  Future<void> handleFilterChange() async {
    if (!mounted) return;

    setState(() {
      hasUnsavedChanges = true;
    });
    await checkForUnsavedChanges();
  }

  @override
  Future<void> saveFilterSettings() async {
    await AsyncErrorHandler.executeVoid(
      context: context,
      errorMessage: _translationService.translate(SharedTranslationKeys.savingError),
      operation: () async {
        final settings = TodayPageListOptionSettings(
          selectedTagIds: widget.selectedTagIds,
          showNoTagsFilter: widget.showNoTagsFilter,
        );

        await filterSettingsManager.saveFilterSettings(
          settingKey: settingKey,
          filterSettings: settings.toJson(),
        );

        if (mounted) {
          setState(() {
            hasUnsavedChanges = false;
          });

          showSavedMessageTemporarily();
          widget.onSaveSettings?.call();
        }
      },
    );
  }

  @override
  Future<void> checkForUnsavedChanges() async {
    final currentSettings = TodayPageListOptionSettings(
      selectedTagIds: widget.selectedTagIds,
      showNoTagsFilter: widget.showNoTagsFilter,
    ).toJson();

    final hasChanges = await filterSettingsManager.hasUnsavedChanges(
      settingKey: settingKey,
      currentSettings: currentSettings,
    );

    if (mounted && hasUnsavedChanges != hasChanges) {
      setState(() {
        hasUnsavedChanges = hasChanges;
      });
    }
  }

  bool _hasFilterChanges(TodayPageListOptions oldWidget) {
    return widget.selectedTagIds != oldWidget.selectedTagIds || widget.showNoTagsFilter != oldWidget.showNoTagsFilter;
  }

  @override
  void didUpdateWidget(TodayPageListOptions oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (_hasFilterChanges(oldWidget)) {
      Future.microtask(handleFilterChange);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isSettingLoaded) {
      return const SizedBox.shrink();
    }

    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                TagSelectDropdown(
                  isMultiSelect: true,
                  showNoneOption: true,
                  initialNoneSelected: widget.showNoTagsFilter,
                  icon: TagUiConstants.tagIcon,
                  iconSize: AppTheme.iconSizeMedium,
                  color: widget.showNoTagsFilter || (widget.selectedTagIds?.isNotEmpty ?? false)
                      ? Theme.of(context).primaryColor
                      : Colors.grey,
                  tooltip: _translationService.translate(TagTranslationKeys.selectTooltip),
                  showSelectedInDropdown: false,
                  onTagsSelected: (selectedTags, isNoneSelected) {
                    final newTags = selectedTags.map((t) => t.value).toList();
                    widget.onFilterChange?.call(newTags, isNoneSelected);
                    setState(() {
                      hasUnsavedChanges = true;
                    });
                    handleFilterChange();
                  },
                  initialSelectedTags: widget.selectedTagIds != null
                      ? widget.selectedTagIds!.map((id) => DropdownOption(value: id, label: '')).toList()
                      : [],
                  showLength: true,
                ),
                if (widget.onHideNonReminderDayHabitsChanged != null) ...[
                  const SizedBox(width: AppTheme.sizeXSmall),
                  FilterChip(
                    avatar: Icon(
                      Icons.notifications_active_outlined,
                      size: 15,
                      color: widget.hideNonReminderDayHabits
                          ? Theme.of(context).colorScheme.onSecondary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    label: Text(
                      AppLocaleResolver.isChineseLanguageCode(_translationService.getCurrentLanguage(context))
                          ? '仅今日提醒习惯'
                          : 'Reminder days only',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: widget.hideNonReminderDayHabits
                                ? Theme.of(context).colorScheme.onSecondary
                                : Theme.of(context).colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    selected: widget.hideNonReminderDayHabits,
                    showCheckmark: false,
                    selectedColor: Theme.of(context).colorScheme.secondary,
                    backgroundColor: Theme.of(context).colorScheme.surface,
                    side: BorderSide(
                      color: widget.hideNonReminderDayHabits
                          ? Theme.of(context).colorScheme.secondary
                          : Theme.of(context).colorScheme.outline,
                    ),
                    visualDensity: VisualDensity.compact,
                    onSelected: (value) => widget.onHideNonReminderDayHabitsChanged?.call(value),
                  ),
                ],
                if (widget.showSaveButton)
                  SaveButton(
                    hasUnsavedChanges: hasUnsavedChanges,
                    showSavedMessage: showSavedMessage,
                    onSave: saveFilterSettings,
                    tooltip: _translationService.translate(SharedTranslationKeys.saveListOptions),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
