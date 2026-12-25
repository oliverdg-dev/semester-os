import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/reminders/domain/reminder.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/fake_zones.dart';

final _now = DateTime.utc(2026, 10, 13, 8);

StudySession _session(
  String id, {
  required DateTime start,
  String task = 't',
  SessionStatus status = SessionStatus.planned,
  bool pinned = false,
  bool adHoc = false,
  DateTime? startedAt,
  int accumulated = 0,
}) => StudySession(
  id: id,
  taskId: task,
  plannedStart: start,
  plannedEnd: start.add(const Duration(hours: 1)),
  status: status,
  isPinned: pinned,
  isAdHoc: adHoc,
  startedAt: startedAt,
  endedAt: null,
  segmentStartedAt: status == SessionStatus.active ? startedAt : null,
  accumulatedSeconds: accumulated,
  actualMinutes: null,
  createdAt: _now,
  updatedAt: _now,
);

List<Reminder> _plan(
  Iterable<StudySession> sessions, {
  Map<String, String> titles = const {'t': 'Secret essay'},
  DateTime? now,
  ZoneConverter? zone,
  bool names = true,
}) => planReminders(
  sessions: sessions,
  openTaskTitles: titles,
  nowUtcMs: (now ?? _now).millisecondsSinceEpoch,
  zone: zone ?? manila(),
  showTaskNames: names,
);

/// A session whose reminder fires [after] from now.
StudySession _firing(String id, Duration after) =>
    _session(id, start: _now.add(after + AppLimits.reminderLead));

String _title(String typed) => _plan(
  [_session('a', start: _now.add(const Duration(hours: 1)))],
  titles: {'t': typed},
).single.title;

