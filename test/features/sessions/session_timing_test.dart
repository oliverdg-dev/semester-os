import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';
import 'package:semester_os/features/sessions/domain/session_timing.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/fake_zones.dart';

DateTime _utc(String iso) => DateTime.parse('${iso}Z');

StudySession _s({
  required DateTime start,
  int minutes = 60,
  SessionStatus status = SessionStatus.planned,
  DateTime? startedAt,
  DateTime? segment,
  int accumulated = 0,
  String id = 's',
}) => StudySession(
  id: id,
  taskId: 't',
  plannedStart: start,
  plannedEnd: start.add(Duration(minutes: minutes)),
  status: status,
  isPinned: false,
  isAdHoc: false,
  startedAt: startedAt,
  endedAt: null,
  segmentStartedAt: segment,
  accumulatedSeconds: accumulated,
  actualMinutes: null,
  createdAt: start,
  updatedAt: start,
);

int _ms(DateTime d) => d.millisecondsSinceEpoch;

void main() {
  final start = _utc('2026-10-14T10:00:00');

  StudySession active({int minutes = 60, int accumulated = 0}) => _s(
    start: start,
    minutes: minutes,
    status: SessionStatus.active,
    startedAt: start,
    segment: start,
    accumulated: accumulated,
  );

  group('elapsed model', () {
    test('accumulated plus the running segment', () {
      final s = active(accumulated: 90);
      expect(
        elapsedSeconds(s, _ms(start.add(const Duration(minutes: 5)))),
        390,
      );
    });

    test('a paused or planned session has no running segment', () {
      final paused = _s(
        start: start,
        status: SessionStatus.paused,
        startedAt: start,
        accumulated: 77,
      );
      expect(
        elapsedSeconds(paused, _ms(start.add(const Duration(days: 1)))),
        77,
      );
      expect(elapsedSeconds(_s(start: start), _ms(start)), 0);
    });

    test('clock moved back 10 minutes: never negative, resumes counting', () {
      final s = active(accumulated: 120);
      final back = _ms(start.subtract(const Duration(minutes: 10)));
      expect(elapsedSeconds(s, back), 120, reason: 'clamped to the saved part');
      expect(segmentSeconds(s, back), 0);
      // Once the clock passes the segment start again, time counts again.
      expect(
        elapsedSeconds(s, _ms(start.add(const Duration(minutes: 10)))),
        120 + 600,
      );
    });

    test('a segment that spans local midnight counts real seconds', () {
      // 23:30 local on the 14th (Manila) to 00:30 on the 15th.
      final z = manila();
      final begin = _utc('2026-10-14T15:30:00'); // 23:30 Manila
      final s = _s(
        start: begin,
        status: SessionStatus.active,
        startedAt: begin,
        segment: begin,
      );
      final after = begin.add(const Duration(hours: 1));
      expect(
        z.fromInstant(_ms(begin)).date.toIso(),
        isNot(z.fromInstant(_ms(after)).date.toIso()),
        reason: 'the segment really crosses midnight',
      );
      expect(elapsedSeconds(s, _ms(after)), 3600);
    });

    test('a daylight-saving day counts real elapsed time, not wall time', () {
      // New York spring forward 2026-03-08: 01:30 EST to 03:30 EDT is 1 hour.
      final ny = newYork();
      final begin = _utc('2026-03-08T06:30:00'); // 01:30 EST
      final later = DateTime.utc(2026, 3, 8, 7, 30); // 03:30 EDT
      final s = _s(
        start: begin,
        status: SessionStatus.active,
        startedAt: begin,
        segment: begin,
      );
      expect(ny.fromInstant(_ms(later)).minuteOfDay, 3 * 60 + 30);
      expect(elapsedSeconds(s, _ms(later)), 3600);

      // Fall back 2026-11-01: 00:30 EDT to 01:30 EST is 2 real hours.
      final fall = DateTime.utc(2026, 11, 1, 4, 30); // 00:30 EDT
      final f = _s(
        start: fall,
        status: SessionStatus.active,
        startedAt: fall,
        segment: fall,
      );
      final end = DateTime.utc(2026, 11, 1, 6, 30); // 01:30 EST
      expect(ny.fromInstant(_ms(end)).minuteOfDay, 60 + 30);
      expect(elapsedSeconds(f, _ms(end)), 7200);
    });

    test('20 pause/resume cycles with zero drift', () {
      // Run 7 min 13 s, pause 2 min 41 s, twenty times, through the state
      // machine and nothing else. The stored seconds must be exact.
      var session = _s(start: start);
      var now = start;
      session = _apply(session, SessionCommand.start, now);
      var expected = 0;
      for (var i = 0; i < 20; i++) {
        now = now.add(const Duration(minutes: 7, seconds: 13));
        session = _apply(session, SessionCommand.pause, now);
        expected += 7 * 60 + 13;
        expect(session.accumulatedSeconds, expected, reason: 'cycle $i');
        now = now.add(const Duration(minutes: 2, seconds: 41));
        session = _apply(session, SessionCommand.resume, now);
        expect(
          elapsedSeconds(session, _ms(now)),
          expected,
          reason: 'pausing and resuming adds nothing (cycle $i)',
        );
      }
      now = now.add(const Duration(minutes: 7, seconds: 13));
      expected += 7 * 60 + 13;
      expect(elapsedSeconds(session, _ms(now)), expected);
      expect(expected, 21 * (7 * 60 + 13));
    });
  });

  group('long-running guard', () {
    // Planned 60 min: the guard asks when the running segment is longer than
    // 60 + 60 minutes.
    test('+59 minutes is fine, +60 is fine, +61 asks', () {
      final s = active();
      LongRunningGuard? at(int min, [int sec = 0]) => longRunningGuard(
        s,
        _ms(start.add(Duration(minutes: min, seconds: sec))),
      );
      expect(at(60 + 59), isNull);
      expect(at(60 + 60), isNull, reason: 'strictly longer than +60');
      expect(at(60 + 60, 1), isNotNull);
      final guard = at(60 + 61)!;
      expect(guard.plannedMinutes, 60);
      expect(guard.prefillMinutes, 60, reason: 'prefilled with the plan');
      expect(guard.segmentSeconds, (60 + 61) * 60);
    });

    test('follows the planned duration of the session', () {
      final s = active(minutes: 30);
      expect(
        longRunningGuard(s, _ms(start.add(const Duration(minutes: 89)))),
        isNull,
      );
      expect(
        longRunningGuard(s, _ms(start.add(const Duration(minutes: 91)))),
        isNotNull,
      );
    });

    test('only the running segment counts, earlier segments do not', () {
      // 5 hours already saved, a fresh 10 minute segment: nothing to confirm.
      final s = _s(
        start: start,
        status: SessionStatus.active,
        startedAt: start,
        segment: start.add(const Duration(hours: 5)),
        accumulated: 5 * 3600,
      );
      expect(
        longRunningGuard(
          s,
          _ms(start.add(const Duration(hours: 5, minutes: 10))),
        ),
        isNull,
      );
    });

    test('paused, planned and finished sessions never trigger it', () {
      final paused = _s(
        start: start,
        status: SessionStatus.paused,
        startedAt: start,
        accumulated: 10 * 3600,
      );
      expect(
        longRunningGuard(paused, _ms(start.add(const Duration(days: 2)))),
        isNull,
      );
      expect(
        longRunningGuard(
          _s(start: start),
          _ms(start.add(const Duration(days: 2))),
        ),
        isNull,
      );
    });

    test('a clock moved back never triggers it', () {
      expect(
        longRunningGuard(
          active(),
          _ms(start.subtract(const Duration(hours: 9))),
        ),
        isNull,
      );
    });
  });

  group('missed is derived from the clock', () {
    final planned = _s(start: start); // 10:00-11:00
    final end = _ms(start.add(const Duration(hours: 1)));
    const minute = 60 * 1000;

    test('one minute before the end it is not missed', () {
      expect(isMissed(planned, end - minute), isFalse);
    });

    test('at the end it is not missed yet, one minute later it is', () {
      expect(isMissed(planned, end), isFalse);
      expect(isMissed(planned, end + 1), isTrue);
      expect(isMissed(planned, end + minute), isTrue);
    });

    test('±1 minute: only sessions whose end passed show', () {
      final sessions = [
        _s(start: start, id: 'a'), // ends 11:00
        _s(start: start.add(const Duration(minutes: 1)), id: 'b'), // 11:01
      ];
      expect(missedSessions(sessions, end - minute), isEmpty);
      expect(missedSessions(sessions, end + minute).map((s) => s.id), ['a']);
      expect(missedSessions(sessions, end + 2 * minute).map((s) => s.id), [
        'a',
        'b',
      ]);
    });

    test('only planned sessions can be missed', () {
      final late = end + 5 * minute;
      for (final status in [
        SessionStatus.active,
        SessionStatus.paused,
        SessionStatus.completed,
        SessionStatus.skipped,
      ]) {
        expect(
          isMissed(
            _s(
              start: start,
              status: status,
              startedAt: start,
              segment: status == SessionStatus.active ? start : null,
            ),
            late,
          ),
          isFalse,
          reason: status.name,
        );
      }
    });

    test('a parked session (studied in part) is not missed', () {
      final parked = _s(start: start, startedAt: start, accumulated: 600);
      expect(isMissed(parked, end + 60 * minute), isFalse);
    });

    test('moving the clock back un-misses it (nothing was stored)', () {
      expect(isMissed(planned, end + minute), isTrue);
      expect(isMissed(planned, end - minute), isFalse);
    });

    test('nextMissedAt is the earliest end still ahead', () {
      final sessions = [
        _s(start: start, id: 'a'), // ends 11:00
        _s(start: start.add(const Duration(hours: 3)), id: 'b'), // 14:00
        _s(
          start: start,
          id: 'c',
          status: SessionStatus.completed,
          startedAt: start,
        ),
      ];
      expect(nextMissedAtUtcMs(sessions, end - minute), end);
      expect(
        nextMissedAtUtcMs(sessions, end + minute),
        _ms(start.add(const Duration(hours: 4))),
      );
      expect(nextMissedAtUtcMs(sessions, end + 5 * 60 * minute), isNull);
    });
  });
}

StudySession _apply(StudySession s, SessionCommand c, DateTime now) {
  final p = SessionStateMachine.apply(s, c, now: now);
  return StudySession(
    id: s.id,
    taskId: s.taskId,
    plannedStart: s.plannedStart,
    plannedEnd: s.plannedEnd,
    status: p.status,
    isPinned: p.isPinned ?? s.isPinned,
    isAdHoc: s.isAdHoc,
    startedAt: p.startedAt,
    endedAt: p.endedAt,
    segmentStartedAt: p.segmentStartedAt,
    accumulatedSeconds: p.accumulatedSeconds,
    actualMinutes: p.actualMinutes,
    createdAt: s.createdAt,
    updatedAt: now,
  );
}
