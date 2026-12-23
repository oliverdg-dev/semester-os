import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/insights/domain/insights_figures.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../support/domain_builders.dart';
import '../../support/fake_zones.dart';

final _today = CivilDate.parse('2026-10-14'); // a Wednesday

DateTime _at(ZoneConverter zone, String date, int hour, [int minute = 0]) =>
    DateTime.fromMillisecondsSinceEpoch(
      zone.toInstant(CivilDateTime(CivilDate.parse(date), hour * 60 + minute)),
      isUtc: true,
    );

final _manila = manila();

/// Manila wall time.
DateTime at(String date, int hour, [int minute = 0]) =>
    _at(_manila, date, hour, minute);

StudySession session(
  String id,
  DateTime start, {
  int minutes = 60,
  String task = 'a',
  SessionStatus status = SessionStatus.planned,
  int? actual,
  DateTime? startedAt,
  int accumulated = 0,
  bool adHoc = false,
  bool pinned = false,
}) => domainSession(
  id,
  task: task,
  start: start,
  end: start.add(Duration(minutes: minutes)),
  status: status,
  actual: actual,
  startedAt: startedAt,
  accumulated: accumulated,
  adHoc: adHoc,
  pinned: pinned,
);

LastSevenDays week(
  List<StudySession> sessions, {
  List<Task> tasks = const [],
  ZoneConverter? zone,
  CivilDate? today,
  DateTime? now,
}) => lastSevenDays(
  tasks,
  sessions,
  today: today ?? _today,
  nowUtcMs: (now ?? at('2026-10-14', 12)).millisecondsSinceEpoch,
  zone: zone ?? _manila,
);

/// (date, planned, studied) of the days that have anything.
List<(String, int, int)> nonZero(LastSevenDays w) => [
  for (final d in w.days)
    if (d.planned != 0 || d.studied != 0)
      (d.date.toIso(), d.planned, d.studied),
];

Subject subject(String id, String name) => Subject(
  id: id,
  name: name,
  courseCode: null,
  colorIndex: 0,
  createdAt: epoch,
  updatedAt: epoch,
);

TaskListItem item(
  String id, {
  Subject? of,
  int estimate = 60,
  bool completed = false,
  int tracked = 0,
  String date = '2026-10-30',
  TaskType type = TaskType.assignment,
}) {
  final t = domainTask(
    id,
    estimate: estimate,
    completed: completed,
    date: date,
  );
  return TaskListItem(
    task: Task(
      id: t.id,
      subjectId: of?.id,
      title: t.title,
      description: null,
      type: type,
      deadline: t.deadline,
      estimatedMinutes: estimate,
      priority: t.priority,
      gradeWeightPct: null,
      status: t.status,
      completedAt: t.completedAt,
      createdAt: t.createdAt,
      updatedAt: t.updatedAt,
    ),
    subject: of,
    trackedMinutes: tracked,
  );
}

