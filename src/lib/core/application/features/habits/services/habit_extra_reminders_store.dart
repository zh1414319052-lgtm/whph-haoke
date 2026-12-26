import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mediatr/mediatr.dart';
import 'package:whph/core/application/features/settings/commands/save_setting_command.dart';
import 'package:whph/core/application/features/settings/queries/get_setting_query.dart';
import 'package:whph/core/domain/features/settings/setting.dart';
import 'package:whph/core/domain/shared/utils/logger.dart';
import 'package:whph/presentation/ui/shared/constants/setting_keys.dart';

/// Stores additional daily reminder times per habit in the settings table
/// (JSON map `{ "<habitId>": ["14:00", "20:30"] }`) without requiring a DB schema migration.
class HabitExtraRemindersStore {
  final Mediator _mediator;

  HabitExtraRemindersStore(this._mediator);

  static String formatTimeOfDay(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  static TimeOfDay? parseTimeOfDay(String raw) {
    final parts = raw.trim().split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
    return TimeOfDay(hour: h, minute: m);
  }

  Future<Map<String, List<String>>> _loadAllMap() async {
    try {
      final setting = await _mediator.send<GetSettingQuery, Setting?>(
        GetSettingQuery(key: SettingKeys.habitExtraReminderTimes),
      );
      if (setting == null || setting.value.trim().isEmpty) return {};
      final decoded = jsonDecode(setting.value);
      if (decoded is! Map<String, dynamic>) return {};
      final result = <String, List<String>>{};
      for (final entry in decoded.entries) {
        if (entry.value is List) {
          final times = (entry.value as List).whereType<String>().where((s) => parseTimeOfDay(s) != null).toList();
          if (times.isNotEmpty) {
            result[entry.key] = times;
          }
        }
      }
      return result;
    } catch (e, st) {
      Logger.error('HabitExtraRemindersStore: Failed to load extra reminders map', error: e, stackTrace: st);
      return {};
    }
  }

  Future<void> _saveAllMap(Map<String, List<String>> map) async {
    await _mediator.send(SaveSettingCommand(
      key: SettingKeys.habitExtraReminderTimes,
      value: jsonEncode(map),
      valueType: SettingValueType.string,
    ));
  }

  Future<List<TimeOfDay>> getExtraTimes(String habitId) async {
    final map = await _loadAllMap();
    final raw = map[habitId] ?? const [];
    final times = raw.map(parseTimeOfDay).whereType<TimeOfDay>().toList();
    times.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
    return times;
  }

  Future<void> setExtraTimes(String habitId, List<TimeOfDay> times, {TimeOfDay? primaryTime}) async {
    final map = await _loadAllMap();
    final primaryStr = primaryTime != null ? formatTimeOfDay(primaryTime) : null;
    final normalized = <String>{};
    for (final t in times) {
      final formatted = formatTimeOfDay(t);
      if (formatted != primaryStr) {
        normalized.add(formatted);
      }
    }
    final sorted = normalized.toList()..sort();
    if (sorted.isEmpty) {
      map.remove(habitId);
    } else {
      map[habitId] = sorted;
    }
    await _saveAllMap(map);
  }

  Future<void> removeHabit(String habitId) async {
    try {
      final map = await _loadAllMap();
      if (map.remove(habitId) != null) {
        await _saveAllMap(map);
      }
    } catch (e, st) {
      Logger.error('HabitExtraRemindersStore: Failed to remove habit $habitId', error: e, stackTrace: st);
    }
  }
}
