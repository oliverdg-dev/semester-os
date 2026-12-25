import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';
import 'package:semester_os/features/dashboard/domain/today_summary.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/reminders/presentation/reminders_screen.dart';
import 'package:semester_scheduler/semester_scheduler.dart';

import '../support/markdown.dart';

/// DESIGN_SYSTEM §8 lists every warning the scheduler and the app can raise,
/// and nothing else.

/// type -> label cell of the §8 table.
Map<String, String> _rows() {
  final section = markdownSection(
    File('docs/DESIGN_SYSTEM.md').readAsStringSync(),
    '## 8. Warning taxonomy',
  );
  final lines = section.split('\n').map((l) => l.trim()).toList();
  final header = lines.indexWhere((l) => l.contains('Warning type'));
  expect(header, isNonNegative, reason: 'the table header');
  expect(lines[header + 1], contains('---'), reason: 'the separator');
  final rows = <String, String>{};
  // Markdown ends a table at a blank line; everything before it is a row, with
  // or without outer pipes.
  for (final line in lines.skip(header + 2).takeWhile((l) => l.isNotEmpty)) {
    final cells = line
        .replaceAll(RegExp(r'^\||\|$'), '')
        .split('|')
        .map((c) => c.trim())
        .toList();
    expect(cells, hasLength(6), reason: 'row "$line"');
    expect(rows, isNot(contains(cells[0])), reason: 'listed twice');
    rows[cells[0]] = cells[3];
  }
  expect(rows.length, greaterThanOrEqualTo(12), reason: 'the table was read');
  return rows;
}

/// Row names that differ from the code's name.
const _rowName = {
  'taskOverdue': 'overdue',
  'beyondPlanningWindow': 'plannedLater',
};

/// Every `PlanWarning` subclass (sealed, so all are in outputs.dart) and every
/// unscheduled reason, by row name.
Set<String> _schedulerTypes() {
  final source = File('packages/semester_scheduler/lib/src/outputs.dart')
      .readAsStringSync();
  final classes = [
    for (final m in RegExp(
      r'\bclass\s+(\w+)\s+(?:extends|implements)\s+PlanWarning\b',
    ).allMatches(source))
      '${m[1]![0].toLowerCase()}${m[1]!.substring(1)}',
  ];
  expect(classes.length, greaterThanOrEqualTo(7), reason: 'classes were read');
  return {
    for (final name in [
      ...classes,
      for (final r in UnscheduledReason.values) r.name,
    ])
      _rowName[name] ?? name,
  };
}

/// Warnings the app raises itself: row -> its on-screen title.
const _appRows = {
  'planNeedsAttention': PlanCopy.attentionTitle,
  'notificationsOff': ReminderCopy.offTitle,
  'backupReminder': BackupCopy.nudgeTitle,
};

void main() {
  test('every scheduler warning and unscheduled reason has a row in §8', () {
    expect(_rows().keys, containsAll(_schedulerTypes()));
  });

  test('every row of §8 exists in code', () {
    expect(
      _rows().keys.toSet().difference(_schedulerTypes()),
      _appRows.keys.toSet(),
    );
    for (final MapEntry(key: row, value: title) in _appRows.entries) {
      expect(_rows()[row], '"$title"', reason: row);
    }
  });

  test('every pinned conflict kind is covered by a row', () {
    // Add a kind: say here which row shows it and with which words.
    const shownBy = {
      PinnedConflictKind.outsideAvailability: (
        'pinnedConflict',
        'Outside your study times',
      ),
      PinnedConflictKind.overlapsBusyTime: ('pinnedConflict', 'busy time'),
      PinnedConflictKind.overDailyLimit: ('pinnedConflict', 'limit'),
      PinnedConflictKind.afterDeadline: ('pinnedConflict', 'after deadline'),
      PinnedConflictKind.taskAlreadyComplete: (
        'taskAlreadyComplete',
        'Task already complete',
      ),
    };
    expect(shownBy.keys.toSet(), PinnedConflictKind.values.toSet());
    for (final MapEntry(key: kind, value: (row, words)) in shownBy.entries) {
      expect(_rows()[row], contains(words), reason: kind.name);
    }
  });

  test('every banner Today can show has a row in §8', () {
    const rowOf = {
      TodayBanner.planAttention: 'planNeedsAttention',
      TodayBanner.termOverload: 'termOverload',
      TodayBanner.overdue: 'overdue',
      TodayBanner.backupReminder: 'backupReminder',
    };
    expect(rowOf.keys.toSet(), TodayBanner.values.toSet());
    expect(_rows().keys, containsAll(rowOf.values));
  });
}
