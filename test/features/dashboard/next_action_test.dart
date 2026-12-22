import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/dashboard/domain/next_action.dart';
import 'package:semester_os/features/dashboard/domain/today_summary.dart';
import 'package:semester_os/features/dashboard/presentation/widgets/today_sessions.dart';
import 'package:semester_os/features/sessions/domain/session_timing.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../support/fake_zones.dart';

// The precedence of Today's next-action block, as pure function tests. Time
// zone: Asia/Manila (UTC+8), so "today" never depends on the host.
final _zone = manila();
final _t0 = DateTime.utc(2026, 10, 12, 4); // Mon 12 Oct 12:00 Manila
int get _now => _t0.millisecondsSinceEpoch;

Task _task(String id, {String date = '2026-10-20'}) => Task(
  id: id,
  subjectId: null,
  title: 'Task $id',
  description: null,
  type: TaskType.assignment,
  deadline: CivilDateTime(CivilDate.parse(date), 1439),
  estimatedMinutes: 60,
  priority: TaskPriority.medium,
  gradeWeightPct: null,
  status: TaskStatus.incomplete,
  completedAt: null,
  createdAt: _t0,
  updatedAt: _t0,
);

/// A session [fromNow] minutes after "now" lasting [minutes].
StudySession _session(
  String id, {
  String task = 'a',
  int fromNow = 60,
  int minutes = 50,
  SessionStatus status = SessionStatus.planned,
  bool adHoc = false,
  DateTime? startedAt,
  DateTime? segment,
  int accumulated = 0,
  int? actual,
  DateTime? createdAt,
}) {
  final start = _t0.add(Duration(minutes: fromNow));
  return StudySession(
    id: id,
    taskId: task,
    plannedStart: start,
    plannedEnd: start.add(Duration(minutes: minutes)),
    status: status,
    isPinned: false,
    isAdHoc: adHoc,
    startedAt: startedAt,
    endedAt: null,
    segmentStartedAt: segment,
    accumulatedSeconds: accumulated,
    actualMinutes: actual,
    createdAt: createdAt ?? _t0,
    updatedAt: _t0,
  );
}

NextAction _choose(
  List<StudySession> sessions, {
  List<Task>? tasks,
  bool times = true,
  int? now,
}) => chooseNextAction(
  sessions: sessions,
  openTasks: tasks ?? [_task('a')],
  hasStudyTimes: times,
  nowUtcMs: now ?? _now,
  zone: _zone,
);

