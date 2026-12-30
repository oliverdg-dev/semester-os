import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';
import 'package:semester_os/features/sessions/domain/session_timing.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

final _t0 = DateTime.utc(2026, 10, 14, 10);

DateTime _at(int minutes, [int seconds = 0]) =>
    _t0.add(Duration(minutes: minutes, seconds: seconds));

/// A session planned for 10:00-11:00 UTC, in any stored state.
StudySession _session({
  SessionStatus status = SessionStatus.planned,
  DateTime? startedAt,
  DateTime? segment,
  int accumulated = 0,
  DateTime? endedAt,
  int? actual,
  bool pinned = false,
}) => StudySession(
  id: 's1',
  taskId: 't1',
  plannedStart: _t0,
  plannedEnd: _t0.add(const Duration(hours: 1)),
  status: status,
  isPinned: pinned,
  isAdHoc: false,
  startedAt: startedAt,
  endedAt: endedAt,
  segmentStartedAt: segment,
  accumulatedSeconds: accumulated,
  actualMinutes: actual,
  createdAt: _t0,
  updatedAt: _t0,
);

StudySession _active({int accumulated = 0, DateTime? segment}) => _session(
  status: SessionStatus.active,
  startedAt: _t0,
  segment: segment ?? _t0,
  accumulated: accumulated,
);

StudySession _paused({int accumulated = 600}) => _session(
  status: SessionStatus.paused,
  startedAt: _t0,
  accumulated: accumulated,
);

