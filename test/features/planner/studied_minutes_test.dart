import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/planner/application/scheduler_input_builder.dart';
import 'package:semester_os/features/planner/domain/plan_days.dart';
import 'package:semester_os/features/planner/domain/plan_snapshot.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/sessions/application/session_placement.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;
import 'package:semester_scheduler/src/busy.dart';

import '../../support/domain_builders.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';

// The daily limit counts what was studied, not how long a session stayed open.

/// The engine's counted minutes per day for [sessions], as the app feeds them.
Map<String, int> _engine(List<StudySession> sessions, ZoneConverter zone) {
  final input = buildSchedulerInput(
    PlanSnapshot(
      dataVersion: 0,
      tasks: const [],
      sessions: sessions,
      windows: const [],
      busyTimes: const [],
      settings: SchedulingSettings.standard,
    ),
    nowUtcMs: DateTime.utc(2029).millisecondsSinceEpoch,
    zone: sched.OffsetZoneConverter((zone as OffsetZoneConverter).offsetAt),
    config: const sched.SchedulerConfig(),
  );
  final busy = collectBusyTime(
    sessions: input.sessions,
    nowUtcMs: input.nowUtcMs,
    horizonStart: sched.CivilDate(2029, 1, 1),
    horizonEnd: sched.CivilDate(2029, 2, 1),
    zone: input.zone,
  );
  return {
    for (final e in busy.countedMinutes.entries)
      if (e.value > 0)
        CivilDate(e.key.year, e.key.month, e.key.day).toString(): e.value,
  };
}

/// The same, from the Plan's rule.
Map<String, int> _plan(
  List<StudySession> sessions,
  ZoneConverter zone,
  CivilDate from,
  int days,
) => {
  for (final d in daysFrom(from, days))
    if (dayLoadMinutes(sessions, d, zone, nowUtcMs: 0) > 0)
      d.toString(): dayLoadMinutes(sessions, d, zone, nowUtcMs: 0),
};

