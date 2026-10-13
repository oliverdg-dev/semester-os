import 'dart:math';

import 'package:semester_scheduler/semester_scheduler.dart';

import 'fixtures.dart';

/// A deterministic, realistic term: 200 incomplete tasks spread over 16 weeks
/// starting Monday 2026-10-12, weekday study windows in the morning, afternoon
/// and evening, shorter weekend windows, one-off busy times, and a history of
/// completed, pinned and already-planned sessions.
///
/// [horizonDays] sets an explicit horizon of that many days; null uses the
/// default (capped at 8 weeks).
SchedulerInput benchmarkInput({int? horizonDays}) {
  final rng = Random(2026);
  final start = date(2026, 10, 12);
  final zone = sendableManila;
  final now = zone.toInstant(CivilDateTime(start, 8 * 60));
  const termDays = 16 * 7;

  final tasks = <PlanTask>[];
  for (var i = 0; i < 200; i++) {
    final type = switch (rng.nextInt(10)) {
      0 => TaskType.exam,
      1 || 2 => TaskType.project,
      3 => TaskType.quiz,
      4 || 5 || 6 => TaskType.assignment,
      7 || 8 => TaskType.reading,
      _ => TaskType.other,
    };
    final effort = switch (type) {
      TaskType.exam => 180 + rng.nextInt(7) * 30,
      TaskType.project => 240 + rng.nextInt(9) * 30,
      TaskType.reading => 30 + rng.nextInt(4) * 15,
      _ => 45 + rng.nextInt(8) * 15,
    };
    tasks.add(
      PlanTask(
        key: 'task-${i.toString().padLeft(3, '0')}',
        type: type,
        priority: TaskPriority.values[rng.nextInt(3)],
        gradeWeightPct: rng.nextInt(3) == 0 ? 5 + rng.nextInt(30) : null,
        deadline: CivilDateTime(
          start.addDays(rng.nextInt(termDays)),
          [9 * 60, 12 * 60, 17 * 60, 23 * 60 + 59][rng.nextInt(4)],
        ),
        remainingEffortMinutes: effort,
        createdAtUtcMs: now - rng.nextInt(30 * 24) * 3600 * 1000,
      ),
    );
  }

  final availability = [
    for (var day = 1; day <= 5; day++) ...[
      AvailabilityWindow(
        dayOfWeek: day,
        startMinute: 9 * 60,
        endMinute: 12 * 60,
      ),
      AvailabilityWindow(
        dayOfWeek: day,
        startMinute: 14 * 60,
        endMinute: 18 * 60,
      ),
      AvailabilityWindow(
        dayOfWeek: day,
        startMinute: 19 * 60,
        endMinute: 21 * 60,
      ),
    ],
    for (final day in [6, 7])
      AvailabilityWindow(
        dayOfWeek: day,
        startMinute: 10 * 60,
        endMinute: 14 * 60,
      ),
  ];

  final exceptions = [
    for (var i = 0; i < 25; i++)
      AvailabilityException(
        date: start.addDays(rng.nextInt(termDays)),
        startMinute: (9 + rng.nextInt(8)) * 60,
        endMinute: (18 + rng.nextInt(4)) * 60,
      ),
  ];

  final sessions = <ExistingSession>[];
  var n = 0;
  int at(int dayOffset, int hour) =>
      zone.toInstant(CivilDateTime(start.addDays(dayOffset), hour * 60));
  String taskKey() => tasks[rng.nextInt(tasks.length)].key;
  // Completed sessions from the last two weeks.
  for (var i = 0; i < 40; i++) {
    final s = at(-1 - rng.nextInt(14), 9 + rng.nextInt(10));
    sessions.add(
      ExistingSession(
        key: 's${n++}',
        taskKey: taskKey(),
        plannedStartUtcMs: s,
        plannedEndUtcMs: s + 3600000,
        status: SessionStatus.completed,
        startedAtUtcMs: s,
        endedAtUtcMs: s + 3300000,
      ),
    );
  }
  // Pinned sessions over the term.
  for (var i = 0; i < 25; i++) {
    final s = at(rng.nextInt(termDays), 9 + rng.nextInt(10));
    sessions.add(
      ExistingSession(
        key: 's${n++}',
        taskKey: taskKey(),
        plannedStartUtcMs: s,
        plannedEndUtcMs: s + 3600000,
        status: SessionStatus.planned,
        isPinned: true,
      ),
    );
  }
  // Unpinned sessions from an earlier plan.
  for (var i = 0; i < 80; i++) {
    final s = at(rng.nextInt(termDays), 9 + rng.nextInt(10));
    sessions.add(
      ExistingSession(
        key: 's${n++}',
        taskKey: taskKey(),
        plannedStartUtcMs: s,
        plannedEndUtcMs: s + 3600000,
        status: SessionStatus.planned,
      ),
    );
  }

  return SchedulerInput(
    nowUtcMs: now,
    zone: zone,
    tasks: tasks,
    sessions: sessions,
    availability: availability,
    exceptions: exceptions,
    settings: SchedulerSettings(
      preferredSessionMinutes: 60,
      breakMinutes: 10,
      dailyLimitMinutes: 360,
      examRevisionDays: 7,
    ),
    horizonStart: horizonDays == null ? null : start,
    horizonEnd: horizonDays == null ? null : start.addDays(horizonDays - 1),
  );
}
