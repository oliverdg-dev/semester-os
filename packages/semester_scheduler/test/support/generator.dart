import 'dart:math';

import 'package:semester_scheduler/semester_scheduler.dart';

import 'fixtures.dart';

/// A reproducible random scenario for the property sweep. Every field is
/// drawn from [seed] only, so a failing seed can be replayed.
///
/// The scenarios deliberately include awkward cases: overdue tasks, deadlines
/// at 00:00 and 23:59, windows that touch or end at midnight, exceptions,
/// pinned sessions that conflict, ad-hoc and completed sessions, unknown task
/// keys, tiny and huge efforts, and the days around DST changes.
SchedulerInput randomInput(int seed) {
  final rng = Random(seed);
  T pick<T>(List<T> items) => items[rng.nextInt(items.length)];

  // Zone and a "now" that is often close to a DST change.
  final zoneName = pick(['Asia/Manila', 'America/New_York', 'Europe/London']);
  final ZoneConverter zone = zoneName == 'Asia/Manila'
      ? sendableManila
      : tzZone(zoneName);
  final base = switch (zoneName) {
    'America/New_York' => pick([date(2026, 3, 5), date(2026, 10, 29)]),
    'Europe/London' => pick([date(2026, 3, 26), date(2026, 10, 22)]),
    _ => date(2026, 10, 12).addDays(rng.nextInt(10)),
  };
  final nowMs =
      zone.toInstant(CivilDateTime(base, 0)) +
      rng.nextInt(4 * 24 * 60) * 60000 +
      rng.nextInt(60) * 1000;
  final today = zone.fromInstant(nowMs).date;

  final tasks = <PlanTask>[];
  final taskCount = rng.nextInt(9);
  for (var i = 0; i < taskCount; i++) {
    final minute = pick([0, 1439, 600, 1020, rng.nextInt(1440)]);
    tasks.add(
      PlanTask(
        key: 't$i',
        type: pick(TaskType.values),
        priority: pick(TaskPriority.values),
        gradeWeightPct: pick([null, null, 0, 10, 40, 100]),
        deadline: CivilDateTime(today.addDays(rng.nextInt(34) - 3), minute),
        remainingEffortMinutes: pick([
          0,
          5,
          10,
          14,
          15,
          20,
          45,
          60,
          70,
          90,
          125,
          300,
          600,
          1500,
        ]),
        createdAtUtcMs: rng.nextInt(5) * 1000,
      ),
    );
  }

  final availability = <AvailabilityWindow>[];
  for (var day = 1; day <= 7; day++) {
    final windows = pick([0, 1, 1, 1, 2]);
    var cursor = rng.nextInt(12 * 12) * 5;
    for (var w = 0; w < windows; w++) {
      final start = cursor;
      final length = pick([20, 30, 55, 60, 120, 240, 480, 900]);
      final end = min(start + length, 1440);
      if (end <= start) break;
      availability.add(
        AvailabilityWindow(
          dayOfWeek: day,
          startMinute: start,
          endMinute: end,
          enabled: rng.nextInt(12) != 0,
        ),
      );
      // The next window touches, nearly touches or is further away.
      cursor = end + pick([0, 0, 3, 5, 10, 60]);
      if (cursor >= 1440) break;
    }
  }

  final exceptions = <AvailabilityException>[];
  for (var i = rng.nextInt(5); i > 0; i--) {
    final start = rng.nextInt(1380);
    exceptions.add(
      AvailabilityException(
        date: today.addDays(rng.nextInt(10)),
        startMinute: start,
        endMinute: min(start + pick([15, 60, 180, 600]), 1440),
      ),
    );
  }

  final sessions = <ExistingSession>[];
  var live = false;
  for (var i = rng.nextInt(11); i > 0; i--) {
    final taskKey = tasks.isEmpty || rng.nextInt(8) == 0
        ? 'gone'
        : pick(tasks).key;
    final start = nowMs + (rng.nextInt(5 * 24 * 12) - 24 * 12) * 5 * 60000;
    final minutes = pick([0, 15, 30, 60, 90, 120]);
    final end = start + minutes * 60000;
    // 7 is set aside, 8 running or paused (one at most).
    var kind = rng.nextInt(9);
    if (kind == 8 && live) kind = 7;
    live = live || kind == 8;
    final running = kind == 8 && rng.nextBool();
    final begun = kind == 7 || kind == 8;
    final completed = kind == 3;
    final real = completed && rng.nextBool();
    sessions.add(
      ExistingSession(
        key: 's$i',
        taskKey: taskKey,
        plannedStartUtcMs: start,
        plannedEndUtcMs: end,
        status: switch (kind) {
          3 => SessionStatus.completed,
          4 => SessionStatus.skipped,
          8 => running ? SessionStatus.active : SessionStatus.paused,
          _ => SessionStatus.planned,
        },
        isPinned: kind == 0 || kind == 1 || kind == 5 || kind == 7,
        isAdHoc: kind == 2 || kind == 5,
        startedAtUtcMs: real
            ? start + 5 * 60000
            : begun
            ? start
            : null,
        endedAtUtcMs: real ? end + 5 * 60000 : null,
        accumulatedSeconds: begun ? pick([0, 30, 600, 3600, 9000]) : 0,
        segmentStartedAtUtcMs: running ? nowMs - rng.nextInt(90) * 60000 : null,
        studiedMinutes: kind == 4 ? pick([null, 0, 25, 90]) : null,
      ),
    );
  }

  final explicitHorizon = rng.nextInt(4) == 0;
  return SchedulerInput(
    nowUtcMs: nowMs,
    zone: zone,
    tasks: tasks,
    sessions: sessions,
    availability: availability,
    exceptions: exceptions,
    settings: SchedulerSettings(
      preferredSessionMinutes: pick([15, 25, 45, 60, 90, 120]),
      breakMinutes: pick([0, 5, 10, 15, 20]),
      dailyLimitMinutes: pick([60, 120, 180, 240, 480]),
      examRevisionDays: pick([0, 1, 3, 7, 14]),
    ),
    config: SchedulerConfig(maxSessionsPerTaskPerDay: pick([1, 2, 2, 3])),
    horizonStart: explicitHorizon && rng.nextBool()
        ? today.addDays(rng.nextInt(3))
        : null,
    horizonEnd: explicitHorizon ? today.addDays(3 + rng.nextInt(10)) : null,
  );
}

/// [input] with every list reordered by [seed], for order-independence tests.
SchedulerInput shuffled(SchedulerInput input, int seed) {
  final rng = Random(seed);
  List<T> mix<T>(List<T> items) => [...items]..shuffle(rng);
  return SchedulerInput(
    nowUtcMs: input.nowUtcMs,
    zone: input.zone,
    tasks: mix(input.tasks),
    sessions: mix(input.sessions),
    availability: mix(input.availability),
    exceptions: mix(input.exceptions),
    settings: input.settings,
    config: input.config,
    horizonStart: input.horizonStart,
    horizonEnd: input.horizonEnd,
  );
}