void main() {
  group('legal transitions write exactly the documented columns', () {
    test('planned -> start: active, startedAt and segmentStartedAt = now', () {
      final p = SessionStateMachine.apply(
        _session(),
        SessionCommand.start,
        now: _at(5),
      );
      expect(p.status, SessionStatus.active);
      expect(p.startedAt, _at(5));
      expect(p.segmentStartedAt, _at(5));
      expect(p.accumulatedSeconds, 0);
      expect(p.endedAt, isNull);
      expect(p.actualMinutes, isNull);
    });

    test('active -> pause: the segment is folded into accumulatedSeconds', () {
      final p = SessionStateMachine.apply(
        _active(accumulated: 120),
        SessionCommand.pause,
        now: _at(10, 30),
      );
      expect(p.status, SessionStatus.paused);
      expect(p.segmentStartedAt, isNull);
      expect(p.accumulatedSeconds, 120 + 10 * 60 + 30);
      expect(p.startedAt, _t0);
    });

    test('paused -> resume: a new segment starts now, seconds kept', () {
      final p = SessionStateMachine.apply(
        _paused(),
        SessionCommand.resume,
        now: _at(20),
      );
      expect(p.status, SessionStatus.active);
      expect(p.segmentStartedAt, _at(20));
      expect(p.accumulatedSeconds, 600);
      expect(p.startedAt, _t0, reason: 'startedAt is the first start');
    });

    test('active -> complete: endedAt = now, minutes default to elapsed', () {
      final p = SessionStateMachine.apply(
        _active(accumulated: 300),
        SessionCommand.complete,
        now: _at(25),
      );
      expect(p.status, SessionStatus.completed);
      expect(p.endedAt, _at(25));
      expect(p.segmentStartedAt, isNull);
      expect(p.accumulatedSeconds, 300 + 25 * 60);
      expect(p.actualMinutes, 30);
    });

    test('paused -> complete uses only the accumulated seconds', () {
      final p = SessionStateMachine.apply(
        _paused(accumulated: 1500),
        SessionCommand.complete,
        now: _at(180),
      );
      expect(p.accumulatedSeconds, 1500);
      expect(p.actualMinutes, 25);
    });

    test('complete with 0 and with a custom value keeps what was typed', () {
      final zero = SessionStateMachine.apply(
        _active(),
        SessionCommand.complete,
        now: _at(30),
        actualMinutes: 0,
      );
      expect(zero.actualMinutes, 0);
      final custom = SessionStateMachine.apply(
        _active(),
        SessionCommand.complete,
        now: _at(30),
        actualMinutes: 45,
      );
      expect(custom.actualMinutes, 45);
      expect(custom.accumulatedSeconds, 30 * 60, reason: 'real time is kept');
    });

    test('default minutes round to the nearest, halves up (89 s, 90 s)', () {
      int minutesAfter(int seconds) => SessionStateMachine.apply(
        _active(),
        SessionCommand.complete,
        now: _at(0, seconds),
      ).actualMinutes!;
      expect(minutesAfter(0), 0);
      expect(minutesAfter(29), 0);
      expect(minutesAfter(30), 1);
      expect(minutesAfter(89), 1);
      expect(minutesAfter(90), 2);
      expect(defaultActualMinutes(149), 2);
      expect(defaultActualMinutes(150), 3);
    });

    test('skip from planned: endedAt = now, minutes 0, never started', () {
      final p = SessionStateMachine.apply(
        _session(),
        SessionCommand.skip,
        now: _at(2),
      );
      expect(p.status, SessionStatus.skipped);
      expect(p.endedAt, _at(2));
      expect(p.startedAt, isNull);
      expect(p.actualMinutes, 0);
    });

    test('skip from active with "studied some" keeps real seconds', () {
      final p = SessionStateMachine.apply(
        _active(),
        SessionCommand.skip,
        now: _at(12),
        actualMinutes: 10,
      );
      expect(p.status, SessionStatus.skipped);
      expect(p.actualMinutes, 10);
      expect(p.accumulatedSeconds, 12 * 60);
      expect(p.segmentStartedAt, isNull);
      expect(p.startedAt, _t0);
    });

    test('skip from paused without minutes records 0', () {
      final p = SessionStateMachine.apply(
        _paused(),
        SessionCommand.skip,
        now: _at(40),
      );
      expect(p.actualMinutes, 0);
      expect(p.accumulatedSeconds, 600);
    });

    test(
      'park: back to planned, pinned, studied seconds and startedAt kept',
      () {
        final p = SessionStateMachine.apply(
          _active(accumulated: 60),
          SessionCommand.park,
          now: _at(10),
        );
        expect(p.status, SessionStatus.planned);
        expect(p.isPinned, isTrue);
        expect(p.accumulatedSeconds, 60 + 600);
        expect(p.startedAt, _t0);
        expect(p.segmentStartedAt, isNull);
        expect(p.endedAt, isNull);
      },
    );

    test('a parked session starts again keeping its first startedAt', () {
      final parked = _session(startedAt: _t0, accumulated: 900);
      expect(parked.isParked, isTrue);
      final p = SessionStateMachine.apply(
        parked,
        SessionCommand.start,
        now: _at(90),
      );
      expect(p.startedAt, _t0);
      expect(p.accumulatedSeconds, 900);
      expect(p.segmentStartedAt, _at(90));
    });
  });

  group('a parked session (planned, pinned, studied time kept)', () {
    StudySession parked() =>
        _session(startedAt: _t0, accumulated: 900, pinned: true);

    test('complete is allowed and keeps startedAt and the studied seconds', () {
      expect(parked().isParked, isTrue);
      final p = SessionStateMachine.apply(
        parked(),
        SessionCommand.complete,
        now: _at(200),
      );
      expect(p.status, SessionStatus.completed);
      expect(p.startedAt, _t0);
      expect(p.accumulatedSeconds, 900);
      expect(p.segmentStartedAt, isNull);
      expect(p.endedAt, _at(200), reason: 'now, even long past the end');
      expect(p.actualMinutes, 15, reason: 'from the stored seconds');
    });

    test('an explicit minutes value wins over the stored seconds', () {
      final p = SessionStateMachine.apply(
        parked(),
        SessionCommand.complete,
        now: _at(30),
        actualMinutes: 40,
      );
      expect(p.actualMinutes, 40);
    });

    test('a clock moved before startedAt clamps endedAt to startedAt', () {
      final p = SessionStateMachine.apply(
        parked(),
        SessionCommand.complete,
        now: _at(-5),
      );
      expect(p.endedAt, _t0);
    });

    test('a planned session that was never started is still refused', () {
      final fresh = _session();
      expect(fresh.isParked, isFalse);
      expect(
        () => SessionStateMachine.apply(
          fresh,
          SessionCommand.complete,
          now: _at(5),
        ),
        throwsA(isA<InvalidSessionTransition>()),
      );
    });
  });

  group('invalid transitions are rejected', () {
    // Every (status, command) pair outside the documented table throws.
    final legal = <SessionStatus, Set<SessionCommand>>{
      SessionStatus.planned: {SessionCommand.start, SessionCommand.skip},
      SessionStatus.active: {
        SessionCommand.pause,
        SessionCommand.complete,
        SessionCommand.skip,
        SessionCommand.park,
      },
      SessionStatus.paused: {
        SessionCommand.resume,
        SessionCommand.complete,
        SessionCommand.skip,
        SessionCommand.park,
      },
      SessionStatus.completed: {},
      SessionStatus.skipped: {},
    };

    StudySession inState(SessionStatus status) => switch (status) {
      SessionStatus.planned => _session(),
      SessionStatus.active => _active(),
      SessionStatus.paused => _paused(),
      SessionStatus.completed => _session(
        status: SessionStatus.completed,
        startedAt: _t0,
        endedAt: _at(30),
        accumulated: 1800,
        actual: 30,
      ),
      SessionStatus.skipped => _session(
        status: SessionStatus.skipped,
        endedAt: _at(1),
        actual: 0,
      ),
    };

    for (final status in SessionStatus.values) {
      for (final command in SessionCommand.values) {
        final ok = legal[status]!.contains(command);
        test(
          '${status.name} + ${command.name} is ${ok ? 'allowed' : 'refused'}',
          () {
            expect(SessionStateMachine.canApply(status, command), ok);
            if (ok) {
              expect(
                SessionStateMachine.apply(
                  inState(status),
                  command,
                  now: _at(5),
                ),
                isA<SessionPatch>(),
              );
            } else {
              expect(
                () => SessionStateMachine.apply(
                  inState(status),
                  command,
                  now: _at(5),
                ),
                throwsA(isA<InvalidSessionTransition>()),
              );
            }
          },
        );
      }
    }

    test('completed -> anything and skipped -> active are all refused', () {
      for (final c in SessionCommand.values) {
        expect(
          SessionStateMachine.canApply(SessionStatus.completed, c),
          isFalse,
        );
      }
      expect(
        SessionStateMachine.canApply(
          SessionStatus.skipped,
          SessionCommand.start,
        ),
        isFalse,
      );
      expect(
        SessionStateMachine.canApply(
          SessionStatus.skipped,
          SessionCommand.resume,
        ),
        isFalse,
      );
    });
  });

  group('clock moved back', () {
    test('pause 10 minutes before the segment started adds nothing', () {
      final p = SessionStateMachine.apply(
        _active(accumulated: 100, segment: _at(0)),
        SessionCommand.pause,
        now: _at(-10),
      );
      expect(p.accumulatedSeconds, 100, reason: 'never negative');
    });

    test('complete with now before startedAt keeps endedAt >= startedAt', () {
      final p = SessionStateMachine.apply(
        _active(),
        SessionCommand.complete,
        now: _at(-10),
      );
      expect(p.endedAt, _t0);
      expect(p.endedAt!.isBefore(_t0), isFalse);
      expect(p.accumulatedSeconds, 0);
      expect(p.actualMinutes, 0);
    });
  });
}
