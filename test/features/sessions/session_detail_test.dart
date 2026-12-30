import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';

import '../../support/plan_harness.dart';
import '../../support/session_spy.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// Session detail (UX_FLOWS §6): what each state shows and allows, Pin and
/// Unpin, Remove, and the banner.
void main() {
  Future<SessionSpy> open(
    WidgetTester tester,
    PlanHarness h,
    String id, {
    bool settle = true,
  }) async {
    final spy = SessionSpy(h);
    await pumpToday(tester, h, settle: settle, overrides: [spy.asOverride]);
    await pushRoute(
      tester,
      Routes.sessionDetail(Routes.today),
      params: {'id': id},
    );
    return spy;
  }

  /// A label on the detail screen (Today's block and the bar repeat some).
  Finder action(String label) => find.descendant(
    of: find.byType(SessionDetailScreen),
    matching: find.text(label),
  );

  List<String> actionsShown() => [
    for (final l in [
      'Start now',
      'Resume',
      'Pause',
      'Complete',
      'Open timer',
      'Pin',
      'Unpin',
      'Edit time',
      'Skip',
      'Remove session',
    ])
      if (find
          .descendant(of: find.byType(Scaffold).last, matching: find.text(l))
          .evaluate()
          .isNotEmpty)
        l,
  ];

  Future<String> planned(
    WidgetTester tester,
    PlanHarness h, {
    int hour = 18,
    bool pinned = false,
  }) async {
    final task = await seedEssay(tester, h);
    final s = await seed(
      tester,
      () => h.addSession(task, '2026-10-13', hour, 0, pinned: pinned),
    );
    return s.id;
  }

  group('how it is reached', () {
    testWidgets('Today "Details" under "Next: Essay"', (tester) async {
      final h = todayHarness();
      await planned(tester, h);
      await pumpToday(tester, h, settle: true);
      await tapAndSettle(tester, blockWidget(AppButtonKind.text, 'Details'));
      expect(find.text('Session'), findsOneWidget);
      expect(find.text('Tue 13 Oct, 18:00\u2060–\u206019:00'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets("Today's session rows", (tester) async {
      final h = todayHarness();
      await planned(tester, h);
      await pumpToday(tester, h, settle: true);
      await tapAndSettle(tester, find.text('18:00\u2060–\u206019:00'));
      expect(find.text('Session'), findsOneWidget);
      expect(find.text('Essay'), findsWidgets);
    }, variant: bothPlatforms);

    testWidgets("the Plan tab's agenda rows", (tester) async {
      final h = todayHarness();
      await planned(tester, h);
      await pumpToday(tester, h, settle: true);
      await goToTab(tester, 'Plan');
      await tapAndSettle(tester, find.textContaining('18:00').first);
      expect(find.text('Session'), findsOneWidget);
      expect(find.text('Tue 13 Oct, 18:00\u2060–\u206019:00'), findsOneWidget);
      await systemBack(tester);
      expect(find.text('Session'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a session that does not exist says so', (tester) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await open(tester, h, 'nope');
      expect(find.text('That session no longer exists.'), findsOneWidget);
      expect(actionsShown(), isEmpty);
    }, variant: bothPlatforms);
  });

  group('what each state shows and allows', () {
    testWidgets('planned: the facts, and Start now, Pin, Edit time, Skip, '
        'Remove session', (tester) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      await open(tester, h, id);
      expect(find.text('Essay'), findsWidgets);
      expect(find.text('Biology'), findsWidgets);
      expect(find.text('Tue 13 Oct, 18:00\u2060–\u206019:00'), findsOneWidget);
      expect(find.text('1 h'), findsWidgets);
      expect(
        find.bySemanticsLabel('When, Tue 13 Oct, 18:00 to 19:00'),
        findsOneWidget,
      );
      expect(find.text('Planned'), findsWidgets);
      expect(actionsShown(), [
        'Start now',
        'Pin',
        'Edit time',
        'Skip',
        'Remove session',
      ]);
    }, variant: bothPlatforms);

    testWidgets('pinned: Unpin instead of Pin', (tester) async {
      final h = todayHarness();
      final id = await planned(tester, h, pinned: true);
      await open(tester, h, id);
      expect(actionsShown(), contains('Unpin'));
      expect(actionsShown(), isNot(contains('Pin')));
    }, variant: bothPlatforms);

    testWidgets('missed: no Pin; it reads Missed', (tester) async {
      final h = todayHarness();
      final id = await planned(tester, h, hour: 9);
      await open(tester, h, id);
      expect(find.text('Missed'), findsWidgets);
      expect(actionsShown(), [
        'Start now',
        'Edit time',
        'Skip',
        'Remove session',
      ]);
    }, variant: bothPlatforms);

    testWidgets('a session ending in two minutes turns Missed on screen, '
        'losing Pin at once', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final start = h.now.subtract(const Duration(minutes: 58));
      final id = (await seed(
        tester,
        () => h.sessions.create(
          NewStudySession(
            taskId: task,
            plannedStart: start,
            plannedEnd: start.add(const Duration(minutes: 60)),
          ),
        ),
      )).id;
      await open(tester, h, id);
      expect(actionsShown(), contains('Pin'));
      await runClock(tester, h, const Duration(minutes: 2));
      expect(find.text('Missed'), findsNothing, reason: 'at its end: not yet');
      await runClock(tester, h, const Duration(seconds: 2));
      expect(find.text('Missed'), findsWidgets);
      expect(actionsShown(), isNot(contains('Pin')));
    }, variant: bothPlatforms);

    testWidgets('parked past its end: reads Paused; Resume, Complete, '
        'Open timer, Skip; nothing that would lose its time', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await parkedSession(tester, h, task);
      await open(tester, h, id);
      expect(find.text('Paused'), findsWidgets);
      expect(find.text('10 m'), findsWidgets, reason: 'studied so far');
      expect(actionsShown(), ['Resume', 'Complete', 'Open timer', 'Skip']);
    }, variant: bothPlatforms);

    testWidgets('active: Pause, Complete, Open timer, Skip; no way to remove '
        'or move it', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await runningSession(tester, h, task);
      await open(tester, h, id);
      expect(find.text('Active'), findsWidgets);
      expect(actionsShown(), ['Pause', 'Complete', 'Open timer', 'Skip']);
    }, variant: bothPlatforms);

    testWidgets('paused: Resume, Complete, Open timer, Skip', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await pausedSession(tester, h, task);
      await open(tester, h, id);
      expect(find.text('Paused'), findsWidgets);
      expect(find.text('12 m'), findsWidgets);
      expect(actionsShown(), ['Resume', 'Complete', 'Open timer', 'Skip']);
    }, variant: bothPlatforms);

    for (final status in [SessionStatus.completed, SessionStatus.skipped]) {
      testWidgets('${status.name}: the studied time, no actions', (
        tester,
      ) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        final id = (await seed(
          tester,
          () => h.addSession(
            task,
            '2026-10-13',
            9,
            0,
            status: status,
            startedAt: h.instant('2026-10-13', 9),
            endedAt: h.instant('2026-10-13', 9, 45),
            actualMinutes: 45,
          ),
        )).id;
        await open(tester, h, id);
        expect(
          find.text(
            status == SessionStatus.completed ? 'Completed' : 'Skipped',
          ),
          findsWidgets,
        );
        expect(find.text('45 m'), findsWidgets);
        expect(actionsShown(), isEmpty);
      }, variant: bothPlatforms);
    }
  });

  group('Pin and Unpin', () {
    testWidgets('Pin then Unpin: stored, and nothing raises the banner', (
      tester,
    ) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      final spy = await open(tester, h, id);
      await tapAndSettle(tester, action('Pin'));
      expect((await stored(tester, h, id)).isPinned, isTrue);
      expect(find.text('Yes'), findsOneWidget);
      await tapAndSettle(tester, action('Unpin'));
      expect((await stored(tester, h, id)).isPinned, isFalse);
      expect(find.text('No'), findsOneWidget);
      expect(spy.count('setPinned'), 2);
      expect(appContainer(tester).read(planAttentionProvider).reasons, isEmpty);
    }, variant: bothPlatforms);

    testWidgets('a double tap on Pin writes once', (tester) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      final spy = await open(tester, h, id);
      await tester.tap(action('Pin'));
      await tester.tap(action('Pin'), warnIfMissed: false);
      await settleUi(tester);
      expect(spy.count('setPinned'), 1);
      expect((await stored(tester, h, id)).isPinned, isTrue);
    }, variant: bothPlatforms);

    testWidgets('a failing Pin shows its code and changes nothing', (
      tester,
    ) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      final spy = await open(tester, h, id);
      spy.failPin = true;
      await tapAndSettle(tester, action('Pin'));
      expect(
        find.text("Couldn't save. Nothing was changed. (SEM-DB-003)"),
        findsOneWidget,
      );
      expect((await stored(tester, h, id)).isPinned, isFalse);
      spy.failPin = false;
      await letSnackBarExpire(tester);
      await tapAndSettle(tester, action('Pin'));
      expect((await stored(tester, h, id)).isPinned, isTrue);
    }, variant: bothPlatforms);
  });

  group('Remove session', () {
    testWidgets('asks first; Cancel removes nothing', (tester) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      final spy = await open(tester, h, id);
      await tapAndSettle(tester, action('Remove session'));
      expect(find.text('Remove this session?'), findsOneWidget);
      expect(
        find.textContaining('Essay, Tue 13 Oct, 18:00\u2060–\u206019:00.'),
        findsOneWidget,
      );
      await tapDialogButton(tester, 'Cancel');
      expect(spy.count('remove'), 0);
      expect(await stored(tester, h, id), isNotNull);
      expect(appContainer(tester).read(planAttentionProvider).reasons, isEmpty);
    }, variant: bothPlatforms);

    testWidgets('confirmed: it is gone, the screen closes, and the banner '
        'appears once', (tester) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      final spy = await open(tester, h, id);
      await tapAndSettle(tester, action('Remove session'));
      await tapDialogButton(tester, 'Remove session');
      await settleUi(tester);
      expect(spy.count('remove'), 1);
      expect(await tester.runAsync(() => h.sessions.find(id)), isNull);
      expect(find.text('Session'), findsNothing, reason: 'back on Today');
      final reasons = appContainer(tester).read(planAttentionProvider).reasons;
      expect(reasons.map((r) => r.kind), [AttentionKind.sessionRemoved]);
      // It was the only session: there is no plan left to speak of.
      expect(find.text('Not planned yet'), findsOneWidget);
      expect(find.text('Your plan needs attention'), findsNothing);
      expect(find.text('No sessions today.'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a double tap on the confirm button removes once', (
      tester,
    ) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      final spy = await open(tester, h, id);
      await tapAndSettle(tester, action('Remove session'));
      final confirm = find.descendant(
        of: isIos
            ? find.byType(CupertinoAlertDialog)
            : find.byType(AlertDialog),
        matching: find.text('Remove session'),
      );
      await tester.tap(confirm);
      await tester.tap(confirm, warnIfMissed: false);
      await settleUi(tester);
      expect(spy.count('remove'), 1);
      expect(
        appContainer(tester).read(planAttentionProvider).reasons.length,
        1,
      );
    }, variant: bothPlatforms);

    testWidgets('a failure shows its code, keeps the session and the screen', (
      tester,
    ) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      final spy = await open(tester, h, id);
      spy.failRemove = true;
      await tapAndSettle(tester, action('Remove session'));
      await tapDialogButton(tester, 'Remove session');
      await settleUi(tester);
      expect(
        find.text("Couldn't save. Nothing was changed. (SEM-DB-003)"),
        findsOneWidget,
      );
      expect(await stored(tester, h, id), isNotNull);
      expect(find.text('Session'), findsOneWidget);
      expect(appContainer(tester).read(planAttentionProvider).reasons, isEmpty);
    }, variant: bothPlatforms);

    testWidgets('removed from somewhere else while open: the screen closes', (
      tester,
    ) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      await open(tester, h, id);
      await seed(tester, () => h.sessions.remove(id));
      await settleUi(tester);
      expect(find.text('Session'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('Skip and Complete from the detail', () {
    testWidgets('Skip raises the banner once', (tester) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      await open(tester, h, id);
      await tapAndSettle(tester, action('Skip'));
      await tapAndSettle(tester, find.text('Skip session'));
      expect(await statusOf(tester, h, id), SessionStatus.skipped);
      final reasons = appContainer(tester).read(planAttentionProvider).reasons;
      expect(
        reasons.where((r) => r.kind == AttentionKind.sessionSkipped).length,
        1,
      );
      expect(actionsShown(), isEmpty, reason: 'now finished');
    }, variant: bothPlatforms);

    testWidgets('Start now then Pause and Complete work from here', (
      tester,
    ) async {
      final h = todayHarness();
      final id = await planned(tester, h, hour: 15);
      await open(tester, h, id);
      await tapAndSettle(tester, action('Start now'));
      expect(await statusOf(tester, h, id), SessionStatus.active);
      expect(actionsShown(), contains('Pause'));
      await tapAndSettle(tester, action('Pause'));
      expect(await statusOf(tester, h, id), SessionStatus.paused);
      await tapAndSettle(tester, action('Complete'));
      await tapAndSettle(tester, saveButton());
      expect(await statusOf(tester, h, id), SessionStatus.completed);
    }, variant: bothPlatforms);
  });

  group('accessibility and layouts', () {
    testWidgets('tap targets, labels and contrast, planned and live', (
      tester,
    ) async {
      final h = todayHarness();
      final id = await planned(tester, h);
      await open(tester, h, id);
      final handle = tester.ensureSemantics();
      await expectLater(
        tester,
        meetsGuideline(
          isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
        ),
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    }, variant: bothPlatforms);

    final long =
        'Comparative analysis of cellular respiration in '
        'photosynthetic organisms under stress';
    for (final scale in [1.0, 2.0]) {
      for (final (w, hh) in [
        (360.0, 800.0),
        (700.0, 900.0),
        (1024.0, 768.0),
        (852.0, 393.0),
      ]) {
        testWidgets('long title at $w x $hh, scale $scale: no overflow, no '
            'cut-off text, every action reachable', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final h = todayHarness();
          final task = await seedEssay(tester, h, title: long);
          final id = (await seed(
            tester,
            () => h.addSession(task, '2026-10-13', 18, 0),
          )).id;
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
            Routes.sessionDetail(Routes.today),
            params: {'id': id},
          );
          expect(tester.takeException(), isNull);
          expectNoTruncation(tester);
          for (final label in ['Remove session', 'Start now']) {
            final target = action(label);
            await tester.ensureVisible(target);
            await settleUi(tester);
            expect(tester.getRect(target).right, lessThanOrEqualTo(w + 0.5));
          }
        }, variant: bothPlatforms);
      }
    }
  });
}
