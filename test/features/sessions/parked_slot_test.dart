import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/sessions/application/session_placement.dart';
import 'package:semester_os/features/sessions/domain/study_now.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';

import '../../support/domain_builders.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/scripted_dates.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// A session set aside with "Pause and switch" keeps its planned slot but is
/// drawn where it began, so every refusal about that time has to name it.
void main() {
  final t0 = DateTime.utc(2026, 10, 13, 10);
  StudySession slot(
    String id,
    int fromMinutes,
    int toMinutes, {
    int studied = 0,
  }) => domainSession(
    id,
    start: t0.add(Duration(minutes: fromMinutes)),
    end: t0.add(Duration(minutes: toMinutes)),
    startedAt: studied > 0 ? t0.subtract(const Duration(hours: 3)) : null,
    accumulated: studied,
  );

  PlacementCheck check(
    List<StudySession> others, {
    int fromMinutes = 0,
    int toMinutes = 60,
  }) => checkPlacement(
    nowUtcMs: 0,
    session: slot('mover', 600, 660),
    startUtcMs: t0.add(Duration(minutes: fromMinutes)).millisecondsSinceEpoch,
    endUtcMs: t0.add(Duration(minutes: toMinutes)).millisecondsSinceEpoch,
    others: others,
    windows: const [],
    busyTimes: const [],
    dailyLimitMinutes: 1000,
    zone: manila(),
  );

  group('which session is named', () {
    test('a parked session holds its planned slot, not where it began', () {
      expect(check([slot('p', 0, 60, studied: 60)]).overlapping?.id, 'p');
    });

    test(
      'several: earliest start, then earliest end, then id, in any order',
      () {
        final sessions = [
          slot('late', 30, 40),
          slot('b', 10, 40),
          slot('a', 10, 40),
          slot('short', 10, 50),
        ];
        for (final order in [sessions, sessions.reversed.toList()]) {
          expect(check(order).overlapping?.id, 'a');
        }
        expect(
          check([slot('long', 10, 50), slot('z', 10, 40)]).overlapping?.id,
          'z',
        );
      },
    );

    test('a parked slot that has passed holds nothing from its end on', () {
      final past = slot('p', -120, -60, studied: 60);
      expect(check([past]).blockedByOverlap, isFalse);
      expect(
        check([past], fromMinutes: -60, toMinutes: 0).blockedByOverlap,
        isFalse,
        reason: 'touching is not overlapping',
      );
      // And "Study now" never shortens or removes it.
      expect(
        planOverlapActions(
          start: t0.subtract(const Duration(minutes: 90)),
          end: t0,
          sessions: [past],
        ),
        isEmpty,
      );
    });

    test('a range names the end day when it is not the following one', () {
      CivilDateTime on(String date, int hour) =>
          CivilDateTime(CivilDate.parse(date), hour * 60);
      String range(String end) =>
          PlanCopy.sessionRange(on('2026-12-31', 14), on(end, 15));
      expect(range('2026-12-31'), '14:00\u2060–\u206015:00');
      expect(range('2027-01-01'), '14:00\u2060–\u206015:00, next day');
      expect(range('2027-01-02'), '14:00 to Sat 2 Jan, 15:00');
    });

    test('a missing or empty title still reads', () {
      for (final title in [null, '']) {
        expect(
          SessionCopy.overlaps(title, 'x'),
          'That overlaps a deleted task, x.',
        );
        expect(
          SessionCopy.overlapsParked(title, 'x'),
          'A deleted task was set aside and still holds x.',
        );
      }
    });
  });

  group('Edit time', () {
    Future<void> openEdit(
      WidgetTester tester,
      PlanHarness h,
      String id,
      List<int?> picks, {
      double width = 400,
      double height = 900,
      List<String> dates = const [],
    }) async {
      await pumpToday(
        tester,
        h,
        width: width,
        height: height,
        overrides: [
          ScriptedMinutes(picks).override,
          ScriptedDates(dates).override,
        ],
      );
      await pushRoute(
        tester,
        Routes.sessionEdit(Routes.today),
        params: {'id': id},
      );
    }

    Future<void> pick(WidgetTester tester, String field) async {
      final row = find.byWidgetPredicate(
        (w) => w is PickerField && w.label == field,
      );
      final box = find.descendant(of: row, matching: find.byType(InkWell));
      final target = box.evaluate().isEmpty ? row : box.first;
      await tester.ensureVisible(target);
      await tester.pump();
      await tapAndSettle(tester, target);
    }

    /// A session at [hour] today to move, and one for "Reading" studied in
    /// part, whose slot is [hour]:[minute] on [date].
    Future<({String mover, String parked})> setUpParked(
      WidgetTester tester,
      PlanHarness h, {
      String date = '2026-10-13',
      int hour = 19,
      int minute = 0,
      String title = 'Reading',
    }) async {
      final task = await seedEssay(tester, h);
      return seed(tester, () async {
        final other = await h.addTask(title, date: '2026-10-20');
        final mover = await h.addSession(task, date, 16, 0);
        final parked = await h.addSession(
          other.id,
          date,
          hour,
          minute,
          pinned: true,
          startedAt: h.instant('2026-10-13', 14),
          accumulatedSeconds: 600,
        );
        return (mover: mover.id, parked: parked.id);
      });
    }

    Finder error(String text) => find.text('$text (SEM-SESSION-003)');

    testWidgets('names the parked session and its slot, and Save writes '
        'nothing', (tester) async {
      final h = todayHarness();
      final ids = await setUpParked(tester, h);
      await openEdit(tester, h, ids.mover, [19 * 60 + 30, 20 * 60 + 30]);
      final before = await seed(tester, () => fullDump(h.db));
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      final text = error(
        'Reading was set aside and still holds '
        'Tue 13 Oct, 19:00\u2060–\u206020:00.',
      );
      expect(text, findsOneWidget);
      await tapAndSettle(tester, saveButton());
      expect(text, findsOneWidget);
      expect(await seed(tester, () => fullDump(h.db)), before);
    }, variant: bothPlatforms);

    testWidgets('a slot on another day says that day', (tester) async {
      final h = todayHarness();
      final ids = await setUpParked(tester, h, date: '2026-10-15');
      await openEdit(tester, h, ids.mover, [19 * 60, 20 * 60]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(
        error(
          'Reading was set aside and still holds '
          'Thu 15 Oct, 19:00\u2060–\u206020:00.',
        ),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('a slot across midnight says the next day', (tester) async {
      final h = todayHarness();
      final ids = await setUpParked(tester, h, hour: 23, minute: 30);
      await openEdit(tester, h, ids.mover, [23 * 60 + 45, 60]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(
        error(
          'Reading was set aside and still holds '
          'Tue 13 Oct, 23:30\u2060–\u206000:30, next day.',
        ),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('a session not set aside is named without that reason', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await seed(tester, () async {
        await h.addSession(task, '2026-10-13', 19, 0);
        return (await h.addSession(task, '2026-10-13', 16, 0)).id;
      });
      await openEdit(tester, h, id, [19 * 60, 20 * 60]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(
        error('That overlaps Essay, Tue 13 Oct, 19:00\u2060–\u206020:00.'),
        findsOneWidget,
      );
      expect(find.textContaining('set aside'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a session that takes the time after the check is named when '
        'Save refuses', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await seed(
        tester,
        () async => (await h.addSession(task, '2026-10-13', 16, 0)).id,
      );
      await openEdit(tester, h, id, [19 * 60, 20 * 60]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(find.textContaining('SEM-SESSION-003'), findsNothing);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          19,
          0,
          pinned: true,
          startedAt: h.now,
          accumulatedSeconds: 60,
        ),
      );
      await tapAndSettle(tester, saveButton());
      expect(
        error(
          'Essay was set aside and still holds '
          'Tue 13 Oct, 19:00\u2060–\u206020:00.',
        ),
        findsOneWidget,
      );
      expect(
        (await stored(tester, h, id)).plannedStart,
        h.instant('2026-10-13', 16),
      );
    }, variant: bothPlatforms);

    for (final (name, zone, now, began, ended, picked, held) in [
      (
        'ending the next day',
        manila(),
        '2026-10-13 07:00',
        ('2026-10-13', 14, 0),
        ('2026-10-14', 15, 0),
        '2026-10-13',
        'Tue 13 Oct, 14:00\u2060–\u206015:00, next day',
      ),
      (
        'ending days later',
        manila(),
        '2026-10-13 07:00',
        ('2026-10-13', 14, 0),
        ('2026-10-16', 15, 0),
        '2026-10-15',
        'Tue 13 Oct, 14:00 to Fri 16 Oct, 15:00',
      ),
      (
        'ending the next day after the clocks go forward',
        newYork(),
        '2026-03-07 20:00',
        ('2026-03-07', 23, 30),
        ('2026-03-08', 3, 30),
        '2026-03-07',
        'Sat 7 Mar, 23:30\u2060–\u206003:30, next day',
      ),
      (
        'ending days later across the clocks going back',
        newYork(),
        '2026-10-31 16:00',
        ('2026-10-31', 14, 0),
        ('2026-11-02', 0, 30),
        '2026-11-01',
        'Sat 31 Oct, 14:00 to Mon 2 Nov, 00:30',
      ),
    ]) {
      testWidgets('a finished session $name is told with the right days', (
        tester,
      ) async {
        final h = PlanHarness(zone: zone, now: now);
        final task = await seedEssay(tester, h);
        final id = await seed(tester, () async {
          final other = await h.addTask('Reading', date: '2026-12-01');
          await h.addSession(
            other.id,
            began.$1,
            began.$2,
            began.$3,
            status: SessionStatus.completed,
            startedAt: h.instant(began.$1, began.$2, began.$3),
            endedAt: h.instant(ended.$1, ended.$2, ended.$3),
            actualMinutes: 60,
          );
          return (await h.addSession(task, '2026-12-01', 16, 0)).id;
        });
        // 19:00 is inside each repro's held time except the night ones.
        final night = began.$2 == 23;
        await openEdit(
          tester,
          h,
          id,
          night ? [23 * 60 + 45, 45] : [19 * 60, 20 * 60],
          dates: [picked],
        );
        await pick(tester, 'Date');
        await pick(tester, 'Starts');
        await pick(tester, 'Ends');
        expect(error('That overlaps Reading, $held.'), findsOneWidget);
      }, variant: bothPlatforms);
    }

    /// The form showing "Reading" in the way of the picked 19:30-20:30. The
    /// session in the way is parked, or a pinned one nobody started.
    Future<({PlanHarness h, String task, String other})> showingError(
      WidgetTester tester, {
      bool parked = true,
    }) async {
      final h = todayHarness();
      final mine = await seedEssay(tester, h);
      final ids = await seed(tester, () async {
        final reading = await h.addTask('Reading', date: '2026-10-20');
        final mover = await h.addSession(mine, '2026-10-13', 16, 0);
        final other = await h.addSession(
          reading.id,
          '2026-10-13',
          19,
          0,
          pinned: true,
          startedAt: parked ? h.instant('2026-10-13', 14) : null,
          accumulatedSeconds: parked ? 600 : 0,
        );
        return (mover: mover.id, task: reading.id, other: other.id);
      });
      await openEdit(tester, h, ids.mover, [19 * 60 + 30, 20 * 60 + 30]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(find.textContaining('Reading'), findsOneWidget);
      return (h: h, task: ids.task, other: ids.other);
    }

    Future<void> change(
      WidgetTester tester,
      Future<Object?> Function() write,
    ) async {
      await seed(tester, write);
      await settleUi(tester);
    }

    final gone = find.textContaining('SEM-SESSION-003');

    testWidgets('the error goes when the named session is completed', (
      tester,
    ) async {
      final s = await showingError(tester);
      // Completing keeps the time it really ran, 14:00 to now (15:00).
      await change(tester, () => s.h.sessions.complete(s.other));
      expect(gone, findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the error follows the named session when it moves', (
      tester,
    ) async {
      final s = await showingError(tester, parked: false);
      Future<void> move(int hour, int minute) => change(
        tester,
        () => s.h.sessions.updateTime(
          s.other,
          start: s.h.instant('2026-10-13', hour, minute),
          end: s.h.instant('2026-10-13', hour + 1, minute),
        ),
      );
      await move(20, 0);
      expect(
        error('That overlaps Reading, Tue 13 Oct, 20:00\u2060–\u206021:00.'),
        findsOneWidget,
      );
      await move(17, 0);
      expect(gone, findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the error goes when the named session is removed', (
      tester,
    ) async {
      final s = await showingError(tester, parked: false);
      await change(tester, () => s.h.sessions.remove(s.other));
      expect(gone, findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the error takes the new name, then goes with the task', (
      tester,
    ) async {
      final s = await showingError(tester);
      await change(
        tester,
        () => s.h.db.customUpdate(
          "UPDATE tasks SET title = 'Notes' WHERE title = 'Reading'",
          updates: {s.h.db.tasks},
        ),
      );
      expect(find.textContaining('Notes was set aside'), findsOneWidget);
      await change(tester, () => s.h.tasks.delete(s.task));
      expect(gone, findsNothing);
      expect(find.textContaining('deleted task'), findsNothing);
    }, variant: bothPlatforms);

    // The message is read out and fits at every width and text size, in both
    // themes, with a long task title.
    for (final width in [360.0, 390.0, 700.0, 1024.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('long title at $width wide, text $scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final h = todayHarness();
          final ids = await setUpParked(tester, h, title: longTitle);
          await openEdit(
            tester,
            h,
            ids.mover,
            [19 * 60, 20 * 60],
            width: width,
            height: 1600,
          );
          await pick(tester, 'Starts');
          await pick(tester, 'Ends');
          final spoken =
              '$longTitle was set aside and still holds '
              'Tue 13 Oct, 19:00–20:00. (SEM-SESSION-003)';
          final handle = tester.ensureSemantics();
          for (final brightness in Brightness.values) {
            tester.platformDispatcher.platformBrightnessTestValue = brightness;
            await settleUi(tester);
            expect(tester.takeException(), isNull);
            final message = find.byType(FieldError);
            final box = tester.getRect(message);
            expect(box.left, greaterThanOrEqualTo(0));
            expect(box.right, lessThanOrEqualTo(width));
            expect(
              find.bySemanticsLabel(RegExp(RegExp.escape(spoken))),
              findsOneWidget,
            );
            await expectLater(
              tester,
              meetsGuideline(
                isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
              ),
            );
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          }
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }
  });

  group('plan review', () {
    PlanHarness monday() => PlanHarness(now: '2026-10-12 01:00');

    /// A parked session tomorrow 17:00 and a pinned one on the same time.
    Future<void> openReview(
      WidgetTester tester,
      PlanHarness h, {
      bool busy = false,
    }) async {
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() async {
        await h.addSession(
          ids.essay,
          '2026-10-13',
          17,
          0,
          pinned: true,
          startedAt: h.now,
          accumulatedSeconds: 600,
        );
        await h.addSession(ids.reading, '2026-10-13', 17, 30, pinned: true);
        if (busy) {
          await h.db.customStatement(
            'INSERT INTO availability_exceptions (id, date, start_minute, '
            "end_minute, created_at, updated_at) VALUES ('b', '2026-10-13', "
            '1020, 1110, 1, 1)',
          );
        }
      });
      await pumpPlan(tester, h);
      // So a failing assertion reports instead of waiting on the database.
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await tapPlanAction(tester, PlanCopy.updatePlan);
    }

    testWidgets('two sessions on one parked time are not a "busy time"', (
      tester,
    ) async {
      final h = monday();
      await openReview(tester, h);
      expect(find.text(PlanCopy.parkedOverlaps), findsOneWidget);
      expect(find.text(PlanCopy.parkedHolds('Essay')), findsOneWidget);
      expect(find.text('During a busy time'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('two sessions that were never set aside are not called it', (
      tester,
    ) async {
      final h = monday();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() async {
        await h.addSession(ids.essay, '2026-10-13', 17, 0, pinned: true);
        await h.addSession(ids.reading, '2026-10-13', 17, 30, pinned: true);
      });
      await pumpPlan(tester, h);
      // So a failing assertion reports instead of waiting on the database.
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await tapPlanAction(tester, PlanCopy.updatePlan);
      expect(find.text('During a busy time'), findsNWidgets(2));
      expect(find.textContaining('set aside'), findsNothing);
      expect(find.textContaining('Set aside'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('beside two others, only the parked session is named', (
      tester,
    ) async {
      final h = monday();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() async {
        final notes = await h.addTask('Notes', date: '2026-10-20');
        // Starts before the parked one, so a plain "first overlap" is this.
        await h.addSession(notes.id, '2026-10-13', 16, 45, pinned: true);
        await h.addSession(
          ids.essay,
          '2026-10-13',
          17,
          0,
          pinned: true,
          startedAt: h.now,
          accumulatedSeconds: 600,
        );
        await h.addSession(ids.reading, '2026-10-13', 17, 30, pinned: true);
      });
      await pumpPlan(tester, h, height: 1600);
      // So a failing assertion reports instead of waiting on the database.
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await tapPlanAction(tester, PlanCopy.updatePlan);
      expect(find.text(PlanCopy.parkedOverlaps), findsOneWidget);
      expect(find.text(PlanCopy.parkedHolds('Essay')), findsNWidgets(2));
      expect(find.textContaining('Notes was set aside'), findsNothing);
      expect(find.textContaining('Reading was set aside'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a real busy time is still called one', (tester) async {
      final h = monday();
      await openReview(tester, h, busy: true);
      expect(find.text('During a busy time'), findsNWidgets(2));
      expect(find.textContaining('set aside'), findsNothing);
    }, variant: bothPlatforms);
  });
}