void main() {
  group('last seven days', () {
    test('empty data: seven zero days ending today, nothing studied', () {
      final w = week(const []);
      expect(w.days.map((d) => d.date.toIso()), [
        '2026-10-08',
        '2026-10-09',
        '2026-10-10',
        '2026-10-11',
        '2026-10-12',
        '2026-10-13',
        '2026-10-14',
      ]);
      expect((w.plannedMinutes, w.studiedMinutes), (0, 0));
      expect(hasStudied(const []), isFalse);
    });

    test('skipped with 0 is planned but not studied', () {
      final s = [
        session(
          's',
          at('2026-10-10', 18),
          status: SessionStatus.skipped,
          actual: 0,
        ),
      ];
      expect(nonZero(week(s)), [('2026-10-10', 60, 0)]);
      expect(hasStudied(s), isFalse);
    });

    test('skipped with studied minutes counts them', () {
      final s = [
        session(
          's',
          at('2026-10-10', 18),
          status: SessionStatus.skipped,
          actual: 25,
        ),
      ];
      expect(nonZero(week(s)), [('2026-10-10', 60, 25)]);
      expect(hasStudied(s), isTrue);
    });

    test('planned on the planned day, studied on the day it started', () {
      final s = [
        session(
          's',
          at('2026-10-12', 18),
          status: SessionStatus.completed,
          actual: 40,
          startedAt: at('2026-10-13', 9),
        ),
      ];
      expect(nonZero(week(s)), [('2026-10-12', 60, 0), ('2026-10-13', 0, 40)]);
    });

    test('across midnight counts whole on the day it began', () {
      final s = [
        session(
          's',
          at('2026-10-12', 23, 30),
          status: SessionStatus.completed,
          actual: 55,
          startedAt: at('2026-10-12', 23, 30),
        ),
      ];
      expect(nonZero(week(s)), [('2026-10-12', 60, 55)]);
    });

    test('the window: first and last minute in, one outside each side out', () {
      final s = [
        session(
          'out-before',
          at('2026-10-07', 23, 59),
          status: SessionStatus.completed,
          actual: 1,
        ),
        session(
          'first',
          at('2026-10-08', 0),
          minutes: 30,
          status: SessionStatus.completed,
          actual: 2,
        ),
        session(
          'last',
          at('2026-10-14', 23, 59),
          minutes: 45,
          status: SessionStatus.completed,
          actual: 4,
        ),
        session(
          'out-after',
          at('2026-10-15', 0),
          status: SessionStatus.completed,
          actual: 8,
        ),
      ];
      final w = week(s);
      expect(nonZero(w), [('2026-10-08', 30, 2), ('2026-10-14', 45, 4)]);
      expect((w.plannedMinutes, w.studiedMinutes), (75, 6));
      // Ever studied, even when it is outside the window.
      expect(hasStudied([s.first]), isTrue);
    });

    test(
      'missed and paused are planned; parked and live time is not studied yet',
      () {
        final s = [
          session('missed', at('2026-10-13', 8)),
          session(
            'parked',
            at('2026-10-13', 10),
            accumulated: 1200,
            startedAt: at('2026-10-13', 10),
            pinned: true,
          ),
          session(
            'paused',
            at('2026-10-13', 12),
            status: SessionStatus.paused,
            accumulated: 600,
            startedAt: at('2026-10-13', 12),
          ),
        ];
        expect(nonZero(week(s)), [('2026-10-13', 180, 0)]);
      },
    );

    test('ad-hoc time is studied but never planned', () {
      final s = [
        session(
          's',
          at('2026-10-13', 8),
          adHoc: true,
          pinned: true,
          status: SessionStatus.completed,
          actual: 35,
        ),
      ];
      expect(nonZero(week(s)), [('2026-10-13', 0, 35)]);
    });

    test('a completed task: pinned sessions still ahead are not planned', () {
      final done = [domainTask('a', completed: true)];
      final now = at('2026-10-14', 12);
      final s = [
        session('past', at('2026-10-14', 8), pinned: true),
        session('at-now', now, minutes: 10, pinned: true),
        session('ahead', at('2026-10-14', 18), pinned: true),
      ];
      expect(nonZero(week(s, tasks: done, now: now)), [('2026-10-14', 60, 0)]);
      // The same rows of an open task are all planned.
      expect(nonZero(week(s, tasks: [domainTask('a')], now: now)), [
        ('2026-10-14', 130, 0),
      ]);
    });

    test('New York days: the short and the long one keep real minutes', () {
      final zone = newYork();
      // Fall back, 1 Nov 2026: 00:30 to 01:30 (first) is 60 real minutes.
      final fall = [
        session(
          's',
          _at(zone, '2026-11-01', 0, 30),
          minutes: 150,
          status: SessionStatus.completed,
          actual: 150,
        ),
      ];
      expect(
        nonZero(week(fall, zone: zone, today: CivilDate.parse('2026-11-01'))),
        [('2026-11-01', 150, 150)],
      );
      // Spring forward, 14 March 2027: the window still has seven dates.
      final spring = week(
        [
          session(
            's',
            _at(zone, '2027-03-14', 23, 59),
            status: SessionStatus.completed,
            actual: 5,
          ),
        ],
        zone: zone,
        today: CivilDate.parse('2027-03-14'),
      );
      expect(spring.days.first.date.toIso(), '2027-03-08');
      expect(spring.days.last.studied, 5);
    });

    test('a zone change moves a session to the local day of the new zone', () {
      // 12 Oct 22:00 UTC: 13 Oct 06:00 in Manila, 12 Oct 18:00 in New York.
      final s = [
        session(
          's',
          DateTime.utc(2026, 10, 12, 22),
          status: SessionStatus.completed,
          actual: 30,
        ),
      ];
      expect(nonZero(week(s)), [('2026-10-13', 60, 30)]);
      expect(nonZero(week(s, zone: newYork())), [('2026-10-12', 60, 30)]);
      expect(nonZero(week(s, zone: fixedOffset(const Duration(hours: -10)))), [
        ('2026-10-12', 60, 30),
      ]);
    });
  });

  group('workload by subject', () {
    final math = subject('m', 'math');
    final art = subject('b', 'Art');
    final now = at('2026-10-14', 12);

    List<(String?, int, int)> load(
      List<TaskListItem> items,
      List<StudySession> sessions,
    ) => [
      for (final w in workloadBySubject(
        items,
        sessions,
        nowUtcMs: now.millisecondsSinceEpoch,
      ))
        (w.subject?.name, w.scheduledMinutes, w.unplannedMinutes),
    ];

    test('empty data', () => expect(load(const [], const []), isEmpty));

    test('scheduled and unplanned are separate, per subject and none', () {
      expect(
        load(
          [
            item('a', of: math, estimate: 200),
            item('b', of: art, estimate: 30),
            item('c', estimate: 45),
            item('done', of: art, completed: true, estimate: 999),
          ],
          [
            session('1', at('2026-10-15', 9), task: 'a'),
            session('2', at('2026-10-16', 9), task: 'done', pinned: true),
            // Missed: covers nothing and is not upcoming.
            session('3', at('2026-10-13', 9), task: 'b'),
            // Of a deleted task.
            session('4', at('2026-10-16', 9), task: 'gone'),
          ],
        ),
        [('math', 60, 140), (null, 0, 45), ('Art', 0, 30)],
      );
    });

    test('a session not yet ended is scheduled, a missed one unplanned', () {
      List<(String?, int, int)> startedAgo(int minutes) => load(
        [item('a')],
        [session('1', now.subtract(Duration(minutes: minutes)))],
      );
      expect(startedAgo(0), [(null, 60, 0)]);
      expect(startedAgo(1), [(null, 60, 0)]);
      expect(startedAgo(60), [(null, 60, 0)]);
      expect(startedAgo(61), [(null, 0, 60)]);
    });

    test(
      'a parked session ahead counts what is left; a live one is in neither',
      () {
        expect(
          load(
            [item('a', estimate: 90)],
            [
              session(
                '1',
                at('2026-10-15', 9),
                accumulated: 1200,
                startedAt: at('2026-10-14', 9),
                pinned: true,
              ),
            ],
          ),
          [(null, 40, 30)],
        );
        expect(
          load(
            [item('a', estimate: 60)],
            [
              session(
                '1',
                at('2026-10-14', 11, 30),
                status: SessionStatus.paused,
                accumulated: 600,
                startedAt: at('2026-10-14', 11, 30),
              ),
            ],
          ),
          isEmpty,
        );
      },
    );

    test('ties: by name ignoring case, no subject last', () {
      expect(
        load([
          item('c'),
          item('a', of: math),
          item('b', of: art),
        ], const []).map((w) => w.$1),
        ['Art', 'math', null],
      );
    });
  });

  group('deadline concentration', () {
    DeadlineConcentration run(
      List<Task> tasks, {
      int start = DateTime.monday,
    }) => deadlineConcentration(tasks, today: _today, weekStartDay: start);

    List<(String, int)> weeks(DeadlineConcentration c) => [
      for (final w in c.weeks) (w.firstDay.toIso(), w.count),
    ];

    final tasks = [
      domainTask('late', date: '2026-10-13'),
      domainTask('today', date: '2026-10-14'),
      domainTask('sat', date: '2026-10-17'),
      domainTask('sun', date: '2026-10-18'),
      domainTask('mon', date: '2026-10-19'),
      domainTask('done', date: '2026-10-19', completed: true),
    ];

    test('week start Monday', () {
      expect(weeks(run(tasks)), [('2026-10-12', 3), ('2026-10-19', 1)]);
    });
    test('week start Sunday', () {
      expect(weeks(run(tasks, start: DateTime.sunday)), [
        ('2026-10-11', 2),
        ('2026-10-18', 2),
      ]);
    });
    test('week start Saturday', () {
      expect(weeks(run(tasks, start: DateTime.saturday)), [
        ('2026-10-10', 1),
        ('2026-10-17', 3),
      ]);
    });
    test('overdue is its own group; due today is not overdue', () {
      expect(run(tasks).overdue.map((t) => t.id), ['late']);
    });
    test('busiest: only a week ahead of every other, never overdue', () {
      // Two weeks of two: neither is the busiest.
      final tie = run(tasks, start: DateTime.sunday);
      expect((tie.busiest, tie.mostInOneWeek), (null, 2));
      final one = run(tasks, start: DateTime.saturday);
      expect(one.busiest!.firstDay.toIso(), '2026-10-17');
      expect(run([domainTask('late', date: '2026-10-01')]).busiest, isNull);
      expect(run(const []).weeks, isEmpty);
      expect(run(const []).mostInOneWeek, 0);
    });
  });

  test('the next change: midnight, a session end or a pinned start', () {
    final zone = OffsetZoneConverter((_) => Duration.zero);
    final now = DateTime.utc(2026, 10, 13, 12);
    int next(List<StudySession> sessions) => nextFiguresChangeUtcMs(
      sessions,
      nowUtcMs: now.millisecondsSinceEpoch,
      zone: zone,
    );
    StudySession at(int hour, {bool pinned = false}) => domainSession(
      'a',
      start: DateTime.utc(2026, 10, 13, hour),
      end: DateTime.utc(2026, 10, 13, hour + 1),
      pinned: pinned,
    );
    expect(next([]), DateTime.utc(2026, 10, 14).millisecondsSinceEpoch);
    expect(
      next([at(14)]),
      DateTime.utc(2026, 10, 13, 15).millisecondsSinceEpoch,
    );
    expect(
      next([at(14, pinned: true)]),
      DateTime.utc(2026, 10, 13, 14).millisecondsSinceEpoch + 1,
    );
  });

  test('estimate vs actual: completed with tracked time, per type', () {
    final figures = estimateVsActual([
      item(
        'q',
        type: TaskType.quiz,
        completed: true,
        estimate: 90,
        tracked: 60,
      ),
      item('a', completed: true, estimate: 120, tracked: 150),
      item('b', completed: true, estimate: 60, tracked: 1),
      item('zero', completed: true, estimate: 500),
      item('open', estimate: 500, tracked: 30),
    ]);
    expect(
      [
        for (final f in figures)
          (f.type, f.count, f.estimatedMinutes, f.trackedMinutes),
      ],
      [(TaskType.assignment, 2, 180, 151), (TaskType.quiz, 1, 90, 60)],
    );
    expect(estimateVsActual(const []), isEmpty);
  });

  test('weekly review: today..today+6, overdue apart, week start', () {
    WeeklyReview review(int start) => weeklyReview(
      [
        domainTask('late', date: '2026-10-13'),
        domainTask('g', date: '2026-10-20'),
        domainTask('today', date: '2026-10-14'),
        domainTask('h', date: '2026-10-21'),
        domainTask('done', date: '2026-10-15', completed: true),
      ],
      const [],
      today: _today,
      nowUtcMs: at('2026-10-14', 12).millisecondsSinceEpoch,
      zone: _manila,
      weekStartDay: start,
    );
    final w = review(DateTime.wednesday);
    expect(w.comingUp.map((t) => t.id), ['today', 'g']);
    expect(w.overdue.map((t) => t.id), ['late']);
    expect(w.isWeekStart, isTrue);
    expect(review(DateTime.monday).isWeekStart, isFalse);
  });
}
