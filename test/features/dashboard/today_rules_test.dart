import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/presentation/plan_strip.dart';
import 'package:semester_os/features/sessions/presentation/session_actions.dart';

import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// Decisions on top of the next-action precedence: the overdue banner, what a
/// finished day offers, the welcome back's way out, and when the long-session
/// dialog may open.
/// A busy flag that starts taken, as while another action runs.
class _Held extends SessionBusy {
  @override
  bool build() => true;
}

void main() {
  group('the overdue banner says only what is true', () {
    testWidgets('an overdue task whose effort is all planned: no banner, the '
        'deadline row still says overdue', (tester) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      final task = await seedEssay(tester, h); // 120 min, due 16 Oct
      await seed(tester, () async {
        await h.addSession(task, '2026-10-20', 18, 0, minutes: 60);
        await h.addSession(task, '2026-10-20', 19, 0, minutes: 60);
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('1 task is overdue'), findsNothing);
      expect(
        find.text('Plan time for it, or change its deadline.'),
        findsNothing,
      );
      expect(find.text('Plan it now'), findsNothing);
      expect(find.textContaining('Overdue since'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a paused session that covers what is left: no banner', (
      tester,
    ) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      final task = await seedEssay(tester, h); // 120 min, overdue
      // 20 studied, 100 left; 120 planned minus 20 studied = 100 left.
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-20',
          14,
          30,
          minutes: 120,
          status: SessionStatus.paused,
          startedAt: h.now,
          accumulatedSeconds: 1200,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('Paused: Essay'), findsOneWidget);
      expect(find.text('1 task is overdue'), findsNothing);
      expect(find.text('Plan it now'), findsNothing);
      expect(find.textContaining('Overdue since'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a paused session one minute short: the banner shows', (
      tester,
    ) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      final task = await seedEssay(tester, h);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-20',
          14,
          30,
          minutes: 119,
          status: SessionStatus.paused,
          startedAt: h.now,
          accumulatedSeconds: 1200,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('1 task is overdue'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a running session that covers what is left: no banner', (
      tester,
    ) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 20, minutes: 120);
      await pumpToday(tester, h);
      expect(find.text('Studying Essay'), findsOneWidget);
      expect(find.text('1 task is overdue'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('partly planned: the banner shows', (tester) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      final task = await seedEssay(tester, h);
      await seed(
        tester,
        () => h.addSession(task, '2026-10-20', 18, 0, minutes: 60),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('1 task is overdue'), findsOneWidget);
      expect(find.text('Plan it now'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('unplanned: the banner shows', (tester) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      await seedEssay(tester, h);
      await pumpToday(tester, h, settle: true);
      expect(find.text('1 task is overdue'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('one of each: the count covers only those needing planning', (
      tester,
    ) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      final planned = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(planned, '2026-10-20', 18, 0, minutes: 60);
        await h.addSession(planned, '2026-10-20', 19, 0, minutes: 60);
        await h.addTask('Reading', estimate: 60, date: '2026-10-17');
        await h.addTask('Lab', estimate: 60, date: '2026-10-18');
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('2 tasks are overdue'), findsOneWidget);
      expect(find.textContaining('Overdue since'), findsNWidgets(3));
    }, variant: bothPlatforms);

    testWidgets('a planned session that was missed does not count as '
        'planned', (tester) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        h.advance(const Duration(milliseconds: -1));
        await h.addSession(task, '2026-10-20', 9, 0, minutes: 60); // missed
        await h.addSession(task, '2026-10-20', 10, 0, minutes: 60); // missed
        h.advance(const Duration(milliseconds: 1));
        // Planned after them (and covering nothing), so the miss is answered
        // and the attention banner does not take the overdue banner's place.
        await h.addSession(
          task,
          '2026-10-20',
          12,
          0,
          status: SessionStatus.skipped,
          actualMinutes: 0,
        );
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('1 task is overdue'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a skipped session does not count as planned', (tester) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      final task = await seedEssay(tester, h);
      final at = h.instant('2026-10-20', 18);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-20',
          18,
          0,
          minutes: 120,
          status: SessionStatus.skipped,
          startedAt: at,
          endedAt: at,
          actualMinutes: 0,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('1 task is overdue'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('a finished day', () {
    testWidgets('done today and a session planned tomorrow: done, the next '
        'session named, Open Plan primary', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final at = h.instant('2026-10-13', 9);
      await seed(tester, () async {
        await h.addSession(
          task,
          '2026-10-13',
          9,
          0,
          status: SessionStatus.completed,
          startedAt: at,
          endedAt: at.add(const Duration(minutes: 50)),
          actualMinutes: 50,
        );
        await h.addSession(task, '2026-10-14', 18, 0);
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text("Today's plan is done"), findsOneWidget);
      expect(find.text('50 m studied today'), findsWidgets);
      expect(find.text('Next: Essay, Tomorrow 18:00'), findsOneWidget);
      expect(appButtons(AppButtonKind.filled), findsOneWidget);
      expect(appButton(AppButtonKind.filled, 'Open Plan'), findsOneWidget);
      expect(find.text('Plan tomorrow'), findsNothing);
      await tester.tap(find.text('Open Plan'));
      await tester.pumpAndSettle();
      expect(find.byType(DayStrip), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('nothing planned today and a session tomorrow: that session '
        'is shown', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-14', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('Tomorrow 18:00 · 1 h · Biology'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('welcome back', () {
    testWidgets('a session whose time includes now leads over the summary', (
      tester,
    ) async {
      final h = todayHarness(now: '2026-10-13 09:30'); // 17:30
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(task, '2026-10-13', 8, 0, minutes: 30);
        await h.addSession(task, '2026-10-13', 9, 0, minutes: 30);
        await h.addSession(task, '2026-10-13', 17, 0, minutes: 60);
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('A few sessions slipped by'), findsNothing);
      expect(appButton(AppButtonKind.filled, 'Start now'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('otherwise Re-plan leads and Study now is the way out', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(task, '2026-10-13', 9, 0, minutes: 30);
        await h.addSession(task, '2026-10-13', 10, 0, minutes: 30);
      });
      await pumpToday(tester, h, settle: true);
      expect(appButton(AppButtonKind.filled, 'Re-plan'), findsOneWidget);
      expect(appButtons(AppButtonKind.filled), findsOneWidget);
      expect(appButton(AppButtonKind.text, 'Study now'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a re-plan that can place nothing is not a loop: Study now '
        'still starts', (tester) async {
      // 23:00 on the deadline day: the study times are over and nothing fits.
      final h = todayHarness(now: '2026-10-16 15:00');
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(task, '2026-10-16', 9, 0, minutes: 30);
        await h.addSession(task, '2026-10-16', 10, 0, minutes: 30);
      });
      await pumpToday(tester, h, settle: true);
      await tester.tap(find.text('Re-plan'));
      await tester.pumpAndSettle();
      // Whatever the review says (nothing to place), leave it.
      final leave = find.text('Not now');
      if (leave.evaluate().isNotEmpty) {
        await tester.tap(leave);
        await tester.pumpAndSettle();
      }
      await goToTab(tester, 'Today');
      expect(find.text('Study now'), findsOneWidget);
      await tester.tap(find.text('Study now'));
      await settleUi(tester);
      expect(find.text('Studying Essay'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('the long-session dialog is never lost or misplaced', () {
    testWidgets('another action holds the flag when it is due: it waits and '
        'opens as soon as the flag is free', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 121);
      await pumpToday(
        tester,
        h,
        overrides: [sessionBusyProvider.overrideWith(_Held.new)],
      );
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsNothing);
      appContainer(tester).read(sessionBusyProvider.notifier).state = false;
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a hidden tab never opens it: backgrounded on another tab, '
        'resumed past the line, no dialog; back on Today it asks once', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 119);
      await pumpToday(tester, h);
      await goToTab(tester, 'Plan');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      h.advance(const Duration(minutes: 5)); // 124 minutes: past the line
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      // Resuming rebuilds Today's clock widget even while it is hidden: that
      // is the path that reaches the check.
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsNothing);
      await goToTab(tester, 'Today');
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsOneWidget);
      // Once only.
      await tapAndSettle(tester, find.text('Keep studying'));
      await settleUi(tester, ms: 2000);
      expect(find.text('Still studying Essay?'), findsNothing);
    }, variant: bothPlatforms);
  });
}
