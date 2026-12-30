import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/domain/validation.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/availability/domain/availability.dart';

import '../../support/plan_harness.dart';

void main() {
  late PlanHarness h;
  setUp(() => h = PlanHarness());

  group('study windows', () {
    test('add, list in weekday then start order, update', () async {
      final late = await h.availability.addWindow(
        const StudyWindowInput(
          dayOfWeek: 2,
          startMinute: 18 * 60,
          endMinute: 21 * 60,
        ),
      );
      await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 1, startMinute: 600, endMinute: 660),
      );
      await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 2, startMinute: 480, endMinute: 540),
      );

      final listed = await h.availability.windows();
      expect(
        [for (final w in listed) (w.dayOfWeek, w.startMinute)],
        [(1, 600), (2, 480), (2, 1080)],
      );
      expect(listed.every((w) => w.isEnabled), isTrue);

      final updated = await h.availability.updateWindow(
        late.id,
        const StudyWindowInput(
          dayOfWeek: 2,
          startMinute: 1000,
          endMinute: 1440,
          isEnabled: false,
        ),
      );
      expect(updated.endMinute, 1440, reason: 'a window may run to midnight');
      expect(updated.isEnabled, isFalse);
    });

    test(
      'refuses every bad value before writing, listing each field',
      () async {
        Future<List<FieldIssue>> issuesOf(StudyWindowInput input) async {
          try {
            await h.availability.addWindow(input);
          } on InvalidInputFailure catch (f) {
            return f.issues;
          }
          fail('expected InvalidInputFailure');
        }

        expect(
          await issuesOf(
            const StudyWindowInput(dayOfWeek: 0, startMinute: 0, endMinute: 60),
          ),
          [const FieldIssue('dayOfWeek', IssueKind.outOfRange, limit: 7)],
        );
        expect(
          (await issuesOf(
            const StudyWindowInput(dayOfWeek: 8, startMinute: 0, endMinute: 60),
          )).single.field,
          'dayOfWeek',
        );
        // end must be after start
        expect(
          (await issuesOf(
            const StudyWindowInput(
              dayOfWeek: 1,
              startMinute: 60,
              endMinute: 60,
            ),
          )).single.field,
          'endMinute',
        );
        // a window cannot start at 1440, and cannot end past it
        final both = await issuesOf(
          const StudyWindowInput(
            dayOfWeek: 1,
            startMinute: 1440,
            endMinute: 1441,
          ),
        );
        expect([for (final i in both) i.field], ['startMinute', 'endMinute']);
        expect(
          (await issuesOf(
            const StudyWindowInput(
              dayOfWeek: 1,
              startMinute: -1,
              endMinute: 60,
            ),
          )).single.field,
          'startMinute',
        );
        expect(await h.availability.windows(), isEmpty);
      },
    );

    test('accepts the boundary values 0 and 1440', () async {
      final w = await h.availability.addWindow(
        const StudyWindowInput(
          dayOfWeek: 7,
          startMinute: 0,
          endMinute: AppLimits.minutesPerDay,
        ),
      );
      expect((w.startMinute, w.endMinute), (0, 1440));
      final last = await h.availability.addWindow(
        const StudyWindowInput(
          dayOfWeek: 1,
          startMinute: 1425,
          endMinute: 1440,
        ),
      );
      expect((last.startMinute, last.endMinute), (1425, 1440));
    });

    test('delete hides the window, Undo brings back only it', () async {
      final a = await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 1, startMinute: 0, endMinute: 60),
      );
      final b = await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 2, startMinute: 0, endMinute: 60),
      );
      final token = await h.availability.deleteWindow(a.id);
      expect([for (final w in await h.availability.windows()) w.id], [b.id]);

      expect(await token.undo(), isTrue);
      expect(
        {for (final w in await h.availability.windows()) w.id},
        {a.id, b.id},
      );
      expect(await token.undo(), isFalse, reason: 'undo runs once');
    });

    test(
      'update and delete of a deleted or unknown window: not found',
      () async {
        final a = await h.availability.addWindow(
          const StudyWindowInput(dayOfWeek: 1, startMinute: 0, endMinute: 60),
        );
        await h.availability.deleteWindow(a.id);
        const input = StudyWindowInput(
          dayOfWeek: 1,
          startMinute: 0,
          endMinute: 90,
        );
        await expectLater(
          h.availability.updateWindow(a.id, input),
          throwsA(isA<NotFoundFailure>()),
        );
        await expectLater(
          h.availability.deleteWindow(a.id),
          throwsA(isA<NotFoundFailure>()),
        );
        await expectLater(
          h.availability.updateWindow('nope', input),
          throwsA(isA<NotFoundFailure>()),
        );
      },
    );

    test('every change bumps DataVersion', () async {
      var version = await dataVersionOf(h.db);
      final w = await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 1, startMinute: 0, endMinute: 60),
      );
      expect(await dataVersionOf(h.db), greaterThan(version));
      version = await dataVersionOf(h.db);
      await h.availability.updateWindow(
        w.id,
        const StudyWindowInput(dayOfWeek: 1, startMinute: 0, endMinute: 90),
      );
      expect(await dataVersionOf(h.db), greaterThan(version));
      version = await dataVersionOf(h.db);
      await h.availability.deleteWindow(w.id);
      expect(await dataVersionOf(h.db), greaterThan(version));
    });

    test('watchWindows emits again after a change', () async {
      final emissions = <int>[];
      final sub = h.availability.watchWindows().listen(
        (w) => emissions.add(w.length),
      );
      await pumpEventQueue();
      await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 1, startMinute: 0, endMinute: 60),
      );
      await pumpEventQueue();
      await sub.cancel();
      expect(emissions, [0, 1]);
    });
  });

  group('busy times', () {
    BusyTimeInput busy({
      String date = '2026-10-14',
      int start = 840,
      int end = 930,
      String? note,
    }) => BusyTimeInput(
      date: CivilDate.parse(date),
      startMinute: start,
      endMinute: end,
      note: note,
    );

    test('add keeps the civil date and minutes, trims the note', () async {
      final b = await h.availability.addBusyTime(busy(note: '  Dentist  '));
      expect(b.date, CivilDate.parse('2026-10-14'));
      expect((b.startMinute, b.endMinute), (840, 930));
      expect(b.note, 'Dentist');
      final blank = await h.availability.addBusyTime(busy(note: '   '));
      expect(blank.note, isNull, reason: 'a blank note is "no note"');
    });

    test('list is ordered by date then start', () async {
      await h.availability.addBusyTime(busy(date: '2026-10-15', start: 60));
      await h.availability.addBusyTime(busy(date: '2026-10-14', start: 900));
      await h.availability.addBusyTime(busy(date: '2026-10-14', start: 100));
      expect(
        [
          for (final b in await h.availability.busyTimes())
            (b.date.toIso(), b.startMinute),
        ],
        [('2026-10-14', 100), ('2026-10-14', 900), ('2026-10-15', 60)],
      );
    });

    test('refuses bad minutes and a note over the limit', () async {
      await expectLater(
        h.availability.addBusyTime(busy(start: 100, end: 100)),
        throwsA(isA<InvalidInputFailure>()),
      );
      await expectLater(
        h.availability.addBusyTime(busy(start: 0, end: 1441)),
        throwsA(isA<InvalidInputFailure>()),
      );
      await expectLater(
        h.availability.addBusyTime(
          busy(note: 'x' * (AppLimits.exceptionNoteMax + 1)),
        ),
        throwsA(
          isA<InvalidInputFailure>().having(
            (f) => f.issues.single,
            'issue',
            const FieldIssue(
              'note',
              IssueKind.tooLong,
              limit: AppLimits.exceptionNoteMax,
            ),
          ),
        ),
      );
      // exactly at the limit is fine
      await h.availability.addBusyTime(
        busy(note: 'x' * AppLimits.exceptionNoteMax),
      );
      expect(await h.availability.busyTimes(), hasLength(1));
    });

    test('update, delete and Undo', () async {
      final b = await h.availability.addBusyTime(busy());
      final updated = await h.availability.updateBusyTime(
        b.id,
        busy(date: '2026-10-16', start: 0, end: 1440),
      );
      expect(updated.date.toIso(), '2026-10-16');
      final token = await h.availability.deleteBusyTime(b.id);
      expect(await h.availability.busyTimes(), isEmpty);
      await token.undo();
      expect(await h.availability.busyTimes(), hasLength(1));
      await expectLater(
        h.availability.updateBusyTime('nope', busy()),
        throwsA(isA<NotFoundFailure>()),
      );
    });

    test('changes bump DataVersion', () async {
      final before = await dataVersionOf(h.db);
      final b = await h.availability.addBusyTime(busy());
      await h.availability.deleteBusyTime(b.id);
      expect(await dataVersionOf(h.db), greaterThanOrEqualTo(before + 2));
    });
  });
}
