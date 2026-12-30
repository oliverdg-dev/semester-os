import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/dashboard/domain/today_summary.dart';
import 'package:semester_os/features/planner/domain/remaining_effort.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/domain/task.dart';

import '../../support/domain_builders.dart';

// The Plan tray lists open tasks with work no session covers. It asks the same
// question as Today's overdue banner, so the two are tested side by side.
final _t0 = DateTime.utc(2026, 10, 13, 7);
int get _now => _t0.millisecondsSinceEpoch;

/// A session [fromNow] minutes after now, lasting [minutes].
StudySession _s(
  String id, {
  String task = 'a',
  int fromNow = 60,
  int minutes = 60,
  SessionStatus status = SessionStatus.planned,
  DateTime? startedAt,
  DateTime? segment,
  int accumulated = 0,
  int? actual,
}) {
  final start = _t0.add(Duration(minutes: fromNow));
  return domainSession(
    id,
    task: task,
    start: start,
    end: start.add(Duration(minutes: minutes)),
    status: status,
    startedAt: startedAt,
    segment: segment,
    accumulated: accumulated,
    actual: actual,
  );
}

List<UnscheduledWork> _tray(List<Task> tasks, List<StudySession> sessions) =>
    unscheduledWork(tasks, sessions, nowUtcMs: _now);

void main() {
  final task = domainTask('a');

  test('nothing planned: the whole estimate is listed', () {
    final tray = _tray([task], const []);
    expect(tray.single.task.id, 'a');
    expect(tray.single.minutes, 60);
  });

  test('exactly covered by planned sessions: not listed', () {
    expect(_tray([task], [_s('p', minutes: 60)]), isEmpty);
    expect(
      _tray([task], [_s('p', minutes: 30), _s('q', fromNow: 120, minutes: 30)]),
      isEmpty,
    );
  });

  test('one minute short: listed with that minute', () {
    final tray = _tray([task], [_s('p', minutes: 59)]);
    expect(tray.single.minutes, 1);
  });

  test('more planned than needed: not listed', () {
    expect(_tray([task], [_s('p', minutes: 61)]), isEmpty);
  });

  test('a completed task is never listed, planned or not', () {
    expect(_tray([domainTask('a', completed: true)], const []), isEmpty);
  });

  test(
    'sessions of a task that is not in the list (deleted) change nothing',
    () {
      final tray = _tray([task], [_s('x', task: 'gone', minutes: 600)]);
      expect(tray.single.minutes, 60);
      expect(_tray(const [], [_s('x', task: 'gone')]), isEmpty);
    },
  );

  test('a session that already ended covers nothing', () {
    final tray = _tray([task], [_s('m', fromNow: -120, minutes: 60)]);
    expect(tray.single.minutes, 60);
  });

  test('a session ending exactly now still covers; a minute later it does '
      'not', () {
    expect(_tray([task], [_s('p', fromNow: -60, minutes: 60)]), isEmpty);
    expect(
      _tray([task], [_s('p', fromNow: -61, minutes: 60)]).single.minutes,
      60,
    );
  });

  test('a skipped session covers nothing', () {
    final tray = _tray(
      [task],
      [
        _s(
          'k',
          fromNow: -120,
          status: SessionStatus.skipped,
          startedAt: _t0,
          actual: 0,
        ),
      ],
    );
    expect(tray.single.minutes, 60);
  });

  test('time already studied counts: 30 done, 30 planned is covered', () {
    final sessions = [
      _s(
        'd',
        fromNow: -180,
        status: SessionStatus.completed,
        startedAt: _t0.subtract(const Duration(hours: 3)),
        actual: 30,
      ),
      _s('p', minutes: 30),
    ];
    expect(_tray([task], sessions), isEmpty);
    expect(_tray([task], [sessions.first]).single.minutes, 30);
  });

  test('a running session covers what is left of it', () {
    final started = _t0.subtract(const Duration(minutes: 20));
    final running = _s(
      'r',
      fromNow: -20,
      status: SessionStatus.active,
      startedAt: started,
      segment: started,
    );
    expect(_tray([task], [running]), isEmpty);
  });

  test('a paused session running over its plan leaves the extra uncovered', () {
    // 30 planned, 45 studied: 15 minutes of the task remain and nothing covers
    // them.
    final paused = _s(
      'p',
      fromNow: -60,
      minutes: 30,
      status: SessionStatus.paused,
      startedAt: _t0.subtract(const Duration(minutes: 60)),
      accumulated: 45 * 60,
    );
    expect(_tray([task], [paused]).single.minutes, 15);
  });

  test('a parked session covers what is left of it until its end, then '
      'nothing', () {
    StudySession parked(int fromNow) => _s(
      'k',
      fromNow: fromNow,
      minutes: 60,
      startedAt: _t0.add(Duration(minutes: fromNow)),
      accumulated: 20 * 60,
    );
    expect(parked(-59).isParked, isTrue);
    expect(_tray([task], [parked(-59)]), isEmpty);
    expect(_tray([task], [parked(-60)]).single.minutes, 40);
    expect(_tray([task], [parked(-180)]).single.minutes, 40);
  });

  test('the order of the given tasks is kept', () {
    final tray = _tray(
      [domainTask('c'), domainTask('a'), domainTask('b')],
      [_s('p', task: 'a')],
    );
    expect([for (final w in tray) w.task.id], ['c', 'b']);
  });

  test('uncoveredMinutes never goes below zero', () {
    expect(
      uncoveredMinutes(
        estimatedMinutes: 60,
        sessions: [_s('p', minutes: 600)],
        nowUtcMs: _now,
      ),
      0,
    );
  });

  group('the tray and the overdue banner agree', () {
    final scenarios = <String, List<StudySession>>{
      'nothing': const [],
      'covered': [_s('p')],
      'one minute short': [_s('p', minutes: 59)],
      'missed': [_s('p', fromNow: -120)],
      'parked past end': [
        _s(
          'p',
          fromNow: -180,
          startedAt: _t0.subtract(const Duration(hours: 3)),
          accumulated: 1200,
        ),
      ],
      'paused over plan': [
        _s(
          'p',
          fromNow: -60,
          minutes: 30,
          status: SessionStatus.paused,
          startedAt: _t0.subtract(const Duration(minutes: 60)),
          accumulated: 45 * 60,
        ),
      ],
      'skipped': [
        _s(
          'p',
          fromNow: -60,
          status: SessionStatus.skipped,
          startedAt: _t0,
          actual: 10,
        ),
      ],
      'done and planned': [
        _s(
          'd',
          fromNow: -180,
          status: SessionStatus.completed,
          startedAt: _t0,
          actual: 40,
        ),
        _s('p', minutes: 20),
      ],
    };
    for (final MapEntry(:key, :value) in scenarios.entries) {
      test(key, () {
        final inTray = _tray([task], value).isNotEmpty;
        final banner = overdueNeedingPlan(
          [task],
          value,
          nowUtcMs: _now,
        ).isNotEmpty;
        expect(inTray, banner);
      });
    }
  });
}