void main() {
  group(
    'a session still planned today beats one filed under an earlier day',
    () {
      /// An instant of October 2026 in Manila.
      DateTime at(int day, int hour, [int minute = 0]) =>
          DateTime.utc(2026, 10, day, hour - 8, minute);
      int minutesFromNow(DateTime t) => t.difference(_t0).inMinutes;

      StudySession planned(String id, DateTime slot, {DateTime? started}) =>
          _session(
            id,
            fromNow: minutesFromNow(slot),
            startedAt: started,
            accumulated: started == null ? 0 : 600,
          );

      final noon = at(13, 12).millisecondsSinceEpoch;
      final doneToday = _session(
        'done',
        fromNow: minutesFromNow(at(13, 8)),
        status: SessionStatus.completed,
        startedAt: at(13, 8),
        actual: 50,
      );
      final parked = planned('parked', at(13, 16), started: at(12, 21));
      final evening = planned('evening', at(13, 18));

      String? next(NextAction a) => a is UpcomingNext ? a.session.id : null;

      test('parked planned first: the one planned today is next', () {
        final a = _choose([parked, evening, doneToday], now: noon);
        expect(next(a), 'evening');
      });

      test('parked only: it is still the next one, never lost', () {
        expect(next(_choose([parked], now: noon)), 'parked');
      });

      test('several parked from earlier days are all passed over', () {
        final another = planned('parked2', at(13, 17), started: at(11, 20));
        final a = _choose([parked, another, evening, doneToday], now: noon);
        expect(next(a), 'evening');
      });

      test('parked from today counts as today and leads by its slot', () {
        final fromToday = planned('today', at(13, 16), started: at(13, 9));
        expect(next(_choose([fromToday, evening], now: noon)), 'today');
      });

      test('none left today: the day is done, the first ahead is named', () {
        final tomorrow = planned('tomorrow', at(14, 9));
        final a = _choose([parked, tomorrow, doneToday], now: noon);
        expect(a, isA<AllDoneNext>());
        expect((a as AllDoneNext).next?.id, 'parked');
      });

      test('across midnight: late tonight is today, just after is not', () {
        final late = at(13, 23).millisecondsSinceEpoch;
        final overnight = planned(
          'overnight',
          at(13, 23, 30),
          started: at(12, 23, 50),
        );
        final tonight = planned('tonight', at(13, 23, 50));
        final after = planned('after', at(14, 0, 15));
        expect(
          next(_choose([overnight, tonight, after, doneToday], now: late)),
          'tonight',
        );
        expect(
          _choose([overnight, after, doneToday], now: late),
          isA<AllDoneNext>(),
        );
      });
    },
  );

  group('one state each', () {
    test('active session', () {
      final s = _session(
        'x',
        status: SessionStatus.active,
        segment: _t0,
        startedAt: _t0,
      );
      expect(_choose([s]), isA<ActiveNext>());
    });

    test('paused session', () {
      final s = _session(
        'x',
        status: SessionStatus.paused,
        startedAt: _t0,
        accumulated: 600,
      );
      expect(_choose([s]), isA<PausedNext>());
    });

    test('next session later today', () {
      final a = _choose([_session('later', fromNow: 180)]);
      expect(a, isA<UpcomingNext>());
      expect((a as UpcomingNext).session.id, 'later');
    });

    test('the earliest upcoming session leads, whatever the list order', () {
      final a = _choose([
        _session('b', fromNow: 300),
        _session('a', fromNow: 90),
        _session('c', fromNow: 200),
      ]);
      expect((a as UpcomingNext).session.id, 'a');
    });

    test('one missed session and nothing upcoming: slipped', () {
      expect(_choose([_session('m', fromNow: -120)]), isA<SlippedNext>());
    });

    test('two or more missed: one welcome back with the count', () {
      final a = _choose([
        _session('m1', fromNow: -300),
        _session('m2', fromNow: -200),
        _session('m3', fromNow: -120),
      ]);
      expect(a, isA<WelcomeBackNext>());
      expect((a as WelcomeBackNext).missed, 3);
    });

    test('open tasks, no sessions: no sessions planned, most urgent task', () {
      final a = _choose([], tasks: [_task('a'), _task('b')]);
      expect(a, isA<NoSessionsNext>());
      expect((a as NoSessionsNext).task.id, 'a');
    });

    test('no open task: no tasks', () {
      expect(_choose([], tasks: []), isA<NoTasksNext>());
    });

    test('work but no study times: set study times', () {
      expect(_choose([], times: false), isA<NoStudyTimesNext>());
    });

    test('a planned session finished today and nothing else: all done', () {
      final done = _session(
        'd',
        fromNow: -240,
        status: SessionStatus.completed,
        startedAt: _t0.subtract(const Duration(minutes: 240)),
        actual: 50,
      );
      expect(_choose([done]), isA<AllDoneNext>());
    });
  });

  group('precedence when several apply', () {
    final paused = _session(
      'p',
      status: SessionStatus.paused,
      startedAt: _t0,
      accumulated: 60,
    );
    final active = _session(
      'act',
      fromNow: 0,
      status: SessionStatus.active,
      segment: _t0,
      startedAt: _t0,
    );

    test('a paused session beats a missed one', () {
      expect(
        _choose([paused, _session('m', fromNow: -120)]),
        isA<PausedNext>(),
      );
    });

    test('a paused session beats two missed ones (no welcome back)', () {
      expect(
        _choose([
          paused,
          _session('m1', fromNow: -300),
          _session('m2', fromNow: -200),
        ]),
        isA<PausedNext>(),
      );
    });

    test('a running session beats an upcoming one', () {
      expect(_choose([active, _session('n', fromNow: 120)]), isA<ActiveNext>());
    });

    test('a running session beats no open task and no study times', () {
      expect(_choose([active], tasks: [], times: false), isA<ActiveNext>());
    });

    test('welcome back beats an upcoming session', () {
      expect(
        _choose([
          _session('m1', fromNow: -300),
          _session('m2', fromNow: -200),
          _session('n', fromNow: 120),
        ]),
        isA<WelcomeBackNext>(),
      );
    });

    test('one missed plus an upcoming session: the upcoming one leads', () {
      expect(
        _choose([_session('m', fromNow: -120), _session('n', fromNow: 120)]),
        isA<UpcomingNext>(),
      );
    });

    test('no study times but sessions exist: the sessions still lead', () {
      expect(
        _choose([_session('n', fromNow: 120)], times: false),
        isA<UpcomingNext>(),
      );
    });

    test('no study times and only a missed session: set study times', () {
      expect(
        _choose([_session('m', fromNow: -120)], times: false),
        isA<NoStudyTimesNext>(),
      );
    });

    test('no study times with two missed sessions: not a Re-plan dead end', () {
      expect(
        _choose([
          _session('m1', fromNow: -300),
          _session('m2', fromNow: -200),
        ], times: false),
        isA<NoStudyTimesNext>(),
      );
    });

    test('no task beats everything but a live session', () {
      expect(
        _choose([_session('m', fromNow: -120)], tasks: []),
        isA<NoTasksNext>(),
      );
    });

    test('a missed session beats all done', () {
      final done = _session(
        'd',
        fromNow: -240,
        status: SessionStatus.completed,
        startedAt: _t0.subtract(const Duration(minutes: 240)),
        actual: 50,
      );
      expect(_choose([done, _session('m', fromNow: -120)]), isA<SlippedNext>());
    });

    test('an upcoming session beats all done', () {
      final done = _session(
        'd',
        fromNow: -240,
        status: SessionStatus.completed,
        startedAt: _t0.subtract(const Duration(minutes: 240)),
        actual: 50,
      );
      expect(_choose([done, _session('n', fromNow: 120)]), isA<UpcomingNext>());
    });
  });

  group('edges of the clock', () {
    test('sessions only tomorrow still lead as the next session', () {
      final a = _choose([_session('t', fromNow: 24 * 60 + 360)]);
      expect(a, isA<UpcomingNext>());
    });

    test('the last session ended one minute ago: slipped, not upcoming', () {
      final s = _session('m', fromNow: -51, minutes: 50); // ended 1 min ago
      expect(_choose([s]), isA<SlippedNext>());
    });

    test('a session ending exactly now is not missed and still leads', () {
      final s = _session('m', fromNow: -50, minutes: 50); // ends at now
      expect(_choose([s]), isA<UpcomingNext>());
      // One millisecond later it is missed.
      expect(_choose([s], now: _now + 1), isA<SlippedNext>());
    });

    test('a session starting this minute leads', () {
      expect(_choose([_session('s', fromNow: 0)]), isA<UpcomingNext>());
    });

    test('sessions of completed tasks never lead', () {
      expect(
        _choose([_session('x', task: 'gone', fromNow: 60)]),
        isA<NoSessionsNext>(),
      );
      expect(
        _choose([_session('x', task: 'gone', fromNow: -120)]),
        isA<NoSessionsNext>(),
      );
    });

    test('a parked session past its end is never missed', () {
      final parked = _session(
        'park',
        fromNow: -120,
        startedAt: _t0.subtract(const Duration(minutes: 110)),
        accumulated: 600,
      );
      expect(isMissed(parked, _now), isFalse);
      expect(
        unresolvedMissed([parked], openTaskIds: {'a'}, nowUtcMs: _now),
        isEmpty,
      );
    });
  });

  group('a plan accepted since resolves earlier misses', () {
    test('sessions created after the miss ended: no welcome back', () {
      final long = _t0.subtract(const Duration(hours: 10));
      final m1 = _session('m1', fromNow: -300, createdAt: long);
      final m2 = _session('m2', fromNow: -200, createdAt: long);
      final replan = _session(
        'n',
        fromNow: 60,
        createdAt: _t0.subtract(const Duration(minutes: 30)),
      );
      expect(
        unresolvedMissed([m1, m2, replan], openTaskIds: {'a'}, nowUtcMs: _now),
        isEmpty,
      );
      expect(_choose([m1, m2, replan]), isA<UpcomingNext>());
    });

    test('sessions seeded at the same instant do not resolve each other', () {
      final all = [
        _session('m1', fromNow: -300),
        _session('m2', fromNow: -200),
        _session('n', fromNow: 60),
      ];
      expect(
        unresolvedMissed(all, openTaskIds: {'a'}, nowUtcMs: _now),
        hasLength(2),
      );
    });

    test('an ad-hoc session created later does not resolve a miss', () {
      final m = _session('m', fromNow: -200);
      final adhoc = _session(
        'ad',
        fromNow: -5,
        adHoc: true,
        status: SessionStatus.completed,
        startedAt: _t0,
        createdAt: _t0.add(const Duration(minutes: 1)),
      );
      expect(
        unresolvedMissed([m, adhoc], openTaskIds: {'a'}, nowUtcMs: _now),
        hasLength(1),
      );
    });

    test('a plan accepted before the session ended does not resolve it', () {
      final m = _session(
        'm',
        fromNow: -200,
        createdAt: _t0.subtract(const Duration(hours: 10)),
      ); // ends at -150
      final earlier = _session(
        'n',
        fromNow: 60,
        createdAt: _t0.subtract(const Duration(minutes: 400)),
      );
      expect(
        unresolvedMissed([m, earlier], openTaskIds: {'a'}, nowUtcMs: _now),
        hasLength(1),
      );
    });
  });

  group('all done needs a planned session, not only an ad-hoc one', () {
    test('an ad-hoc session alone leaves Study now available', () {
      final adhoc = _session(
        'ad',
        fromNow: -60,
        adHoc: true,
        status: SessionStatus.completed,
        startedAt: _t0.subtract(const Duration(minutes: 60)),
        actual: 25,
      );
      expect(_choose([adhoc]), isA<NoSessionsNext>());
    });

    test('yesterday finished session does not make today done', () {
      final old = _session(
        'old',
        fromNow: -24 * 60,
        status: SessionStatus.completed,
        startedAt: _t0.subtract(const Duration(days: 1)),
        actual: 50,
      );
      expect(_choose([old]), isA<NoSessionsNext>());
    });
  });

  group('banner priority', () {
    test('plan attention beats overdue; the rest become notices', () {
      final r = chooseBanner({TodayBanner.overdue, TodayBanner.planAttention});
      expect(r.shown, TodayBanner.planAttention);
      expect(r.notices, [TodayBanner.overdue]);
    });

    test('the documented order: plan, term overload, overdue, backup', () {
      final r = chooseBanner(TodayBanner.values.toSet());
      expect(r.shown, TodayBanner.planAttention);
      expect(r.notices, [
        TodayBanner.termOverload,
        TodayBanner.overdue,
        TodayBanner.backupReminder,
      ]);
      expect(
        chooseBanner({TodayBanner.backupReminder, TodayBanner.overdue}).shown,
        TodayBanner.overdue,
      );
    });

    test('nothing active: no banner and no notices', () {
      final r = chooseBanner({});
      expect(r.shown, isNull);
      expect(r.notices, isEmpty);
    });
  });

  group('progress', () {
    final today = CivilDate.parse('2026-10-12');

    TodayProgress progress(List<StudySession> s) =>
        todayProgress(s, today: today, zone: _zone, nowUtcMs: _now);

    test('1 h 40 m of 3 h: finished sessions count what was recorded', () {
      final p = progress([
        _session(
          'a',
          fromNow: -240,
          minutes: 60,
          status: SessionStatus.completed,
          startedAt: _t0.subtract(const Duration(minutes: 240)),
          actual: 60,
        ),
        _session(
          'b',
          fromNow: -150,
          minutes: 60,
          status: SessionStatus.completed,
          startedAt: _t0.subtract(const Duration(minutes: 150)),
          actual: 40,
        ),
        _session('c', fromNow: 60, minutes: 60),
      ]);
      expect(p.studiedMinutes, 100);
      expect(p.plannedMinutes, 180);
      expect(p.fraction, closeTo(100 / 180, 1e-9));
    });

    test('nothing planned and nothing studied: empty, never 0 of 0', () {
      final p = progress([]);
      expect(p.isEmpty, isTrue);
      expect(p.hasPlan, isFalse);
      expect(p.fraction, 0);
    });

    test('more studied than planned: the bar stops at full', () {
      final p = progress([
        _session(
          'a',
          fromNow: -240,
          minutes: 30,
          status: SessionStatus.completed,
          startedAt: _t0.subtract(const Duration(minutes: 240)),
          actual: 90,
        ),
      ]);
      expect(p.studiedMinutes, 90);
      expect(p.plannedMinutes, 30);
      expect(p.fraction, 1);
    });

    test('ad-hoc sessions add studied minutes but no goal', () {
      final p = progress([
        _session(
          'ad',
          fromNow: -60,
          adHoc: true,
          status: SessionStatus.completed,
          startedAt: _t0.subtract(const Duration(minutes: 60)),
          actual: 25,
        ),
      ]);
      expect(p.studiedMinutes, 25);
      expect(p.hasPlan, isFalse);
      expect(p.isEmpty, isFalse);
    });

    test('a skipped session leaves the goal; "studied some" still counts', () {
      final p = progress([
        _session(
          'k',
          fromNow: -240,
          minutes: 60,
          status: SessionStatus.skipped,
          startedAt: _t0.subtract(const Duration(minutes: 240)),
          actual: 15,
        ),
        _session('n', fromNow: 60, minutes: 60),
      ]);
      expect(p.studiedMinutes, 15);
      expect(p.plannedMinutes, 60);
    });

    test('a missed session is not part of the goal', () {
      final p = progress([_session('m', fromNow: -240, minutes: 60)]);
      expect(p.plannedMinutes, 0);
    });

    test('a session spanning midnight counts on the day it started', () {
      // Started Mon 23:30 Manila, ended Tue 00:30: Monday's progress.
      final start = DateTime.utc(2026, 10, 12, 15, 30);
      final s = StudySession(
        id: 'span',
        taskId: 'a',
        plannedStart: start,
        plannedEnd: start.add(const Duration(hours: 1)),
        status: SessionStatus.completed,
        isPinned: false,
        isAdHoc: false,
        startedAt: start,
        endedAt: start.add(const Duration(hours: 1)),
        segmentStartedAt: null,
        accumulatedSeconds: 3600,
        actualMinutes: 60,
        createdAt: _t0,
        updatedAt: _t0,
      );
      final monday = todayProgress(
        [s],
        today: CivilDate.parse('2026-10-12'),
        zone: _zone,
        nowUtcMs: start.millisecondsSinceEpoch + 7200000,
      );
      final tuesday = todayProgress(
        [s],
        today: CivilDate.parse('2026-10-13'),
        zone: _zone,
        nowUtcMs: start.millisecondsSinceEpoch + 7200000,
      );
      expect(monday.studiedMinutes, 60);
      expect(tuesday.studiedMinutes, 0);
    });
  });

  group('when Today wakes', () {
    test('at local midnight when nothing else is due', () {
      final wake = nextWakeUtcMs([], nowUtcMs: _now, zone: _zone);
      // Tue 13 Oct 00:00 Manila = Mon 16:00 UTC.
      expect(wake, DateTime.utc(2026, 10, 12, 16).millisecondsSinceEpoch);
    });

    test('at the next planned end, then one millisecond after it', () {
      final s = _session('n', fromNow: 60, minutes: 50);
      final wake = nextWakeUtcMs([s], nowUtcMs: _now, zone: _zone);
      expect(wake, s.plannedEnd.millisecondsSinceEpoch);
      expect(nextWakeUtcMs([s], nowUtcMs: wake, zone: _zone), wake + 1);
    });

    test('one millisecond after a parked session passes its planned end', () {
      // Started, then moved on with its time kept: planned, started, pinned.
      final s = _session(
        'p',
        fromNow: -10,
        minutes: 40,
        startedAt: _t0.subtract(const Duration(minutes: 10)),
        accumulated: 600,
      );
      expect(s.isParked, isTrue);
      final wake = nextWakeUtcMs([s], nowUtcMs: _now, zone: _zone);
      expect(wake, s.plannedEnd.millisecondsSinceEpoch + 1);
      expect(
        nextWakeUtcMs([s], nowUtcMs: wake, zone: _zone),
        greaterThan(wake),
        reason: 'past its end it is not asked about again',
      );
    });

    test('when a running session crosses the long-running guard', () {
      final s = _session(
        'r',
        fromNow: 0,
        minutes: 50,
        status: SessionStatus.active,
        segment: _t0,
        startedAt: _t0,
      );
      final wake = nextWakeUtcMs([s], nowUtcMs: _now, zone: _zone);
      // The studied total moves on the next whole minute.
      expect(wake, _now + 60 * 1000);
      // 50 + 60 minutes and one second after the segment began.
      final late = nextWakeUtcMs(
        [s],
        nowUtcMs: _now + 110 * 60 * 1000,
        zone: _zone,
      );
      expect(late, _now + (110 * 60 + 1) * 1000);
    });
  });

  group('today is done, and what is planned later', () {
    final done = _session(
      'done',
      fromNow: -180,
      status: SessionStatus.completed,
      startedAt: _t0.subtract(const Duration(minutes: 180)),
      actual: 50,
    );

    test('done today and a session on a later day: all done, naming it', () {
      final tomorrow = _session('t', fromNow: 24 * 60);
      final a = _choose([done, tomorrow]);
      expect(a, isA<AllDoneNext>());
      expect((a as AllDoneNext).next!.id, 't');
    });

    test('done today and nothing planned: all done without a next session', () {
      final a = _choose([done]);
      expect(a, isA<AllDoneNext>());
      expect((a as AllDoneNext).next, isNull);
    });

    test('done today and a session later today: that session leads', () {
      expect(
        _choose([done, _session('later', fromNow: 120)]),
        isA<UpcomingNext>(),
      );
    });

    test('nothing done today and a session on a later day: that session', () {
      final a = _choose([_session('t', fromNow: 24 * 60)]);
      expect(a, isA<UpcomingNext>());
    });

    test('done today, a later day planned, no study times: still all done', () {
      expect(
        _choose([done, _session('t', fromNow: 24 * 60)], times: false),
        isA<AllDoneNext>(),
      );
    });
  });

  group('a welcome back and the session that includes now', () {
    final m1 = _session('m1', fromNow: -300);
    final m2 = _session('m2', fromNow: -240);

    test('a session whose time includes now leads over the summary', () {
      final current = _session('now', fromNow: -10);
      final a = _choose([m1, m2, current]);
      expect(a, isA<UpcomingNext>());
      expect((a as UpcomingNext).session.id, 'now');
    });

    test('a session that starts exactly now leads too', () {
      final a = _choose([m1, m2, _session('now', fromNow: 0)]);
      expect(a, isA<UpcomingNext>());
    });

    test('a session starting a minute from now does not', () {
      final a = _choose([m1, m2, _session('soon', fromNow: 1)]);
      expect(a, isA<WelcomeBackNext>());
    });

    test('the summary carries the task Study now would start', () {
      final a = _choose([m1, m2], tasks: [_task('a'), _task('b')]);
      expect((a as WelcomeBackNext).task.id, 'a');
    });
  });

  group('overdue tasks that still need planning', () {
    final overdue = [_task('a', date: '2026-10-01')];
    List<String> need(List<StudySession> sessions, {List<Task>? tasks}) => [
      for (final t in overdueNeedingPlan(
        tasks ?? overdue,
        sessions,
        nowUtcMs: _now,
      ))
        t.id,
    ];

    test('fully planned (60 of 60): none', () {
      expect(need([_session('p', fromNow: 60, minutes: 60)]), isEmpty);
    });

    test('planned in two pieces that add up: none', () {
      expect(
        need([
          _session('p1', fromNow: 60, minutes: 30),
          _session('p2', fromNow: 120, minutes: 30),
        ]),
        isEmpty,
      );
    });

    test('partly planned (30 of 60): needs planning', () {
      expect(need([_session('p', fromNow: 60, minutes: 30)]), ['a']);
    });

    test('unplanned: needs planning', () {
      expect(need([]), ['a']);
    });

    test('one of each: only the one needing planning counts', () {
      final tasks = [
        _task('a', date: '2026-10-01'),
        _task('b', date: '2026-10-02'),
        _task('c', date: '2026-10-03'),
      ];
      final sessions = [
        _session('pa', task: 'a', fromNow: 60, minutes: 60),
        _session('pb', task: 'b', fromNow: 60, minutes: 20),
      ];
      expect(need(sessions, tasks: tasks), ['b', 'c']);
    });

    test('a missed planned session is not planned time', () {
      expect(need([_session('m', fromNow: -120, minutes: 60)]), ['a']);
    });

    test('a skipped session is not planned time', () {
      expect(
        need([
          _session(
            's',
            fromNow: 60,
            minutes: 60,
            status: SessionStatus.skipped,
            actual: 0,
          ),
        ]),
        ['a'],
      );
    });

    test('studied time counts against what remains', () {
      // 40 of 60 studied: 20 remain; a 20-minute session covers it.
      final studied = _session(
        'c',
        fromNow: -100,
        status: SessionStatus.completed,
        actual: 40,
      );
      expect(need([studied, _session('p', fromNow: 60, minutes: 20)]), isEmpty);
      expect(need([studied]), ['a']);
    });

    test('a session of another task does not cover it', () {
      expect(need([_session('p', task: 'b', fromNow: 60, minutes: 60)]), ['a']);
    });
  });

  group('a parked session (planned, pinned, studied time kept)', () {
    StudySession parked({int fromNow = -120, String task = 'a'}) => _session(
      'park',
      task: task,
      fromNow: fromNow,
      startedAt: _t0.subtract(const Duration(minutes: 200)),
      accumulated: 600,
    );

    test('before its end it is an upcoming session', () {
      final a = _choose([parked(fromNow: -10)]);
      expect(a, isA<UpcomingNext>());
    });

    test('exactly at its end it is still upcoming; a millisecond later it '
        'shows as paused', () {
      final p = parked(fromNow: -50); // ends exactly now
      expect(_choose([p]), isA<UpcomingNext>());
      expect(_choose([p], now: _now + 1), isA<PausedNext>());
    });

    test('after its end it is a paused session, never slipped', () {
      final a = _choose([parked()]);
      expect(a, isA<PausedNext>());
      expect((a as PausedNext).session.id, 'park');
      expect(isParkedPastEnd(parked(), _now), isTrue);
      expect(isParkedPastEnd(parked(fromNow: -10), _now), isFalse);
    });

    test('with two missed sessions it still leads over the welcome back', () {
      final a = _choose([
        parked(),
        _session('m1', fromNow: -300),
        _session('m2', fromNow: -240),
      ]);
      expect(a, isA<PausedNext>());
    });

    test('a real paused session wins over it', () {
      final paused = _session(
        'paused',
        status: SessionStatus.paused,
        startedAt: _t0,
        accumulated: 60,
      );
      final a = _choose([parked(), paused]);
      expect((a as PausedNext).session.id, 'paused');
    });

    test('the session of a completed task does not lead', () {
      final a = _choose([parked(task: 'gone')]);
      expect(a, isNot(isA<PausedNext>()));
    });

    test('its row says Paused, a missed one says Missed', () {
      expect(TodaySectionsCopy.status(parked(), _now), 'Paused');
      expect(
        TodaySectionsCopy.status(_session('m', fromNow: -300), _now),
        'Missed',
      );
      expect(TodaySectionsCopy.status(parked(fromNow: -10), _now), 'Planned');
    });
  });

  group('overdue: a session being studied covers its remaining length', () {
    final overdue = [_task('a', date: '2026-10-01')]; // 60 minutes
    List<String> need(List<StudySession> sessions) => [
      for (final t in overdueNeedingPlan(overdue, sessions, nowUtcMs: _now))
        t.id,
    ];
    StudySession running(int planned, {int agoMin = 10, int extraSec = 0}) =>
        _session(
          'r',
          fromNow: -agoMin,
          minutes: planned,
          status: SessionStatus.active,
          startedAt: _t0.subtract(Duration(minutes: agoMin)),
          segment: _t0.subtract(Duration(minutes: agoMin, seconds: -extraSec)),
        );
    StudySession paused(int planned, {int seconds = 600}) => _session(
      'p',
      fromNow: -30,
      minutes: planned,
      status: SessionStatus.paused,
      startedAt: _t0.subtract(const Duration(minutes: 30)),
      accumulated: seconds,
    );
    StudySession parkedS(int planned, {int seconds = 1200}) => _session(
      'k',
      fromNow: -120,
      minutes: planned,
      startedAt: _t0.subtract(const Duration(minutes: 200)),
      accumulated: seconds,
    );

    test('active: exactly enough (60 planned, 10 studied, 50 left to do)', () {
      expect(need([running(60)]), isEmpty);
    });

    test('active: one minute short (59 planned)', () {
      expect(need([running(59)]), ['a']);
    });

    test('paused: exactly enough and one minute short', () {
      expect(need([paused(60)]), isEmpty);
      expect(need([paused(59)]), ['a']);
    });

    test('parked, end passed: it covers nothing', () {
      // 20 of 60 studied: 40 to do.
      expect(need([parkedS(60)]), ['a']);
      // It ends this very minute.
      expect(need([parkedS(120)]), ['a']);
    });

    test('parked, not ended yet: what is left of it covers', () {
      // 121 planned ends in a minute with 101 left; 40 are still to do.
      expect(need([parkedS(121)]), isEmpty);
    });

    test(
      'rounding: 10 min 59 s studied counts as 10, like the effort does',
      () {
        expect(need([paused(60, seconds: 659)]), isEmpty);
        expect(need([paused(59, seconds: 659)]), ['a']);
      },
    );

    test('over its planned length: it covers nothing more', () {
      // 45 of 30 planned studied: 15 to do, 0 left in the session.
      expect(need([paused(30, seconds: 2700)]), ['a']);
    });

    test('with planned sessions: the sum decides (20 left + 30 = 50)', () {
      expect(
        need([running(30), _session('n', fromNow: 120, minutes: 30)]),
        isEmpty,
      );
    });

    test('with planned sessions: one minute short still needs planning', () {
      final ahead = _session('n', fromNow: 120, minutes: 29);
      expect(need([running(30), ahead]), ['a']);
    });

    test('a session that was completed or skipped covers nothing', () {
      final done = _session(
        'c',
        fromNow: -100,
        status: SessionStatus.completed,
        actual: 0,
      );
      expect(need([done]), ['a']);
    });
  });
}