void main() {
  test('the session left open overnight: the evening is planned', () async {
    final h = PlanHarness(now: '2026-12-01 00:00');
    await h.addDailyWindow(18 * 60, 21 * 60);
    final t = await h.addTask('Essay', estimate: 110, date: '2026-12-23');
    final s = await h.addSession(t.id, '2026-12-22', 19, 54);

    h.setLocalNow('2026-12-22', 19, 54);
    await h.sessions.start(s.id);
    h.setLocalNow('2026-12-23', 17, 54);
    await h.sessions.complete(s.id, actualMinutes: 50);
    final proposal = await h.service.generate();

    expect(proposal.result.warnings.whereType<sched.OverloadedDay>(), isEmpty);
    expect(
      [for (final p in proposal.sessions) (p.startUtcMs, p.endUtcMs)],
      // 17:54 end plus the 10 minute break; 110 - 50 studied = 60.
      [(h.ms('2026-12-23', 18, 4), h.ms('2026-12-23', 19, 4))],
    );
    final all = await h.sessions.listAll();
    final wed = CivilDate.parse('2026-12-23');
    expect(dayLoadMinutes(all, wed, h.zone, nowUtcMs: 0), 0);
    expect(dayLoadMinutes(all, wed.addDays(-1), h.zone, nowUtcMs: 0), 50);
  });

  test('the builder passes the recorded minutes on, null included', () {
    final zone = manila();
    final start = DateTime.utc(2026, 10, 12, 2);
    StudySession done(String id, int? actual) => domainSession(
      id,
      start: start,
      end: start.add(const Duration(hours: 1)),
      status: SessionStatus.completed,
      actual: actual,
    );
    expect(_engine([done('a', 25)], zone), {'2026-10-12': 25});
    expect(_engine([done('a', 0)], zone), isEmpty);
    expect(_engine([done('a', null)], zone), {'2026-10-12': 60});
  });

  test('an end before the start (clock moved back) counts the same', () {
    final zone = manila();
    final start = DateTime.utc(2026, 10, 12, 2);
    final s = domainSession(
      'a',
      start: start,
      end: start.add(const Duration(hours: 1)),
      status: SessionStatus.completed,
      startedAt: start,
      endedAt: start.subtract(const Duration(hours: 5)),
      actual: 30,
    );
    final day = CivilDate.parse('2026-10-12');
    expect(_engine([s], zone), {'2026-10-12': 30});
    expect(dayLoadMinutes([s], day, zone, nowUtcMs: 0), 30);
    expect(dayLoadMinutes([s], day.addDays(-1), zone, nowUtcMs: 0), 0);
  });

  test('the Plan keeps minutes before midnight when it ended before it', () {
    final zone = manila();
    final start = DateTime.utc(2026, 10, 12, 15, 30); // 23:30 Manila
    final s = domainSession(
      'a',
      start: start,
      end: start.add(const Duration(hours: 1)),
      status: SessionStatus.completed,
      startedAt: start,
      endedAt: start.add(const Duration(minutes: 20)),
      actual: 120,
    );
    final from = CivilDate.parse('2026-10-11');
    expect(_plan([s], zone, from, 4), {'2026-10-12': 120});
    expect(_engine([s], zone), {'2026-10-12': 120});
  });

  // Manila 23:30 is 15:30 UTC, 23:00 is 15:00 UTC.
  for (final (name, from, planned, to, actual, expected) in [
    (
      'ended exactly at midnight stays on the first day',
      DateTime.utc(2026, 10, 12, 15, 30),
      60,
      DateTime.utc(2026, 10, 12, 16),
      45,
      {'2026-10-12': 45},
    ),
    (
      'overrun past a block that ends before midnight stays on its day',
      DateTime.utc(2026, 10, 12, 15),
      30,
      DateTime.utc(2026, 10, 12, 18), // 02:00 on the 13th
      180,
      {'2026-10-12': 180},
    ),
  ]) {
    test(name, () {
      final s = domainSession(
        'a',
        start: from,
        end: from.add(Duration(minutes: planned)),
        status: SessionStatus.completed,
        startedAt: from,
        endedAt: to,
        actual: actual,
      );
      final first = CivilDate.parse('2026-10-11');
      expect(_plan([s], manila(), first, 4), expected);
      expect(_engine([s], manila()), expected);
    });
  }

  for (final (name, zone, around) in [
    ('Manila', manila(), DateTime.utc(2026, 10, 12)),
    ('New York, spring forward', newYork(), DateTime.utc(2027, 3, 14)),
    ('New York, fall back', newYork(), DateTime.utc(2026, 11)),
    ('London, spring forward', london(), DateTime.utc(2027, 3, 28)),
    ('Sydney, fall back', sydney(), DateTime.utc(2027, 4, 4)),
  ]) {
    test('the engine counts what the Plan shows, per day ($name)', () {
      final random = Random(7);
      var splits = 0;
      for (var i = 0; i < 1500; i++) {
        final sessions = [
          for (var n = 0; n < 1 + random.nextInt(3); n++)
            _randomCompleted('s$n', around, random),
        ];
        final from = CivilDate.parse(
          around.subtract(const Duration(days: 5)).toString().substring(0, 10),
        );
        final plan = _plan(sessions, zone, from, 15);
        expect(
          _engine(sessions, zone),
          plan,
          reason: [
            for (final s in sessions)
              '${s.plannedStart} +${s.plannedMinutes} ${s.startedAt} '
                  '${s.endedAt} ${s.actualMinutes}',
          ].join('\n'),
        );
        if (plan.length > 1) splits++;
      }
      expect(splits, greaterThan(200), reason: 'days are really split');
    });
  }

  group('a time edit warns by the studied total', () {
    final zone = manila();
    DateTime at(int day, int hour, [int minute = 0]) =>
        DateTime.utc(2026, 12, day, hour - 8, minute);

    PlacementCheck check(int? studied, int limit, {int day = 23}) {
      final done = domainSession(
        'done',
        start: at(22, 19, 54),
        end: at(22, 20, 54),
        status: SessionStatus.completed,
        startedAt: day == 23 ? at(22, 19, 54) : at(23, 8),
        endedAt: day == 23 ? at(23, 17, 54) : at(23, 10, 20),
        actual: studied,
      );
      final mover = domainSession('mover', start: at(24, 9), end: at(24, 10));
      return checkPlacement(
        nowUtcMs: 0,
        session: mover,
        startUtcMs: at(23, 18, 30).millisecondsSinceEpoch,
        endUtcMs: at(23, 19, 30).millisecondsSinceEpoch,
        others: [done],
        windows: const [],
        busyTimes: const [],
        dailyLimitMinutes: limit,
        zone: zone,
      );
    }

    test('left open overnight: nothing on the next day', () {
      final result = check(50, 60);
      expect(result.worstDayMinutes, 60);
      expect(result.overDailyLimit, isFalse);
    });

    test('paused: exactly at the limit is not over, one less is', () {
      // 08:00 to 10:20 on the 23rd, 50 studied, plus the new 60.
      expect(check(50, 110, day: 0).worstDayMinutes, 110);
      expect(check(50, 110, day: 0).overDailyLimit, isFalse);
      expect(check(50, 109, day: 0).overDailyLimit, isTrue);
    });

    test('0 counts nothing and null counts the planned length', () {
      expect(check(0, 240, day: 0).worstDayMinutes, 60);
      expect(check(null, 240, day: 0).worstDayMinutes, 120);
    });

    test('the slot stays taken even when nothing was studied', () {
      final done = domainSession(
        'done',
        start: at(23, 8),
        end: at(23, 9),
        status: SessionStatus.completed,
        startedAt: at(23, 8),
        endedAt: at(23, 10),
        actual: 0,
      );
      final result = checkPlacement(
        nowUtcMs: 0,
        session: domainSession('mover', start: at(24, 9), end: at(24, 10)),
        startUtcMs: at(23, 9, 30).millisecondsSinceEpoch,
        endUtcMs: at(23, 10, 30).millisecondsSinceEpoch,
        others: [done],
        windows: const [],
        busyTimes: const [],
        dailyLimitMinutes: 240,
        zone: zone,
      );
      expect(result.overlapping?.id, 'done');
      expect(result.worstDayMinutes, 60);
    });
  });
}

/// A completed session near [around]: any planned length, paused or left open,
/// with or without real times and recorded minutes.
StudySession _randomCompleted(String id, DateTime around, Random random) {
  final planned = around.add(
    Duration(seconds: random.nextInt(3 * 86400) - 86400 * 3 ~/ 2),
  );
  final length = random.nextInt(4) == 0 ? 1800 : 1 + random.nextInt(240);
  final started = random.nextInt(5) == 0
      ? null
      : planned.add(Duration(seconds: random.nextInt(7200) - 3600));
  final ended = started == null || random.nextInt(8) == 0
      ? null
      : started.add(
          Duration(
            seconds: random.nextInt(10) == 0
                ? -random.nextInt(3600)
                : random.nextInt(random.nextBool() ? 7200 : 3 * 86400),
          ),
        );
  return domainSession(
    id,
    start: planned,
    end: planned.add(Duration(minutes: length)),
    status: SessionStatus.completed,
    startedAt: started,
    endedAt: ended,
    actual: random.nextInt(6) == 0 ? null : random.nextInt(1441),
  );
}
