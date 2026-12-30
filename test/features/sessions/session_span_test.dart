import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/planner/domain/plan_days.dart';
import 'package:semester_os/features/planner/domain/upcoming_agenda.dart';
import 'package:semester_os/features/sessions/domain/session_day.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/fake_zones.dart';

/// UX_FLOWS "Clock times of a session": [sessionSpan] is the one definition.
void main() {
  DateTime at(ZoneConverter zone, String date, int hour, [int minute = 0]) =>
      DateTime.fromMillisecondsSinceEpoch(
        zone.toInstant(
          CivilDateTime(CivilDate.parse(date), hour * 60 + minute),
        ),
        isUtc: true,
      );

  StudySession session(
    String id,
    DateTime planned, {
    int minutes = 50,
    DateTime? started,
    SessionStatus status = SessionStatus.planned,
  }) => StudySession(
    id: id,
    taskId: 't',
    plannedStart: planned,
    plannedEnd: planned.add(Duration(minutes: minutes)),
    status: status,
    isPinned: false,
    isAdHoc: false,
    startedAt: started,
    endedAt: null,
    segmentStartedAt: null,
    accumulatedSeconds: 0,
    actualMinutes: null,
    createdAt: planned,
    updatedAt: planned,
  );

  String clock(ZoneConverter zone, DateTime t) {
    final c = zone.fromInstant(t.millisecondsSinceEpoch);
    return '${c.date} ${c.hour}:${c.minute.toString().padLeft(2, '0')}';
  }

  (String, String) span(ZoneConverter zone, StudySession s) =>
      (clock(zone, sessionSpan(s).start), clock(zone, sessionSpan(s).end));

  final z = manila();

  test('never started: as planned', () {
    expect(span(z, session('a', at(z, '2026-10-14', 18))), (
      '2026-10-14 18:00',
      '2026-10-14 18:50',
    ));
  });

  for (final (name, status) in [
    ('active', SessionStatus.active),
    ('paused', SessionStatus.paused),
    ('parked', SessionStatus.planned),
    ('completed', SessionStatus.completed),
    ('skipped after studying some', SessionStatus.skipped),
  ]) {
    test('$name, started early on another day: when it began, planned '
        'length', () {
      final s = session(
        'a',
        at(z, '2026-10-14', 18),
        started: at(z, '2026-10-13', 19, 54),
        status: status,
      );
      expect(span(z, s), ('2026-10-13 19:54', '2026-10-13 20:44'));
      expect(sessionDay(s, z), CivilDate.parse('2026-10-13'));
    });
  }

  test('started late the same day', () {
    final s = session(
      'a',
      at(z, '2026-10-13', 18),
      started: at(z, '2026-10-13', 21, 30),
    );
    expect(span(z, s), ('2026-10-13 21:30', '2026-10-13 22:20'));
  });

  test('across midnight it stays with the day it began', () {
    final s = session(
      'a',
      at(z, '2026-10-14', 18),
      started: at(z, '2026-10-13', 23, 40),
    );
    expect(span(z, s), ('2026-10-13 23:40', '2026-10-14 0:30'));
    expect(sessionDay(s, z), CivilDate.parse('2026-10-13'));
    expect(daySlices([s], CivilDate.parse('2026-10-14'), z).single.minutes, 30);
  });

  test('a DST day: the planned length is real time, not wall time', () {
    // New York, 1 Nov 2026: 01:30 EDT plus 90 minutes is 02:00 EST.
    final ny = newYork();
    final s = session(
      'a',
      at(ny, '2026-11-02', 18),
      minutes: 90,
      started: DateTime.utc(2026, 11, 1, 5, 30),
      status: SessionStatus.active,
    );
    expect(span(ny, s), ('2026-11-01 1:30', '2026-11-01 2:00'));
  });

  test('a day and the upcoming agenda order by when sessions sit', () {
    final begunEarly = session(
      'begun',
      at(z, '2026-10-14', 18),
      started: at(z, '2026-10-13', 19, 54),
      status: SessionStatus.active,
    );
    final later = session('later', at(z, '2026-10-13', 19, 55));
    final tomorrow = session('tomorrow', at(z, '2026-10-14', 9));
    final all = [tomorrow, later, begunEarly];
    final today = CivilDate.parse('2026-10-13');
    expect(
      [for (final s in sessionsOnDay(all, today, z)) s.id],
      ['begun', 'later'],
    );
    final agenda = upcomingAgenda(
      all,
      nowUtcMs: at(z, '2026-10-13', 20).millisecondsSinceEpoch,
      zone: z,
    );
    expect(
      [
        for (final d in agenda)
          ('${d.date}', [for (final s in d.sessions) s.id]),
      ].toString(),
      '[(2026-10-13, [begun, later]), (2026-10-14, [tomorrow])]',
    );
  });
}
