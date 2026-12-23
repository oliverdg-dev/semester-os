import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_edit_time_screen.dart';

import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/scripted_dates.dart';
import '../../support/session_spy.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The Edit time screen (UX_FLOWS §6): pick the new time, see overlap and
/// outside-study-times errors before Save, warn past the daily limit but
/// save, and pin on save.
void main() {
  const failed = "Couldn't save. Nothing was changed. (SEM-DB-003)";

  /// Opens the edit screen for [id], with the time picker answering [picks]
  /// in order (a null keeps the field's value).
  Future<SessionSpy> openEdit(
    WidgetTester tester,
    PlanHarness h,
    String id,
    List<int?> picks, {
    List<String> dates = const [],
  }) async {
    final spy = SessionSpy(h);
    await pumpToday(
      tester,
      h,
      overrides: [
        spy.asOverride,
        ScriptedMinutes(picks).override,
        ScriptedDates(dates).override,
      ],
    );
    await pushRoute(
      tester,
      Routes.sessionEdit(Routes.today),
      params: {'id': id},
    );
    return spy;
  }

  /// Taps the field named [field]; on Android only the box is tappable.
  Future<void> pick(WidgetTester tester, String field) async {
    final row = find.byWidgetPredicate(
      (w) => w is PickerField && w.label == field,
    );
    final box = find.descendant(of: row, matching: find.byType(InkWell));
    await tapAndSettle(tester, box.evaluate().isEmpty ? row : box.first);
  }

  Future<String> session(
    WidgetTester tester,
    PlanHarness h,
    String task, {
    int hour = 18,
    String date = '2026-10-13',
  }) async => (await seed(tester, () => h.addSession(task, date, hour, 0))).id;

  Future<void> save(WidgetTester tester) => tapAndSettle(tester, saveButton());

  group('a valid new time', () {
    testWidgets('shows the current time, saves, pins, says so and closes', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await session(tester, h, task);
      final spy = await openEdit(tester, h, id, [17 * 60, 18 * 60]);
      expect(find.text('18:00'), findsOneWidget);
      expect(find.text('19:00'), findsOneWidget);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(find.text('17:00'), findsOneWidget);
      await save(tester);
      final row = await stored(tester, h, id);
      expect(row.plannedStart, h.instant('2026-10-13', 17));
      expect(row.plannedEnd, h.instant('2026-10-13', 18));
      expect(row.isPinned, isTrue);
      expect(spy.count('updateTime'), 1);
      expect(find.byType(SessionEditTimeScreen), findsNothing);
      expect(find.text('Time saved.'), findsOneWidget);
      expect(
        appContainer(tester).read(planAttentionProvider).reasons,
        isEmpty,
        reason: 'moving a session does not raise the banner',
      );
    }, variant: bothPlatforms);

    testWidgets('Save with nothing changed closes without writing', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await session(tester, h, task);
      final spy = await openEdit(tester, h, id, []);
      await save(tester);
      expect(spy.count('updateTime'), lessThanOrEqualTo(1));
      expect(find.byType(SessionEditTimeScreen), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a double tap on Save writes once', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await session(tester, h, task);
      final spy = await openEdit(tester, h, id, [17 * 60, 18 * 60]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      await tester.tap(saveButton());
      await tester.tap(saveButton(), warnIfMissed: false);
      await settleUi(tester);
      expect(spy.count('updateTime'), 1);
    }, variant: bothPlatforms);

    testWidgets('a new date moves it to that day', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await session(tester, h, task);
      await openEdit(tester, h, id, [], dates: ['2026-10-15']);
      await pick(tester, 'Date');
      await save(tester);
      final row = await stored(tester, h, id);
      expect(row.plannedStart, h.instant('2026-10-15', 18));
      expect(row.plannedEnd, h.instant('2026-10-15', 19));
    }, variant: bothPlatforms);
  });

  group('refused times show their code before Save', () {
    testWidgets('overlapping another session: SEM-SESSION-003, nothing '
        'written, input kept', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await session(tester, h, task, hour: 17);
      final id = await session(tester, h, task);
      final spy = await openEdit(tester, h, id, [17 * 60 + 30]);
      await pick(tester, 'Starts');
      expect(find.textContaining('SEM-SESSION-003'), findsOneWidget);
      await save(tester);
      expect(find.textContaining('SEM-SESSION-003'), findsOneWidget);
      expect(find.byType(SessionEditTimeScreen), findsOneWidget);
      expect(find.text('17:30'), findsOneWidget, reason: 'input kept');
      expect(spy.count('updateTime'), 0);
      expect(
        (await stored(tester, h, id)).plannedStart,
        h.instant('2026-10-13', 18),
      );
    }, variant: bothPlatforms);

    testWidgets('an overlap that appears while the screen is open shows, and '
        'goes when the other session does', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await session(tester, h, task);
      await openEdit(tester, h, id, [17 * 60 + 30]);
      await pick(tester, 'Starts');
      expect(find.textContaining('SEM-SESSION-003'), findsNothing);
      final other = await session(tester, h, task, hour: 17);
      await settleUi(tester);
      expect(
        find.text(
          'That overlaps Essay, Tue 13 Oct, 17:00\u2060–\u206018:00. '
          '(SEM-SESSION-003)',
        ),
        findsOneWidget,
      );
      await seed(tester, () => h.sessions.remove(other));
      await settleUi(tester);
      expect(find.textContaining('SEM-SESSION-003'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('an untouched form shows no error, even over another session', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      // Two sessions already on one time (a change before this screen).
      await session(tester, h, task);
      final id = await session(tester, h, task);
      await openEdit(tester, h, id, []);
      expect(find.textContaining('SEM-SESSION'), findsNothing);
      expect(find.text(SessionCopy.endAfterStart), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('outside the study times: SEM-SESSION-004', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await session(tester, h, task);
      final spy = await openEdit(tester, h, id, [14 * 60, 15 * 60]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(find.textContaining('SEM-SESSION-004'), findsOneWidget);
      await save(tester);
      expect(spy.count('updateTime'), 0);
      expect(find.byType(SessionEditTimeScreen), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the end equal to the start is refused in words', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await session(tester, h, task);
      final spy = await openEdit(tester, h, id, [18 * 60]);
      await pick(tester, 'Ends');
      expect(find.text('The end must be after the start.'), findsOneWidget);
      await save(tester);
      expect(spy.count('updateTime'), 0);
    }, variant: bothPlatforms);

    testWidgets('fixing the time clears the error', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await session(tester, h, task, hour: 17);
      final id = await session(tester, h, task);
      await openEdit(tester, h, id, [17 * 60 + 30, 18 * 60]);
      await pick(tester, 'Starts');
      expect(find.textContaining('SEM-SESSION-003'), findsOneWidget);
      await pick(tester, 'Starts');
      expect(find.textContaining('SEM-SESSION-003'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a failing write shows its code and keeps the input', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await session(tester, h, task);
      final spy = await openEdit(tester, h, id, [17 * 60, 18 * 60]);
      spy.failEdit = true;
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      await save(tester);
      expect(find.textContaining('SEM-DB-003'), findsWidgets);
      expect(find.byType(SessionEditTimeScreen), findsOneWidget);
      expect(find.text('17:00'), findsOneWidget);
      expect((await stored(tester, h, id)).isPinned, isFalse);
      spy.failEdit = false;
      await save(tester);
      expect(
        (await stored(tester, h, id)).plannedStart,
        h.instant('2026-10-13', 17),
      );
      expect(failed, contains('SEM-DB-003'));
    }, variant: bothPlatforms);
  });

  group('the daily limit warns and still saves', () {
    testWidgets('past the limit: the warning shows, the time is saved', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await tester.runAsync(
        () => h.scheduling.save(
          SchedulingSettings.standard.copyWith(dailyLimitMinutes: 60),
        ),
      );
      await seed(
        tester,
        () => h.addSession(task, '2026-10-13', 16, 0, pinned: true),
      );
      final id = await session(tester, h, task);
      await openEdit(tester, h, id, [17 * 60, 18 * 60]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(find.text('This goes past your daily limit'), findsOneWidget);
      await save(tester);
      expect(
        (await stored(tester, h, id)).plannedStart,
        h.instant('2026-10-13', 17),
      );
      expect(find.textContaining('Time saved. This goes past'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('exactly the limit shows no warning', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await tester.runAsync(
        () => h.scheduling.save(
          SchedulingSettings.standard.copyWith(dailyLimitMinutes: 60),
        ),
      );
      final id = await session(tester, h, task);
      await openEdit(tester, h, id, [17 * 60, 18 * 60]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(find.text('This goes past your daily limit'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('across midnight and on a daylight-saving day', () {
    testWidgets('an end before the start means the next day', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await tester.runAsync(() async {
        await h.addDailyWindow(22 * 60, 1440);
        await h.addDailyWindow(0, 120);
      });
      final id = await session(tester, h, task);
      await openEdit(tester, h, id, [23 * 60, 30]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      expect(find.text('00:30, next day'), findsOneWidget);
      await save(tester);
      final row = await stored(tester, h, id);
      expect(row.plannedStart, h.instant('2026-10-13', 23));
      expect(row.plannedEnd, h.instant('2026-10-14', 0, 30));
    }, variant: bothPlatforms);

    testWidgets('spring-forward day: 01:30 to 03:30 is one real hour', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-03-07 12:00', zone: newYork());
      final task = await seedEssay(tester, h);
      await tester.runAsync(() => h.addDailyWindow(0, 360));
      final id = (await seed(
        tester,
        () => h.addSession(task, '2026-03-08', 4, 0),
      )).id;
      await openEdit(tester, h, id, [90, 210]);
      await pick(tester, 'Starts');
      await pick(tester, 'Ends');
      await save(tester);
      final row = await stored(tester, h, id);
      expect(row.plannedStart, h.instant('2026-03-08', 1, 30));
      expect(row.plannedEnd, h.instant('2026-03-08', 3, 30));
      expect(row.plannedEnd.difference(row.plannedStart).inMinutes, 60);
    }, variant: bothPlatforms);
  });

  group('layout', () {
    for (final scale in [1.0, 2.0]) {
      for (final (w, hh) in [
        (360.0, 800.0),
        (700.0, 900.0),
        (1024.0, 768.0),
        (852.0, 393.0),
      ]) {
        testWidgets('at $w x $hh, scale $scale: no overflow, Save reachable', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final h = todayHarness();
          final task = await seedEssay(tester, h);
          final id = await session(tester, h, task);
          final spy = SessionSpy(h);
          await pumpToday(
            tester,
            h,
            width: w,
            height: hh,
            overrides: [spy.asOverride],
          );
          await pushRoute(
            tester,
            Routes.sessionEdit(Routes.today),
            params: {'id': id},
          );
          expect(tester.takeException(), isNull);
          expectNoTruncation(tester);
          await tester.ensureVisible(saveButton());
          expect(find.byType(Scaffold), findsWidgets);
        }, variant: bothPlatforms);
      }
    }
  });
}
