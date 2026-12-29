import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';

import '../../support/plan_harness.dart';
import '../../support/review_ui.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

const wednesdayEvening = StudyWindowInput(
  dayOfWeek: DateTime.wednesday,
  startMinute: 18 * 60,
  endMinute: 20 * 60,
);

/// The behaviour batch of 2026-12-29 on screen. Now is Tue 13 Oct 15:00
/// Manila.
void main() {
  Future<void> openDetail(WidgetTester tester, PlanHarness h, String id) async {
    await pumpToday(tester, h, width: 400, height: 900);
    await pushRoute(
      tester,
      Routes.sessionDetail(Routes.today),
      params: {'id': id},
    );
  }

  Finder inDetail(String text) => find.descendant(
    of: find.byType(SessionDetailScreen),
    matching: find.text(text),
  );

  // A 30 minute session: the guard starts past 90 minutes of running time.
  for (final (running, filled) in [(90, '90'), (91, '30'), (600, '30')]) {
    testWidgets('Skip after $running minutes of timer fills in $filled', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final start = h.now.subtract(Duration(minutes: running));
      final id = await seed(
        tester,
        () async => (await h.sessions.create(
          NewStudySession(
            taskId: task,
            plannedStart: start,
            plannedEnd: start.add(const Duration(minutes: 30)),
            status: SessionStatus.active,
            startedAt: start,
            segmentStartedAt: start,
          ),
        )).id,
      );
      await openDetail(tester, h, id);
      // Past the guard, Today first asks about the long session.
      if (running > 90) {
        await tapAndSettle(tester, find.text(SessionCopy.keepStudying));
      }
      await tester.ensureVisible(inDetail('Skip'));
      await tester.tap(inDetail('Skip'));
      await settleUi(tester);
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, filled);
    }, variant: bothPlatforms);
  }

  testWidgets('"Why here?" with nothing stored says when the task is due', (
    tester,
  ) async {
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    final s = await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
    await openDetail(tester, h, s.id);
    await settleUi(tester);
    await tester.ensureVisible(inDetail(PlanCopy.whyHere));
    await settleUi(tester);
    await tapAndSettle(tester, inDetail(PlanCopy.whyHere));
    expect(find.text('Due in 3 days'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('the review counts "Due in n days" from today', (tester) async {
    final h = todayHarness();
    // Study only tomorrow; due the day after: the engine says "1 day" for
    // tomorrow's session.
    await seed(tester, () async {
      await h.availability.addWindow(wednesdayEvening);
      await h.addTask('Essay', estimate: 60, date: '2026-10-15');
    });
    await pumpHome(tester, h);
    await goToTab(tester, 'Plan');
    await tapText(tester, 'Generate plan');
    await tapAndSettle(tester, find.text(PlanCopy.whyHere).first);
    expect(find.textContaining('Due in 2 days'), findsOneWidget);
    expect(find.textContaining('Due tomorrow'), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('the fallback "Why here?" goes when the deadline passes while '
      'open', (tester) async {
    final h = todayHarness();
    final (task, s) = await seed(tester, () async {
      // Due at 15:01, a minute from now.
      final task = await h.addTask(
        'Essay',
        date: '2026-10-13',
        minute: 15 * 60 + 1,
      );
      return (task, await h.addSession(task.id, '2026-10-13', 18, 0));
    });
    expect(task.title, 'Essay');
    await openDetail(tester, h, s.id);
    await settleUi(tester);
    expect(inDetail(PlanCopy.whyHere), findsOneWidget);
    const by = Duration(minutes: 3);
    await elapse(tester, h, by, step: by);
    await settleUi(tester);
    expect(inDetail(PlanCopy.whyHere), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('Today updates when a paused session passes its end', (
    tester,
  ) async {
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    await seed(tester, () {
      final start = h.now.subtract(const Duration(minutes: 59));
      return h.sessions.create(
        NewStudySession(
          taskId: task,
          plannedStart: start,
          plannedEnd: start.add(const Duration(minutes: 60)),
          status: SessionStatus.paused,
          startedAt: start,
          accumulatedSeconds: 600,
        ),
      );
    });
    await pumpToday(tester, h);
    await settleUi(tester);
    expect(find.text('10 m of 1 h studied today'), findsOneWidget);
    const by = Duration(minutes: 2);
    await elapse(tester, h, by, step: by);
    await settleUi(tester);
    expect(find.text('10 m of 10 m studied today'), findsOneWidget);
  }, variant: bothPlatforms);

  group('a paused or set-aside session of a completed task', () {
    for (final status in [SessionStatus.paused, SessionStatus.planned]) {
      testWidgets('${status.name}: finished, never resumed', (tester) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        final s = await seed(tester, () async {
          final start = h.now.subtract(const Duration(minutes: 20));
          final s = await h.sessions.create(
            NewStudySession(
              taskId: task,
              plannedStart: start,
              plannedEnd: start.add(const Duration(minutes: 60)),
              status: status,
              isPinned: true,
              startedAt: start,
              accumulatedSeconds: 600,
            ),
          );
          await h.tasks.complete(task);
          return s;
        });
        await openDetail(tester, h, s.id);
        await settleUi(tester);
        expect(inDetail(SessionCopy.resume), findsNothing);
        expect(inDetail(SessionCopy.complete), findsOneWidget);
        expect(inDetail(SessionCopy.skip), findsOneWidget);
      }, variant: bothPlatforms);
    }

    testWidgets('paused: not on Today, the mini bar or the timer either', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await pausedSession(tester, h, task);
      await seed(tester, () => h.tasks.complete(task));
      await pumpToday(tester, h);
      await settleUi(tester);
      expect(find.text(SessionCopy.resume), findsNothing);
      expect(find.text(SessionCopy.complete), findsOneWidget);
      await goToTab(tester, 'Plan');
      expect(miniBar, findsOneWidget);
      expect(barText(SessionCopy.resume), findsNothing);
      await openTimerFromBar(tester);
      expect(find.text(SessionCopy.resume), findsNothing);
      expect(find.text(SessionCopy.complete), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
