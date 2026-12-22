import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/dashboard/domain/next_action.dart';
import 'package:semester_os/features/planner/domain/plan_days.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/domain_builders.dart';
import '../../support/fake_zones.dart';

CivilDate _d(String iso) => CivilDate.parse(iso);

/// A session between two local wall times of [zone].
StudySession _local(
  String id,
  String startDate,
  int startMinute,
  String endDate,
  int endMinute, {
  required ZoneConverter zone,
  SessionStatus status = SessionStatus.planned,
}) => domainSession(
  id,
  start: DateTime.fromMillisecondsSinceEpoch(
    zone.toInstant(CivilDateTime(_d(startDate), startMinute)),
    isUtc: true,
  ),
  end: DateTime.fromMillisecondsSinceEpoch(
    zone.toInstant(CivilDateTime(_d(endDate), endMinute)),
    isUtc: true,
  ),
  status: status,
);

void main() {
  group('weekStartOf', () {
    // Wed 14 Oct 2026.
    final wed = _d('2026-10-14');
    test('Monday start: the Monday before', () {
      expect(weekStartOf(wed, DateTime.monday), _d('2026-10-12'));
    });
    test('Sunday start: the Sunday before', () {
      expect(weekStartOf(wed, DateTime.sunday), _d('2026-10-11'));
    });
    test('Saturday start: the Saturday before', () {
      expect(weekStartOf(wed, DateTime.saturday), _d('2026-10-10'));
    });
    test('the first day of the week is its own week start', () {
      for (var start = 1; start <= 7; start++) {
        final first = weekStartOf(wed, start);
        expect(first.weekday, start);
        expect(weekStartOf(first, start), first);
        expect(first.addDays(6).isBefore(wed), isFalse);
      }
    });
    test('a Sunday belongs to the week that began the Monday before', () {
      expect(weekStartOf(_d('2026-10-18'), DateTime.monday), _d('2026-10-12'));
    });
    test('across a year and a leap day', () {
      expect(weekStartOf(_d('2027-01-01'), DateTime.monday), _d('2026-12-28'));
      expect(weekStartOf(_d('2028-03-01'), DateTime.monday), _d('2028-02-28'));
    });
    test('daysFrom lists consecutive days across a month end', () {
      expect(daysFrom(_d('2026-10-30'), 4), [
        _d('2026-10-30'),
        _d('2026-10-31'),
        _d('2026-11-01'),
        _d('2026-11-02'),
      ]);
    });
  });

  group('daySlices', () {
    final manilaZone = manila();

    test('a session inside one day is one slice with its wall start', () {
      final s = _local(
        'a',
        '2026-10-13',
        960,
        '2026-10-13',
        1020,
        zone: manilaZone,
      );
      final slices = daySlices([s], _d('2026-10-13'), manilaZone);
      expect(slices, hasLength(1));
      expect(slices.single.startMinute, 960);
      expect(slices.single.minutes, 60);
      expect(slices.single.continuesFromPrevious, isFalse);
      expect(slices.single.continuesToNext, isFalse);
      expect(daySlices([s], _d('2026-10-12'), manilaZone), isEmpty);
      expect(daySlices([s], _d('2026-10-14'), manilaZone), isEmpty);
    });

    test('a session across midnight is a part on each day', () {
      final s = _local(
        'a',
        '2026-10-13',
        23 * 60,
        '2026-10-14',
        60,
        zone: manilaZone,
      );
      final first = daySlices([s], _d('2026-10-13'), manilaZone).single;
      final second = daySlices([s], _d('2026-10-14'), manilaZone).single;
      expect((first.startMinute, first.minutes), (23 * 60, 60));
      expect(first.continuesToNext, isTrue);
      expect(first.continuesFromPrevious, isFalse);
      expect((second.startMinute, second.minutes), (0, 60));
      expect(second.continuesFromPrevious, isTrue);
      expect(second.continuesToNext, isFalse);
      expect(daySlices([s], _d('2026-10-12'), manilaZone), isEmpty);
      expect(daySlices([s], _d('2026-10-15'), manilaZone), isEmpty);
    });

    test('ending exactly at midnight stays on its day; starting at midnight '
        'belongs to the new day', () {
      final ends = _local(
        'e',
        '2026-10-13',
        22 * 60,
        '2026-10-14',
        0,
        zone: manilaZone,
      );
      expect(daySlices([ends], _d('2026-10-13'), manilaZone), hasLength(1));
      expect(
        daySlices([ends], _d('2026-10-13'), manilaZone).single.continuesToNext,
        isFalse,
      );
      expect(daySlices([ends], _d('2026-10-14'), manilaZone), isEmpty);
      final starts = _local(
        's',
        '2026-10-14',
        0,
        '2026-10-14',
        60,
        zone: manilaZone,
      );
      expect(daySlices([starts], _d('2026-10-13'), manilaZone), isEmpty);
      expect(daySlices([starts], _d('2026-10-14'), manilaZone), hasLength(1));
    });

    test('a session over several days has a part on each', () {
      final s = _local(
        'a',
        '2026-10-13',
        22 * 60,
        '2026-10-15',
        120,
        zone: manilaZone,
      );
      final parts = [
        for (final d in daysFrom(_d('2026-10-12'), 5))
          daySlices([s], d, manilaZone).length,
      ];
      expect(parts, [0, 1, 1, 1, 0]);
      final middle = daySlices([s], _d('2026-10-14'), manilaZone).single;
      expect(middle.minutes, 1440);
      expect(middle.continuesFromPrevious && middle.continuesToNext, isTrue);
    });

    test('every status is included and slices sort by start, then longest', () {
      final slices = daySlices(
        [
          _local(
            'late',
            '2026-10-13',
            1000,
            '2026-10-13',
            1030,
            zone: manilaZone,
          ),
          _local(
            'short',
            '2026-10-13',
            900,
            '2026-10-13',
            930,
            zone: manilaZone,
          ),
          _local(
            'long',
            '2026-10-13',
            900,
            '2026-10-13',
            990,
            zone: manilaZone,
            status: SessionStatus.completed,
          ),
        ],
        _d('2026-10-13'),
        manilaZone,
      );
      expect([for (final s in slices) s.session.id], ['long', 'short', 'late']);
    });

    test('the same instants fall on another day after a time-zone change', () {
      // 16:30 UTC on 13 Oct: 00:30 on the 14th in Manila, 12:30 on the 13th
      // in New York.
      final s = domainSession(
        'a',
        start: DateTime.utc(2026, 10, 13, 16, 30),
        end: DateTime.utc(2026, 10, 13, 17, 30),
      );
      final inManila = daySlices([s], _d('2026-10-14'), manilaZone);
      expect(inManila.single.startMinute, 30);
      expect(daySlices([s], _d('2026-10-13'), manilaZone), isEmpty);
      final ny = newYork();
      expect(daySlices([s], _d('2026-10-14'), ny), isEmpty);
      expect(daySlices([s], _d('2026-10-13'), ny).single.startMinute, 750);
    });

    test('New York spring forward (8 Mar 2026): heights are real time', () {
      final ny = newYork();
      // 01:30 to 03:30 on the wall is one real hour (02:00 never happens).
      final across = _local('x', '2026-03-08', 90, '2026-03-08', 210, zone: ny);
      expect(across.plannedMinutes, 60);
      final slice = daySlices([across], _d('2026-03-08'), ny).single;
      expect((slice.startMinute, slice.minutes), (90, 60));
      // After the gap the wall clock is read as it is.
      final after = _local('y', '2026-03-08', 210, '2026-03-08', 270, zone: ny);
      final later = daySlices([after], _d('2026-03-08'), ny).single;
      expect((later.startMinute, later.minutes), (210, 60));
      // A session over the whole day is 23 hours long.
      final whole = _local('z', '2026-03-08', 0, '2026-03-09', 0, zone: ny);
      expect(daySlices([whole], _d('2026-03-08'), ny).single.minutes, 23 * 60);
      expect(daySlices([whole], _d('2026-03-09'), ny), isEmpty);
    });

    test('New York fall back (1 Nov 2026): the day is 25 hours', () {
      final ny = newYork();
      final whole = _local('z', '2026-11-01', 0, '2026-11-02', 0, zone: ny);
      expect(daySlices([whole], _d('2026-11-01'), ny).single.minutes, 25 * 60);
      // 00:30 EDT to 03:00 EST: 3.5 real hours although the wall says 2.5.
      final across = _local('x', '2026-11-01', 30, '2026-11-01', 180, zone: ny);
      expect(across.plannedMinutes, 210);
      final slice = daySlices([across], _d('2026-11-01'), ny).single;
      expect((slice.startMinute, slice.minutes), (30, 210));
    });

    test('a session across the fall-back midnight keeps both parts', () {
      final ny = newYork();
      // 23:00 on 31 Oct to 02:00 on 1 Nov (EDT) is 3 real hours.
      final s = _local('a', '2026-10-31', 23 * 60, '2026-11-01', 120, zone: ny);
      final first = daySlices([s], _d('2026-10-31'), ny).single;
      final second = daySlices([s], _d('2026-11-01'), ny).single;
      expect(first.minutes + second.minutes, s.plannedMinutes);
      expect(second.startMinute, 0);
    });
  });

  group('daySlices: one day rule with the agenda', () {
    test('a session that began on another day sits where it began', () {
      final z = manila();
      final s = domainSession(
        'a',
        start: DateTime.utc(2026, 10, 13, 8), // Tue 16:00 Manila
        end: DateTime.utc(2026, 10, 13, 9),
        startedAt: DateTime.utc(2026, 10, 14, 2, 5), // Wed 10:05 Manila
        accumulated: 300,
      );
      expect(sessionDay(s, z), _d('2026-10-14'));
      expect(daySlices([s], _d('2026-10-13'), z), isEmpty);
      final wed = daySlices([s], _d('2026-10-14'), z).single;
      expect((wed.startMinute, wed.minutes), (605, 60));
    });

    test('a session that has not begun sits where it is planned', () {
      final z = manila();
      final s = domainSession(
        'a',
        start: DateTime.utc(2026, 10, 13, 8),
        end: DateTime.utc(2026, 10, 13, 9),
      );
      expect(daySlices([s], _d('2026-10-13'), z).single.startMinute, 960);
    });
  });

  group('assignLanes', () {
    final z = manila();
    List<LanedSlice> lanes(List<StudySession> sessions, {int min = 0}) =>
        assignLanes(
          daySlices(sessions, _d('2026-10-13'), z),
          minVisibleMinutes: min,
        );
    StudySession at(String id, int start, int end) =>
        _local(id, '2026-10-13', start, '2026-10-13', end, zone: z);

    test('sessions that do not touch take the whole column', () {
      final l = lanes([at('a', 600, 660), at('b', 700, 760)]);
      expect([for (final s in l) (s.lane, s.lanes)], [(0, 1), (0, 1)]);
      expect(maxLanes(l), 1);
    });

    test('back to back is not an overlap; one minute is', () {
      expect(maxLanes(lanes([at('a', 600, 660), at('b', 660, 720)])), 1);
      expect(maxLanes(lanes([at('a', 600, 661), at('b', 660, 720)])), 2);
    });

    test('two overlapping sessions sit side by side', () {
      final l = lanes([at('a', 600, 720), at('b', 660, 700)]);
      expect(
        {for (final s in l) s.slice.session.id: (s.lane, s.lanes)},
        {'a': (0, 2), 'b': (1, 2)},
      );
    });

    test('a chain shares one group and reuses a freed lane', () {
      final l = lanes([
        at('a', 600, 700),
        at('b', 650, 760),
        at('c', 710, 800),
      ]);
      expect(
        {for (final s in l) s.slice.session.id: (s.lane, s.lanes)},
        {'a': (0, 2), 'b': (1, 2), 'c': (0, 2)},
      );
    });

    test('a later group starts again with its own count', () {
      final l = lanes([
        at('a', 600, 700),
        at('b', 650, 700),
        at('c', 800, 860),
      ]);
      expect(l.last.lanes, 1);
      expect(maxLanes(l), 2);
    });

    test('a short session is drawn at least the minimum, which can make it '
        'collide with the next one', () {
      final close = [at('a', 600, 615), at('b', 630, 700)];
      expect(maxLanes(lanes(close)), 1);
      expect(maxLanes(lanes(close, min: 45)), 2);
      expect(maxLanes(lanes(close, min: 30)), 1);
    });

    test('Study now over a planned session: both stay readable', () {
      // An ad-hoc session that runs into the next planned one.
      final l = lanes([at('study-now', 960, 1040), at('planned', 1000, 1060)]);
      expect(l.map((s) => s.lanes), [2, 2]);
      expect(l.map((s) => s.lane).toSet(), {0, 1});
    });

    test('an empty day has one lane', () {
      expect(maxLanes(const []), 1);
    });
  });

  group('gridHourRange', () {
    final z = manila();
    List<DaySlice> slices(List<(int, int)> spans) => daySlices(
      [
        for (final (i, s) in spans.indexed)
          _local('s$i', '2026-10-13', s.$1, '2026-10-13', s.$2, zone: z),
      ],
      _d('2026-10-13'),
      z,
    );

    test('no sessions: 08:00 to 20:00', () {
      expect(gridHourRange(const [], minVisibleMinutes: 45), (
        startHour: 8,
        endHour: 20,
      ));
    });
    test('an early start and a late end widen it', () {
      expect(
        gridHourRange(
          slices([(390, 450), (1275, 1335)]),
          minVisibleMinutes: 45,
        ),
        (startHour: 6, endHour: 23),
      );
    });
    test('a short session is counted at its drawn length', () {
      // 19:50 for 15 minutes is drawn 45 minutes: to 20:35, so 21:00.
      expect(
        gridHourRange(
          slices([(480, 540), (1190, 1205)]),
          minVisibleMinutes: 45,
        ),
        (startHour: 8, endHour: 21),
      );
    });
    test('the hours start at the first session, six where the day allows, two at least', () {
      ({int startHour, int endHour}) of(int from) =>
          gridHourRange(slices([(from, from + 30)]), minVisibleMinutes: 45);
      expect(of(9 * 60 + 30), (startHour: 9, endHour: 20));
      expect(of(18 * 60), (startHour: 18, endHour: 24));
      expect(of(19 * 60), (startHour: 19, endHour: 24));
      expect(of(23 * 60), (startHour: 22, endHour: 24));
      expect(of(23 * 60 + 29), (startHour: 22, endHour: 24));
    });
    test('it never passes 24:00', () {
      expect(
        gridHourRange(slices([(1430, 1439)]), minVisibleMinutes: 45).endHour,
        24,
      );
    });
  });

  group('missedHistory', () {
    final end = DateTime.utc(2026, 10, 13, 10);
    final now = end.millisecondsSinceEpoch;
    StudySession missed(String id, {String task = 'a', int hoursAgo = 0}) =>
        domainSession(
          id,
          task: task,
          start: end.subtract(Duration(hours: hoursAgo + 1)),
          end: end.subtract(Duration(hours: hoursAgo)),
        );
    List<String> history(
      List<StudySession> s,
      int at, {
      Set<String> open = const {'a'},
    }) => [for (final m in missedHistory(s, at, openTaskIds: open)) m.id];

    test('one minute before the end is not missed, one minute after is', () {
      final s = [missed('m')];
      expect(history(s, now - 60000), isEmpty);
      expect(history(s, now), isEmpty);
      expect(history(s, now + 1), ['m']);
      expect(history(s, now + 60000), ['m']);
    });

    test('most recent first', () {
      final s = [
        missed('old', hoursAgo: 48),
        missed('new'),
        missed('mid', hoursAgo: 24),
      ];
      expect(history(s, now + 60000), ['new', 'mid', 'old']);
    });

    test('a parked session is never missed, even long after its end', () {
      final parked = domainSession(
        'p',
        start: end.subtract(const Duration(hours: 1)),
        end: end,
        startedAt: end.subtract(const Duration(minutes: 50)),
        accumulated: 600,
      );
      expect(parked.isParked, isTrue);
      expect(history([parked], now + 3600000 * 24), isEmpty);
    });

    test('active, paused, completed and skipped sessions are not missed', () {
      final started = end.subtract(const Duration(minutes: 50));
      final s = [
        for (final status in [
          SessionStatus.active,
          SessionStatus.paused,
          SessionStatus.completed,
          SessionStatus.skipped,
        ])
          domainSession(
            status.name,
            start: end.subtract(const Duration(hours: 1)),
            end: end,
            status: status,
            startedAt: started,
            segment: status == SessionStatus.active ? started : null,
            actual: 30,
          ),
      ];
      expect(history(s, now + 3600000), isEmpty);
    });

    test('a session of a finished or deleted task is left out', () {
      final s = [
        missed('a1'),
        missed('done', task: 'b'),
        missed('gone', task: 'c'),
      ];
      expect(history(s, now + 60000, open: {'a'}), ['a1']);
    });

    test('it holds what Today counts as slipped, and more', () {
      final slipped = missed('slipped', hoursAgo: 48);
      final answered = missed('answered', hoursAgo: 72);
      // A plan accepted after "answered" ended answers it, not "slipped"
      // (created after its end, and ended before "slipped" ended too).
      final accepted = domainSession(
        'plan',
        start: end.add(const Duration(days: 3)),
        end: end.add(const Duration(days: 3, hours: 1)),
        createdAt: end.subtract(const Duration(hours: 60)),
      );
      final all = [slipped, answered, accepted];
      final unresolved = [
        for (final m in unresolvedMissed(
          all,
          openTaskIds: {'a'},
          nowUtcMs: now + 60000,
        ))
          m.id,
      ];
      final everything = history(all, now + 60000);
      expect(unresolved, ['slipped']);
      expect(everything, containsAll(unresolved));
      expect(everything, contains('answered'));
    });
  });
}
