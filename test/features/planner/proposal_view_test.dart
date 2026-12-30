import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/planner/domain/proposal_view.dart';
import 'package:semester_os/features/planner/domain/upcoming_agenda.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/fake_zones.dart';
import '../../support/plan_ui.dart';

int at(ZoneConverter zone, String date, int hour, [int minute = 0]) =>
    zone.toInstant(CivilDateTime(CivilDate.parse(date), hour * 60 + minute));

ProposalView viewOf(
  ZoneConverter zone, {
  List<(String, int, int)> added = const [],
  List<(String, int, int, int)> moved = const [],
  List<(String, int, int)> removed = const [],
  List<(String, int, int)> unchanged = const [],
  int weekStartDay = DateTime.monday,
}) => buildProposalView(
  handmadeProposal(
    zone: zone,
    added: added,
    moved: moved,
    removed: removed,
    unchanged: unchanged,
  ),
  zone: zone,
  weekStartDay: weekStartDay,
);

void main() {
  group('weekStartOf', () {
    test('Monday and Sunday weeks, including Sunday itself', () {
      // Sun 1 Nov 2026.
      final sunday = CivilDate.parse('2026-11-01');
      expect(
        weekStartOf(sunday, DateTime.monday),
        CivilDate.parse('2026-10-26'),
      );
      expect(weekStartOf(sunday, DateTime.sunday), sunday);
      // Mon 26 Oct is its own start for a Monday week and the day after the
      // start for a Sunday week.
      final monday = CivilDate.parse('2026-10-26');
      expect(weekStartOf(monday, DateTime.monday), monday);
      expect(
        weekStartOf(monday, DateTime.sunday),
        CivilDate.parse('2026-10-25'),
      );
    });

    test('across the year boundary', () {
      expect(
        weekStartOf(CivilDate.parse('2027-01-01'), DateTime.monday),
        CivilDate.parse('2026-12-28'),
      );
    });
  });

  group('week groups', () {
    final manilaZone = manila();

    test('sessions land in their week; counts and span follow', () {
      final view = viewOf(
        manilaZone,
        added: [
          ('a', at(manilaZone, '2026-10-13', 18), 60),
          ('a', at(manilaZone, '2026-10-14', 18), 60),
          ('b', at(manilaZone, '2026-10-27', 18), 60),
        ],
      );
      expect(view.weeks.map((w) => w.start.toIso()), [
        '2026-10-12',
        '2026-10-26',
      ]);
      expect(view.weeks.map((w) => w.sessionCount), [2, 1]);
      expect(view.sessionCount, 3);
      expect(view.weekSpan, 3, reason: 'a week with no sessions still counts');
      expect(view.added, 3);
    });

    test('a removed session sits in the week it was in and is not counted', () {
      final view = viewOf(
        manilaZone,
        added: [('a', at(manilaZone, '2026-10-20', 18), 60)],
        removed: [('a', at(manilaZone, '2026-10-13', 18), 60)],
      );
      expect(view.weeks, hasLength(2));
      final first = view.weeks.first;
      expect(first.items.single.kind, ChangeKind.removed);
      expect(first.sessionCount, 0);
      expect(first.removedCount, 1);
      expect(view.sessionCount, 1);
      expect(view.weekSpan, 1, reason: 'span counts proposed sessions only');
      expect(view.removed, 1);
    });

    test('a moved session keeps where it was', () {
      final from = at(manilaZone, '2026-10-13', 18);
      final to = at(manilaZone, '2026-10-14', 19);
      final view = viewOf(manilaZone, moved: [('a', from, to, 60)]);
      final item = view.weeks.single.items.single;
      expect(item.kind, ChangeKind.moved);
      expect(item.start, CivilDateTime(CivilDate.parse('2026-10-14'), 19 * 60));
      expect(
        item.movedFrom,
        CivilDateTime(CivilDate.parse('2026-10-13'), 18 * 60),
      );
    });

    test('a Sunday week start groups Sunday with the days after it', () {
      final view = viewOf(
        manilaZone,
        weekStartDay: DateTime.sunday,
        added: [
          ('a', at(manilaZone, '2026-10-18', 18), 60), // Sunday
          ('a', at(manilaZone, '2026-10-24', 18), 60), // Saturday
          ('a', at(manilaZone, '2026-10-25', 18), 60), // Sunday
        ],
      );
      expect(view.weeks.map((w) => w.start.toIso()), [
        '2026-10-18',
        '2026-10-25',
      ]);
      expect(view.weeks.first.sessionCount, 2);
    });

    test('an empty proposal has no weeks, no span and nothing to accept', () {
      final view = viewOf(manilaZone);
      expect(view.weeks, isEmpty);
      expect(view.weekSpan, 0);
      expect(view.hasNothing, isTrue);
      expect(view.canAccept, isFalse);
    });

    test('only removals can be accepted and are not "nothing"', () {
      final view = viewOf(
        manilaZone,
        removed: [('a', at(manilaZone, '2026-10-13', 18), 60)],
      );
      expect(view.canAccept, isTrue);
      expect(view.hasNothing, isFalse);
      expect(view.weekSpan, 0);
    });

    test('items inside a week are in time order, whatever their kind', () {
      final view = viewOf(
        manilaZone,
        added: [('a', at(manilaZone, '2026-10-15', 18), 60)],
        unchanged: [('b', at(manilaZone, '2026-10-13', 18), 60)],
        removed: [('c', at(manilaZone, '2026-10-14', 18), 60)],
      );
      expect(view.weeks.single.items.map((i) => i.taskId), ['b', 'c', 'a']);
    });
  });

  group('wall times across a daylight-saving change (America/New_York)', () {
    final ny = newYork();

    test(
      'autumn: Fri 30 Oct 18:00 EDT and Sun 1 Nov 18:00 EST are both 18:00',
      () {
        // Clocks go back on Sunday 1 Nov 2026 at 02:00.
        final fri = at(ny, '2026-10-30', 18);
        final sun = at(ny, '2026-11-01', 18);
        expect(
          sun - fri,
          49 * Duration.millisecondsPerHour,
          reason: 'the instants are 49 real hours apart',
        );
        final view = viewOf(ny, added: [('a', fri, 60), ('a', sun, 60)]);
        final week = view.weeks.single;
        expect(week.start, CivilDate.parse('2026-10-26'));
        expect(week.end, CivilDate.parse('2026-11-01'));
        expect(week.items.map((i) => PlanCopy.when(i)), [
          'Fri 30 Oct, 18:00\u2060–\u206019:00 · 1 h',
          'Sun 1 Nov, 18:00\u2060–\u206019:00 · 1 h',
        ]);
      },
    );

    test(
      'spring: Sat 7 Mar 18:00 EST and Mon 9 Mar 18:00 EDT are both 18:00',
      () {
        final sat = at(ny, '2026-03-07', 18);
        final mon = at(ny, '2026-03-09', 18);
        expect(mon - sat, 47 * Duration.millisecondsPerHour);
        final view = viewOf(ny, added: [('a', sat, 60), ('a', mon, 60)]);
        expect(view.weeks.map((w) => w.start.toIso()), [
          '2026-03-02',
          '2026-03-09',
        ]);
        expect(
          view.weeks.expand((w) => w.items).map((i) => i.start.minuteOfDay),
          [18 * 60, 18 * 60],
        );
      },
    );

    test('a session across the fall-back hour is 2 real hours long', () {
      // 00:30 EDT on Sun 1 Nov, 120 real minutes later is 01:30 EST.
      final start = at(ny, '2026-11-01', 0, 30);
      final view = viewOf(ny, added: [('a', start, 120)]);
      final item = view.weeks.single.items.single;
      expect(item.minutes, 120);
      expect(item.start.minuteOfDay, 30);
      expect(item.end.minuteOfDay, 90, reason: '01:30 EST on the wall clock');
    });
  });

  group('month and year boundaries', () {
    final manilaZone = manila();

    test('a week from late December into January keeps its dates', () {
      final view = viewOf(
        manilaZone,
        added: [
          ('a', at(manilaZone, '2026-12-29', 18), 60),
          ('a', at(manilaZone, '2026-12-31', 23, 30), 60),
          ('a', at(manilaZone, '2027-01-01', 9), 60),
          ('a', at(manilaZone, '2027-01-05', 18), 60),
        ],
      );
      expect(view.weeks.map((w) => w.start.toIso()), [
        '2026-12-28',
        '2027-01-04',
      ]);
      final first = view.weeks.first;
      expect(first.end, CivilDate.parse('2027-01-03'));
      expect(first.items.map(PlanCopy.when), [
        'Tue 29 Dec, 18:00\u2060–\u206019:00 · 1 h',
        'Thu 31 Dec, 23:30\u2060–\u206000:30 · 1 h',
        'Fri 1 Jan, 09:00\u2060–\u206010:00 · 1 h',
      ]);
      expect(view.weekSpan, 2);
    });

    test('the week heading carries both years, then a single other year', () {
      final view = viewOf(
        manilaZone,
        added: [
          ('a', at(manilaZone, '2026-12-29', 18), 60),
          ('a', at(manilaZone, '2027-01-12', 18), 60),
        ],
      );
      final today = CivilDate.parse('2026-12-07');
      expect(
        PlanCopy.weekLabel(view.weeks.first, today, DateTime.monday),
        'Mon 28 Dec 2026 to Sun 3 Jan 2027',
      );
      expect(
        PlanCopy.weekLabel(view.weeks.last, today, DateTime.monday),
        'Mon 11 Jan 2027 to Sun 17 Jan 2027',
      );
    });

    test(
      'a week inside the current year has no year, "This week" and "Next week" '
      'have names',
      () {
        final view = viewOf(
          manilaZone,
          added: [
            ('a', at(manilaZone, '2026-10-13', 18), 60),
            ('a', at(manilaZone, '2026-10-20', 18), 60),
            ('a', at(manilaZone, '2026-10-29', 18), 60),
          ],
        );
        final today = CivilDate.parse('2026-10-12');
        expect(
          [
            for (final w in view.weeks)
              PlanCopy.weekHeader(w, today, DateTime.monday),
          ],
          [
            'This week · 1 session',
            'Next week · 1 session',
            'Mon 26 Oct to Sun 1 Nov · 1 session',
          ],
        );
      },
    );

    test('a month boundary inside a week', () {
      final view = viewOf(
        manilaZone,
        added: [
          ('a', at(manilaZone, '2026-10-30', 18), 60),
          ('a', at(manilaZone, '2026-11-02', 18), 60),
        ],
      );
      expect(view.weeks.map((w) => w.start.toIso()), [
        '2026-10-26',
        '2026-11-02',
      ]);
    });
  });

  group('copy', () {
    final z = manila();

    test('summary line follows UX_FLOWS §6', () {
      final item = sched.UnscheduledItem(
        taskKey: 'a',
        minutes: 60,
        reason: sched.UnscheduledReason.notEnoughTime,
      );
      final proposal = handmadeProposal(
        zone: z,
        added: [
          for (var d = 0; d < 24; d++)
            ('a', at(z, '2026-10-12', 0) + d * 3600000, 60),
        ],
        unscheduled: [item, item],
        warnings: [const sched.DeadlineAtRisk('a', 60)],
      );
      final view = buildProposalView(proposal, zone: z, weekStartDay: 1);
      expect(
        PlanCopy.summary(view),
        "24 sessions over 1 week · 2 tasks don't fit · 1 deadline at risk",
      );
    });

    test('singular forms', () {
      final proposal = handmadeProposal(
        zone: z,
        added: [('a', at(z, '2026-10-13', 18), 60)],
        unscheduled: [
          sched.UnscheduledItem(
            taskKey: 'a',
            minutes: 30,
            reason: sched.UnscheduledReason.notEnoughTime,
          ),
        ],
      );
      expect(
        PlanCopy.summary(buildProposalView(proposal, zone: z, weekStartDay: 1)),
        "1 session over 1 week · 1 task doesn't fit",
      );
    });

    test('nothing to schedule', () {
      expect(PlanCopy.summary(viewOf(z)), 'Nothing to schedule');
    });

    test('the change line lists only what changed', () {
      final view = viewOf(
        z,
        added: [('a', at(z, '2026-10-13', 18), 60)],
        removed: [('b', at(z, '2026-10-13', 20), 60)],
        unchanged: [('c', at(z, '2026-10-14', 18), 60)],
      );
      expect(PlanCopy.changes(view), '1 added · 1 removed · 1 unchanged');
      expect(PlanCopy.changes(viewOf(z)), isNull);
    });

    test('"Why here?" renders the first two reasons only', () {
      expect(
        PlanCopy.why(const [
          sched.DeadlineSoonReason(2),
          sched.HighPriorityReason(),
          sched.FitsBeforeDeadlineReason(),
        ]),
        'Due in 2 days · High priority',
      );
      expect(PlanCopy.why(const [sched.DeadlineSoonReason(0)]), 'Due today');
      expect(PlanCopy.why(const [sched.DeadlineSoonReason(1)]), 'Due tomorrow');
      expect(
        PlanCopy.why(const [sched.SplitLargeTaskReason(2, 3)]),
        'Part 2 of 3',
      );
      expect(PlanCopy.why(const []), 'Fits your study times');
    });

    test('every conflict and unscheduled reason has a label', () {
      for (final kind in sched.PinnedConflictKind.values) {
        expect(
          PlanCopy.conflictLabel(sched.PinnedConflict('s', kind)),
          isNotEmpty,
        );
      }
      for (final reason in sched.UnscheduledReason.values) {
        expect(
          PlanCopy.unscheduledLabel(
            sched.UnscheduledItem(
              taskKey: 'a',
              minutes: 10,
              reason: reason,
              plannedLaterFrom: sched.CivilDate(2026, 10, 19),
            ),
          ),
          isNotEmpty,
        );
      }
    });
  });

  group('upcomingAgenda', () {
    final z = manila();

    StudySession session(
      String id,
      int startMs,
      int minutes, {
      SessionStatus status = SessionStatus.planned,
    }) => StudySession(
      id: id,
      taskId: 't',
      plannedStart: DateTime.fromMillisecondsSinceEpoch(startMs, isUtc: true),
      plannedEnd: DateTime.fromMillisecondsSinceEpoch(
        startMs + minutes * 60000,
        isUtc: true,
      ),
      status: status,
      isPinned: false,
      isAdHoc: false,
      startedAt: null,
      endedAt: null,
      segmentStartedAt: null,
      accumulatedSeconds: 0,
      actualMinutes: null,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    test('keeps what is ahead, by local day and time; drops history', () {
      final now = at(z, '2026-10-12', 12);
      final days = upcomingAgenda(
        [
          session('past', at(z, '2026-10-12', 9), 60),
          session('endsNow', at(z, '2026-10-12', 11), 60),
          session(
            'done',
            at(z, '2026-10-13', 9),
            60,
            status: SessionStatus.completed,
          ),
          session(
            'skipped',
            at(z, '2026-10-13', 10),
            60,
            status: SessionStatus.skipped,
          ),
          session('later', at(z, '2026-10-13', 18), 60),
          session('sooner', at(z, '2026-10-13', 16), 60),
          session(
            'active',
            at(z, '2026-10-12', 11, 30),
            60,
            status: SessionStatus.active,
          ),
        ],
        nowUtcMs: now,
        zone: z,
      );
      expect(
        [
          for (final d in days)
            '${d.date.toIso()}: ${d.sessions.map((s) => s.id).join(',')}',
        ],
        ['2026-10-12: active', '2026-10-13: sooner,later'],
      );
    });

    test('groups by the local day, not the UTC day', () {
      // 23:30 UTC on the 12th is 07:30 on the 13th in Manila.
      final start = DateTime.utc(2026, 10, 12, 23, 30).millisecondsSinceEpoch;
      final days = upcomingAgenda(
        [session('a', start, 60)],
        nowUtcMs: start - 3600000,
        zone: z,
      );
      expect(days.single.date, CivilDate.parse('2026-10-13'));
    });

    test('no sessions, no days', () {
      expect(upcomingAgenda(const [], nowUtcMs: 0, zone: z), isEmpty);
    });
  });
}