void main() {
  test('the limits', () {
    expect(AppLimits.reminderLead, const Duration(minutes: 10));
    expect(AppLimits.remindersMax, 50);
    expect(AppLimits.reminderHorizon, const Duration(days: 30));
  });

  test('200 candidates: 50, the soonest, in order', () {
    // Every 2 hours, handed over latest first.
    final all = [
      for (var i = 199; i >= 0; i--)
        _session(
          's${i.toString().padLeft(3, '0')}',
          start: _now.add(Duration(hours: 1 + 2 * i)),
        ),
    ];
    final got = _plan(all);
    expect(got.map((r) => r.sessionId), [
      for (var i = 0; i < 50; i++) 's${i.toString().padLeft(3, '0')}',
    ]);
    expect(got.first.fireAt, _now.add(const Duration(minutes: 50)));
  });

  test('exactly 50 are all kept, the 51st is not', () {
    final sessions = [
      for (var i = 0; i < 51; i++)
        _session(
          's${i.toString().padLeft(2, '0')}',
          start: _now.add(Duration(hours: 1 + i)),
        ),
    ];
    expect(_plan(sessions.take(50)), hasLength(50));
    final got = _plan(sessions);
    expect(got, hasLength(50));
    expect(got.last.sessionId, 's49');
  });

  test('the same moment is ordered by id', () {
    final start = _now.add(const Duration(hours: 1));
    expect(
      _plan([_session('b', start: start), _session('a', start: start)])
          .map((r) => r.sessionId),
      ['a', 'b'],
    );
  });

  test('30 days ahead: a minute inside, exactly, a minute past', () {
    const month = Duration(days: 30);
    expect(
      _plan([
        _firing('in', month - const Duration(minutes: 1)),
        _firing('on', month),
        _firing('out', month + const Duration(minutes: 1)),
      ]).map((r) => r.sessionId),
      ['in', 'on'],
    );
  });

  test('fires 10 minutes before the start, only if that is still ahead', () {
    DateTime start(int minutes) => _now.add(Duration(minutes: minutes));
    final got = _plan([
      _session('eleven', start: start(11)),
      _session('ten', start: start(10)),
      _session('nine', start: start(9)),
      _session('begun-time', start: start(-30)),
    ]);
    expect(got.map((r) => r.sessionId), ['eleven']);
    expect(got.single.fireAt, start(1));
    expect(got.single.fireAt.isUtc, isTrue);
  });

  test('only planned, not begun sessions of open tasks', () {
    final start = _now.add(const Duration(hours: 1));
    final got = _plan([
      _session('planned', start: start),
      _session('pinned', start: start, pinned: true),
      _session('adhoc', start: start, adHoc: true),
      _session('parked', start: start, startedAt: _now, accumulated: 60),
      _session('seconds-only', start: start, accumulated: 1),
      _session('started-only', start: start, startedAt: _now),
      for (final status in SessionStatus.values)
        if (status != SessionStatus.planned)
          _session(status.name, start: start, status: status),
      // Completed and deleted tasks are not in the map.
      _session('closed-task', start: start, task: 'done'),
    ]);
    expect(got.map((r) => r.sessionId), ['adhoc', 'pinned', 'planned']);
  });

  test('nothing to plan from', () {
    expect(_plan([]), isEmpty);
    expect(
      _plan([
        _session('a', start: _now.add(const Duration(hours: 1))),
      ], titles: {}),
      isEmpty,
    );
  });

  test('names on: the title and the start time', () {
    final got = _plan([_session('a', start: DateTime.utc(2026, 10, 13, 10))])
        .single;
    expect(got.title, 'Secret essay');
    expect(got.body, 'Starts at 18:00'); // Manila, UTC+8
  });

  test('names off: nothing of the task in any field', () {
    final got = _plan([
      _session('a', start: DateTime.utc(2026, 10, 13, 10)),
    ], names: false).single;
    expect(got.title, 'Study session soon');
    expect(got.body, 'Starts at 18:00');
    expect(
      '${got.title} ${got.body} ${got.sessionId}',
      isNot(contains('essay')),
    );
  });

  group('a typed title', () {
    test('is one line without controls', () {
      expect(
        _title('  Essay\r\n\tdraft\u0000 two\u2028end '),
        'Essay draft two end',
      );
    });

    test('loses characters that reorder or hide text', () {
      expect(
        _title('a\u202Eb\u2066c\u2069d\u200Fe\u200Bf\uFEFFg\u061Ch'),
        'abcdefgh',
      );
    });

    test('keeps other scripts and emoji', () {
      const typed = 'مقال 📚 👩‍🎓';
      expect(_title(typed), typed);
    });

    test('of 80 characters stays, 81 is cut', () {
      expect(_title('x' * 80), 'x' * 80);
      expect(_title('x' * 81), '${'x' * 79}…');
      // Never half of a surrogate pair.
      expect(_title('📚' * 200), '${'📚' * 79}…');
    });

    test('with nothing visible becomes the generic one', () {
      expect(_title('\u202E\u200B\n'), 'Study session soon');
    });
  });

  group('time', () {
    // 9 March 2026, 07:00 UTC is 03:00 in New York: 02:00 did not exist.
    test('spring forward: 10 real minutes before, the new clock time', () {
      final start = DateTime.utc(2026, 3, 8, 7);
      final got = _plan(
        [_session('a', start: start)],
        zone: newYork(),
        now: DateTime.utc(2026, 3, 8),
      ).single;
      expect(got.fireAt, DateTime.utc(2026, 3, 8, 6, 50));
      expect(got.body, 'Starts at 03:00');
    });

    test('fall back: the repeated hour keeps both instants', () {
      final got = _plan(
        [
          _session('first', start: DateTime.utc(2026, 11, 1, 5, 30)),
          _session('second', start: DateTime.utc(2026, 11, 1, 6, 30)),
        ],
        zone: newYork(),
        now: DateTime.utc(2026, 11),
      );
      expect(got.map((r) => r.body), ['Starts at 01:30', 'Starts at 01:30']);
      expect(got.map((r) => r.fireAt), [
        DateTime.utc(2026, 11, 1, 5, 20),
        DateTime.utc(2026, 11, 1, 6, 20),
      ]);
    });

    test('the zone changes the words, never the instant', () {
      final s = [_session('a', start: DateTime.utc(2026, 10, 13, 10))];
      final a = _plan(s).single;
      final b = _plan(s, zone: london()).single;
      expect(a.fireAt, b.fireAt);
      expect(b.body, 'Starts at 11:00');
    });

    test('just after midnight fires the evening before', () {
      final zone = manila();
      final start = DateTime.fromMillisecondsSinceEpoch(
        zone.toInstant(CivilDateTime(CivilDate.parse('2026-10-15'), 5)),
        isUtc: true,
      );
      final got = _plan([_session('a', start: start)], zone: zone).single;
      expect(got.body, 'Starts at 00:05');
      expect(
        zone.fromInstant(got.fireAt.millisecondsSinceEpoch).minuteOfDay,
        1435,
      );
    });
  });

  test('a payload is a session id only in the canonical shape', () {
    const id = '00000000-0000-4000-8000-00000000000a';
    expect(isSessionPayload(id), isTrue);
    expect(isSessionPayload(id.toUpperCase()), isTrue);
    for (final bad in [
      '',
      '../$id',
      '${id}a', // 37
      id.substring(1), // 35
      '$id\n',
      ' $id',
      id.replaceAll('-', ''),
      "' OR 1=1 --",
      '$id/edit',
      '00000000-0000-4000-8000-00000000000g',
      '{$id}',
      'x' * 100000,
    ]) {
      expect(isSessionPayload(bad), isFalse, reason: bad.length.toString());
    }
  });
}
