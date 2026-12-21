import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/validation.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/availability/data/availability_repository.dart';
import 'package:semester_os/features/availability/domain/availability.dart';

import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/scripted_dates.dart' show at;

StudyWindowInput win(int day, int start, int end, {bool on = true}) =>
    StudyWindowInput(
      dayOfWeek: day,
      startMinute: start,
      endMinute: end,
      isEnabled: on,
    );

const monday = DateTime.monday;
const tuesday = DateTime.tuesday;
const saturday = DateTime.saturday;

/// Fails the third window it inserts, as a full disk would.
class _FailsOnThird extends AvailabilityRepository {
  _FailsOnThird(super.db, {required super.clock});

  int inserts = 0;

  @override
  Future<StudyWindow> insertWindowInTransaction(StudyWindowInput input) async {
    if (++inserts == 3) throw const DatabaseWriteFailure();
    return super.insertWindowInTransaction(input);
  }
}

void main() {
  late PlanHarness h;
  setUp(() => h = PlanHarness());

  Future<List<FieldIssue>> refused(Future<Object?> attempt) async {
    try {
      await attempt;
    } on InvalidInputFailure catch (f) {
      return f.issues;
    }
    fail('expected InvalidInputFailure');
  }

  Future<List<(int, int, int)>> stored() async => [
    for (final w in await h.availability.windows())
      (w.dayOfWeek, w.startMinute, w.endMinute),
  ];

  group('study time ranges', () {
    test('end before start and end equal to start are refused', () async {
      for (final (start, end) in [(at(18), at(17)), (at(18), at(18))]) {
        final issues = await refused(
          h.availability.addWindow(win(monday, start, end)),
        );
        expect(issues.single.field, StudyWindowInput.endMinuteField);
        expect(issues.single.kind, IssueKind.outOfRange);
      }
      expect(await stored(), isEmpty);
    });

    test('across midnight is refused: the end is before the start', () async {
      final issues = await refused(
        h.availability.addWindow(win(monday, at(22), at(1))),
      );
      expect(issues.single.field, StudyWindowInput.endMinuteField);
      expect(await stored(), isEmpty);
    });

    test('15 minutes is the shortest; 14 is refused', () async {
      await h.availability.addWindow(win(monday, at(18), at(18, 15)));
      expect(await stored(), [(monday, at(18), at(18, 15))]);
      final issues = await refused(
        h.availability.addWindow(win(tuesday, at(18), at(18, 14))),
      );
      expect(issues, [
        const FieldIssue(
          StudyWindowInput.endMinuteField,
          IssueKind.tooShort,
          limit: AppLimits.studyWindowMinMinutes,
        ),
      ]);
      expect(AppLimits.studyWindowMinMinutes, 15);
    });

    test('runs up to 23:59 and to midnight (24:00)', () async {
      await h.availability.addWindow(win(monday, at(22), at(23, 59)));
      await h.availability.addWindow(win(tuesday, at(22), 1440));
      expect(await stored(), [
        (monday, at(22), at(23, 59)),
        (tuesday, at(22), 1440),
      ]);
      final issues = await refused(
        h.availability.addWindow(win(saturday, at(22), 1441)),
      );
      expect(issues.single.field, StudyWindowInput.endMinuteField);
    });

    test(
      'overlapping is refused; touching is fine; identical is refused',
      () async {
        await h.availability.addWindow(win(monday, at(18), at(19)));
        // touching on either side
        await h.availability.addWindow(win(monday, at(19), at(20)));
        await h.availability.addWindow(win(monday, at(17), at(18)));
        expect(await stored(), [
          (monday, at(17), at(18)),
          (monday, at(18), at(19)),
          (monday, at(19), at(20)),
        ]);
        for (final (start, end) in [
          (at(18), at(19)), // identical
          (at(18, 30), at(19, 30)), // overlaps two
          (at(16, 30), at(17, 15)), // overlaps by 15 at the front
          (at(19, 45), at(20, 30)), // overlaps by 15 at the back
          (at(18, 15), at(18, 45)), // inside another
          (at(16), at(21)), // around all of them
        ]) {
          final issues = await refused(
            h.availability.addWindow(win(monday, start, end)),
          );
          expect(
            issues.single,
            const FieldIssue(
              StudyWindowInput.endMinuteField,
              IssueKind.overlaps,
            ),
            reason: '$start-$end',
          );
        }
        // another day is never in the way
        await h.availability.addWindow(win(tuesday, at(18), at(19)));
        expect((await stored()).length, 4);
      },
    );

    test('a day takes six study times; the seventh is refused', () async {
      for (var i = 0; i < AppLimits.studyWindowsPerDayMax; i++) {
        await h.availability.addWindow(
          win(monday, at(8 + i * 2), at(9 + i * 2)),
        );
      }
      expect((await stored()).length, 6);
      final issues = await refused(
        h.availability.addWindow(win(monday, at(21), at(22))),
      );
      expect(issues, [
        const FieldIssue(
          StudyWindowInput.dayOfWeekField,
          IssueKind.tooMany,
          limit: 6,
        ),
      ]);
      expect(AppLimits.studyWindowsPerDayMax, 6);
      expect((await stored()).length, 6);
      // a full day can still be edited
      final first = (await h.availability.windows()).first;
      await h.availability.updateWindow(
        first.id,
        win(monday, at(8), at(8, 45)),
      );
      expect((await stored()).first, (monday, at(8), at(8, 45)));
    });

    test(
      'an edit may overlap its own old range, but not a neighbour',
      () async {
        final a = await h.availability.addWindow(win(monday, at(18), at(19)));
        await h.availability.addWindow(win(monday, at(20), at(21)));
        await h.availability.updateWindow(
          a.id,
          win(monday, at(17), at(19, 30)),
        );
        final issues = await refused(
          h.availability.updateWindow(a.id, win(monday, at(18), at(20, 30))),
        );
        expect(issues.single.kind, IssueKind.overlaps);
        expect(await stored(), [
          (monday, at(17), at(19, 30)),
          (monday, at(20), at(21)),
        ]);
      },
    );

    test('a deleted window no longer blocks its time', () async {
      final a = await h.availability.addWindow(win(monday, at(18), at(19)));
      await h.availability.deleteWindow(a.id);
      await h.availability.addWindow(win(monday, at(18), at(20)));
      expect(await stored(), [(monday, at(18), at(20))]);
    });

    test('Undo of a delete refuses to bring back an overlap', () async {
      final a = await h.availability.addWindow(win(monday, at(18), at(19)));
      final undo = await h.availability.deleteWindow(a.id);
      await h.availability.addWindow(win(monday, at(18, 30), at(20)));
      await expectLater(undo.undo(), throwsA(isA<InvalidInputFailure>()));
      expect(await stored(), [(monday, at(18, 30), at(20))]);
    });

    test('Undo after the clock moved a day still restores it', () async {
      final a = await h.availability.addWindow(win(monday, at(18), at(19)));
      final undo = await h.availability.deleteWindow(a.id);
      h.advance(const Duration(days: 1, hours: 3));
      expect(await undo.undo(), isTrue);
      expect(await stored(), [(monday, at(18), at(19))]);
    });
  });

  group('copy a day', () {
    Future<void> seedMonday() async {
      await h.availability.addWindow(win(monday, at(9), at(10)));
      await h.availability.addWindow(win(monday, at(18), at(21)));
    }

    test('onto empty days', () async {
      await seedMonday();
      final undo = await h.availability.copyDay(
        from: monday,
        to: [1, 2, 3, 4, 5],
      );
      expect(undo, isNotNull);
      final rows = await stored();
      for (var d = 1; d <= 5; d++) {
        expect(rows.where((r) => r.$1 == d), [
          (d, at(9), at(10)),
          (d, at(18), at(21)),
        ]);
      }
      expect(rows.length, 10);
    });

    test('replaces what the days had, and Undo puts it all back', () async {
      await seedMonday();
      await h.availability.addWindow(win(tuesday, at(7), at(8)));
      await h.availability.addWindow(win(3, at(12), at(13)));
      final before = await fullDump(h.db);
      final undo = await h.availability.copyDay(
        from: monday,
        to: [1, 2, 3, 4, 5],
      );
      expect((await stored()).where((r) => r.$1 == tuesday), [
        (tuesday, at(9), at(10)),
        (tuesday, at(18), at(21)),
      ], reason: 'the old 07:00 window is gone');
      expect(await undo!.undo(), isTrue);
      expect(await stored(), [
        (monday, at(9), at(10)),
        (monday, at(18), at(21)),
        (tuesday, at(7), at(8)),
        (3, at(12), at(13)),
      ]);
      // the live rows are what they were; only tombstones and stamps differ
      expect(
        before['availability']!.length,
        lessThan((await fullDump(h.db))['availability']!.length),
      );
    });

    test(
      'a weekend day can be the source; it fills Monday to Friday only',
      () async {
        await h.availability.addWindow(win(saturday, at(10), at(16)));
        await h.availability.copyDay(from: saturday, to: [1, 2, 3, 4, 5]);
        expect([for (final r in await stored()) r.$1], [1, 2, 3, 4, 5, 6]);
      },
    );

    test(
      'a day that already matches is left alone; nothing changed returns null',
      () async {
        await seedMonday();
        await h.availability.copyDay(from: monday, to: [2]);
        final dump = await fullDump(h.db);
        expect(await h.availability.copyDay(from: monday, to: [2]), isNull);
        expect(
          await fullDump(h.db),
          dump,
          reason: 'not even DataVersion moved',
        );
      },
    );

    test('an empty source is refused and changes nothing', () async {
      await h.availability.addWindow(win(tuesday, at(7), at(8)));
      final dump = await fullDump(h.db);
      final issues = await refused(
        h.availability.copyDay(from: monday, to: [2, 3]),
      );
      expect(issues.single.kind, IssueKind.required);
      expect(await fullDump(h.db), dump);
    });

    test('a bad weekday is refused', () async {
      await seedMonday();
      await refused(h.availability.copyDay(from: monday, to: [0, 9]));
    });

    test('a failure part way leaves everything unchanged', () async {
      final repo = _FailsOnThird(h.db, clock: h.clock);
      await repo.addWindow(win(monday, at(9), at(10)));
      await repo.addWindow(win(tuesday, at(7), at(8))); // inserts: 1, 2
      repo.inserts = 0;
      final dump = await fullDump(h.db);
      await expectLater(
        repo.copyDay(from: monday, to: [2, 3, 4]),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(repo.inserts, 3, reason: 'two rows were written before it failed');
      expect(
        await fullDump(h.db),
        dump,
        reason: 'every table, DataVersion too',
      );
    });
  });

  group('busy times', () {
    BusyTimeInput busy(String date, int start, int end, {String? note}) =>
        BusyTimeInput(
          date: CivilDate.parse(date),
          startMinute: start,
          endMinute: end,
          note: note,
        );

    test('a past date and today are both kept', () async {
      await h.availability.addBusyTime(busy('2020-02-29', at(9), at(10)));
      await h.availability.addBusyTime(busy('2026-10-13', at(9), at(10)));
      expect(
        [for (final b in await h.availability.busyTimes()) b.date.toIso()],
        ['2020-02-29', '2026-10-13'],
      );
    });

    test('keeps 02:30 civil on both daylight saving days', () async {
      for (final date in [
        '2026-03-08',
        '2026-11-01',
        '2026-03-29',
        '2026-10-25',
      ]) {
        await h.availability.addBusyTime(busy(date, at(2, 30), at(3, 30)));
      }
      for (final b in await h.availability.busyTimes()) {
        expect((b.startMinute, b.endMinute), (at(2, 30), at(3, 30)));
      }
    });

    test('lists across a year boundary in date order', () async {
      await h.availability.addBusyTime(busy('2027-01-01', at(0), at(1)));
      await h.availability.addBusyTime(busy('2026-12-31', at(23), 1440));
      expect(
        [
          for (final b in await h.availability.busyTimes())
            (b.date.toIso(), b.startMinute, b.endMinute),
        ],
        [('2026-12-31', at(23), 1440), ('2027-01-01', 0, 60)],
      );
    });

    test('a note of 200 characters is kept; 201 is refused', () async {
      await h.availability.addBusyTime(
        busy('2026-10-20', at(9), at(10), note: 'n' * 200),
      );
      final issues = await refused(
        h.availability.addBusyTime(
          busy('2026-10-20', at(11), at(12), note: 'n' * 201),
        ),
      );
      expect(issues, [
        const FieldIssue(
          BusyTimeInput.noteField,
          IssueKind.tooLong,
          limit: AppLimits.exceptionNoteMax,
        ),
      ]);
      expect((await h.availability.busyTimes()).length, 1);
    });

    test('a busy time over a whole study window and over another busy time are both allowed', () async {
      await h.availability.addWindow(win(DateTime.tuesday, at(18), at(19)));
      await h.availability.addBusyTime(busy('2026-10-20', at(17), at(20)));
      await h.availability.addBusyTime(busy('2026-10-20', at(18), at(19)));
      expect((await h.availability.busyTimes()).length, 2);
      expect((await h.availability.windows()).length, 1, reason: 'window kept');
    });

    test('end before start is refused', () async {
      final issues = await refused(
        h.availability.addBusyTime(busy('2026-10-20', at(10), at(9))),
      );
      expect(issues.single.field, BusyTimeInput.endMinuteField);
    });
  });

  group('persistence', () {
    test(
      'study times and busy times survive reopening the database file',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'availability_restart',
        );
        addTearDown(() => dir.delete(recursive: true));
        final file = File(p.join(dir.path, 'app.db'));
        final clock = Clock.fixed(DateTime.utc(2026, 10, 13));

        final first = AppDatabase.file(file);
        final repo = AvailabilityRepository(first, clock: clock);
        await repo.addWindow(win(monday, at(18), at(21)));
        await repo.addWindow(win(saturday, at(10), 1440));
        await repo.addBusyTime(
          BusyTimeInput(
            date: CivilDate.parse('2026-12-31'),
            startMinute: at(23),
            endMinute: 1440,
            note: 'New Year',
          ),
        );
        await first.close();

        final second = AppDatabase.file(file);
        addTearDown(second.close);
        final reopened = AvailabilityRepository(second, clock: clock);
        expect(
          [
            for (final w in await reopened.windows())
              (w.dayOfWeek, w.startMinute, w.endMinute),
          ],
          [(monday, at(18), at(21)), (saturday, at(10), 1440)],
        );
        final busy = (await reopened.busyTimes()).single;
        expect(busy.date.toIso(), '2026-12-31');
        expect(busy.note, 'New Year');
      },
    );
  });

  group('wall time', () {
    test('a time-zone change keeps 18:00 as 18:00', () async {
      // The same stored 18:00-21:00 plans at 18:00 on the wall clock in every
      // zone, daylight saving or not: it is a minute of the day, not an instant.
      for (final (name, zone) in [
        ('Manila', manila()),
        ('New York', newYork()),
        ('London', london()),
        ('Sydney', sydney()),
      ]) {
        final z = PlanHarness(zone: zone, now: '2026-10-13 00:00');
        await z.availability.addWindow(win(DateTime.tuesday, at(18), at(21)));
        await z.addTask('Essay', date: '2026-10-20', estimate: 60);
        final session = (await z.service.generate()).result.sessions.first;
        final start = zone.fromInstant(session.startUtcMs);
        expect(start.date.toIso(), '2026-10-13', reason: name);
        expect(start.minuteOfDay, at(18), reason: name);
        final row = await z.db
            .customSelect('SELECT start_minute, end_minute FROM availability')
            .getSingle();
        expect(row.read<int>('start_minute'), 1080, reason: name);
        expect(row.read<int>('end_minute'), 1260, reason: name);
      }
    });
  });
}
