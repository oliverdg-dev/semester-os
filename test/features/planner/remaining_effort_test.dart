import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/planner/domain/remaining_effort.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

final _t0 = DateTime.utc(2026, 10, 13, 7);
int get _now => _t0.millisecondsSinceEpoch;

StudySession _session(
  SessionStatus status, {
  int? actual,
  int accumulated = 0,
  DateTime? segment,
}) => StudySession(
  id: 's',
  taskId: 't',
  plannedStart: _t0,
  plannedEnd: _t0.add(const Duration(hours: 1)),
  status: status,
  isPinned: false,
  isAdHoc: false,
  startedAt: status == SessionStatus.planned ? null : _t0,
  endedAt: null,
  segmentStartedAt: segment,
  accumulatedSeconds: accumulated,
  actualMinutes: actual,
  createdAt: _t0,
  updatedAt: _t0,
);

int _remaining(int estimate, List<StudySession> sessions, [int? now]) =>
    remainingEffortMinutes(
      estimatedMinutes: estimate,
      sessions: sessions,
      nowUtcMs: now ?? _now,
    );

void main() {
  test('no sessions: the whole estimate remains', () {
    expect(_remaining(120, const []), 120);
  });

  test('completed and skipped sessions subtract their recorded minutes', () {
    expect(
      _remaining(120, [
        _session(SessionStatus.completed, actual: 45),
        _session(SessionStatus.skipped, actual: 15),
      ]),
      60,
    );
  });

  test('a skipped session with 0 minutes subtracts nothing', () {
    expect(_remaining(90, [_session(SessionStatus.skipped, actual: 0)]), 90);
  });

  test('a completed session without recorded minutes counts as 0', () {
    expect(_remaining(90, [_session(SessionStatus.completed)]), 90);
  });

  test('planned sessions subtract nothing (the engine does that)', () {
    expect(_remaining(90, [_session(SessionStatus.planned)]), 90);
  });

  test(
    'a parked session (planned, studied in part) subtracts what was studied',
    () {
      // Switched away from after 25 min 50 s: back to planned with its seconds.
      final parked = StudySession(
        id: 's',
        taskId: 't',
        plannedStart: _t0,
        plannedEnd: _t0.add(const Duration(hours: 1)),
        status: SessionStatus.planned,
        isPinned: true,
        isAdHoc: false,
        startedAt: _t0,
        endedAt: null,
        segmentStartedAt: null,
        accumulatedSeconds: 25 * 60 + 50,
        actualMinutes: null,
        createdAt: _t0,
        updatedAt: _t0,
      );
      expect(parked.isParked, isTrue);
      expect(_remaining(90, [parked]), 90 - 25, reason: 'whole minutes only');
      // Starting it again moves the same seconds to the active branch: no
      // double count, no gap.
      final resumed = _session(
        SessionStatus.active,
        accumulated: 25 * 60 + 50,
        segment: _t0,
      );
      expect(_remaining(90, [resumed]), 90 - 25);
    },
  );

  test('an unstarted planned session with accumulated 0 is not parked', () {
    expect(_session(SessionStatus.planned).isParked, isFalse);
    expect(_remaining(90, [_session(SessionStatus.planned)]), 90);
  });

  test('an active session subtracts earlier segments plus the running one', () {
    final active = _session(
      SessionStatus.active,
      accumulated: 600,
      segment: _t0,
    );
    // 10 min earlier + 25 min running = 35 min.
    expect(
      _remaining(120, [
        active,
      ], _t0.add(const Duration(minutes: 25)).millisecondsSinceEpoch),
      85,
    );
  });

  test('a paused session subtracts only accumulated seconds', () {
    expect(
      _remaining(120, [_session(SessionStatus.paused, accumulated: 1500)]),
      95,
    );
  });

  test('elapsed time rounds down to whole minutes (59 s is 0, 119 s is 1)', () {
    expect(
      _remaining(60, [_session(SessionStatus.paused, accumulated: 59)]),
      60,
    );
    expect(
      _remaining(60, [_session(SessionStatus.paused, accumulated: 119)]),
      59,
    );
  });

  test(
    'a clock moved back adds no effort (running segment never negative)',
    () {
      final active = _session(
        SessionStatus.active,
        accumulated: 300,
        segment: _t0,
      );
      final behind = _t0.subtract(const Duration(minutes: 10));
      expect(_remaining(60, [active], behind.millisecondsSinceEpoch), 55);
    },
  );

  test('over-consumed effort clamps at zero, never negative', () {
    expect(
      _remaining(30, [
        _session(SessionStatus.completed, actual: 50),
        _session(SessionStatus.completed, actual: 50),
      ]),
      0,
    );
  });

  test('elapsedSeconds sums accumulated and the running segment', () {
    final s = _session(SessionStatus.active, accumulated: 90, segment: _t0);
    expect(
      elapsedSeconds(
        s,
        _t0.add(const Duration(seconds: 61)).millisecondsSinceEpoch,
      ),
      151,
    );
    expect(
      elapsedSeconds(_session(SessionStatus.paused, accumulated: 7), _now),
      7,
    );
  });
}
