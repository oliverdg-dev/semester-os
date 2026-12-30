import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/domain/stored_reasons.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show
        DeadlineSoonReason,
        HighPriorityReason,
        OverdueReason,
        SessionReason,
        TaskType;

import '../../support/plan_harness.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// "Why here?" on session detail (UX_FLOWS §6). Now is Tue 13 Oct 15:00
/// Manila; "Essay" is due Fri 16 Oct.
void main() {
  const soon = <SessionReason>[DeadlineSoonReason(3), HighPriorityReason()];

  final whyHere = find.descendant(
    of: find.byType(SessionDetailScreen),
    matching: find.text(PlanCopy.whyHere),
  );

  /// A session tonight that stores [reasons] as Accept would.
  Future<(Task, StudySession)> withReasons(
    WidgetTester tester,
    PlanHarness h, {
    String? raw,
    List<SessionReason> reasons = soon,
  }) async {
    final taskId = await seedEssay(tester, h);
    return await seed(tester, () async {
      final task = await h.tasks.update(
        taskId,
        inputFrom((await h.tasks.find(taskId))!),
      );
      final session = await h.sessions.create(
        NewStudySession(
          taskId: taskId,
          plannedStart: h.instant('2026-10-13', 18),
          plannedEnd: h.instant('2026-10-13', 19),
          reasons: raw ?? encodeReasons(reasons, task),
        ),
      );
      return (task, session);
    });
  }

  Future<void> open(
    WidgetTester tester,
    PlanHarness h,
    String id, {
    double width = 400,
    double height = 900,
  }) async {
    await pumpToday(tester, h, settle: true, width: width, height: height);
    await pushRoute(
      tester,
      Routes.sessionDetail(Routes.today),
      params: {'id': id},
    );
  }

  Future<void> reveal(WidgetTester tester) async {
    await tester.ensureVisible(whyHere);
    await settleUi(tester);
    await tapAndSettle(tester, whyHere);
  }

  testWidgets('the review\'s wording and tap to show and hide', (tester) async {
    final h = todayHarness();
    final (_, s) = await withReasons(tester, h);
    await open(tester, h, s.id);
    const text = 'Due in 3 days · High priority';
    expect(find.text(text), findsNothing);
    await reveal(tester);
    expect(find.text(text), findsOneWidget);
    await tapAndSettle(tester, whyHere);
    expect(find.text(text), findsNothing);
  }, variant: bothPlatforms);

  for (final (days, text) in [
    (0, 'Past its deadline, so it goes first'),
    (1, 'Overdue, so it goes first'),
  ]) {
    testWidgets('a task past its time, $days days after: "$text"', (
      tester,
    ) async {
      final h = todayHarness();
      final taskId = await seedEssay(tester, h);
      final id = await seed(tester, () async {
        final task = await h.tasks.update(
          taskId,
          TaskInput(
            title: 'Essay',
            type: TaskType.assignment,
            deadline: CivilDateTime(CivilDate.parse('2026-10-13'), 9 * 60),
            estimatedMinutes: 120,
          ),
        );
        final session = await h.sessions.create(
          NewStudySession(
            taskId: taskId,
            plannedStart: h.instant('2026-10-14', 18),
            plannedEnd: h.instant('2026-10-14', 19),
            reasons: encodeReasons(const [OverdueReason()], task),
          ),
        );
        return session.id;
      });
      h.advance(Duration(days: days));
      await open(tester, h, id);
      await reveal(tester);
      expect(find.text(text), findsOneWidget);
    }, variant: bothPlatforms);
  }

  testWidgets('only the due date for damaged reasons', (tester) async {
    final h = todayHarness();
    final (_, s) = await withReasons(tester, h, raw: '{"task": 1, "r": "x"}');
    await open(tester, h, s.id);
    await reveal(tester);
    expect(find.text('Due in 3 days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets(
    'only the due date after Edit time moves the slot; kept after Pin and '
    'Unpin',
    (tester) async {
      final h = todayHarness();
      final (_, s) = await withReasons(tester, h);
      await open(tester, h, s.id);
      for (final pinned in [true, false]) {
        await seed(tester, () => h.sessions.setPinned(s.id, pinned));
        await settleUi(tester);
        expect(whyHere, findsOneWidget, reason: 'pinned: $pinned');
      }
      await seed(
        tester,
        () => h.sessions.updateTime(
          s.id,
          start: h.instant('2026-10-13', 19),
          end: h.instant('2026-10-13', 20),
        ),
      );
      await settleUi(tester);
      await reveal(tester);
      expect(find.text('Due in 3 days'), findsOneWidget);
    },
    variant: bothPlatforms,
  );

  testWidgets('only the due date once the task changes', (tester) async {
    final h = todayHarness();
    final (task, s) = await withReasons(tester, h);
    await open(tester, h, s.id);
    expect(whyHere, findsOneWidget);
    await seed(
      tester,
      () => h.tasks.update(task.id, inputFrom(task, estimate: 90)),
    );
    await settleUi(tester);
    await reveal(tester);
    expect(find.text('Due in 3 days'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('not for a session already studied or skipped', (tester) async {
    final h = todayHarness();
    final (_, s) = await withReasons(tester, h);
    await open(tester, h, s.id);
    await seed(tester, () => h.sessions.start(s.id));
    await settleUi(tester);
    expect(whyHere, findsNothing, reason: 'running');
    await seed(tester, () => h.sessions.complete(s.id, actualMinutes: 30));
    await settleUi(tester);
    expect(whyHere, findsNothing, reason: 'completed');
  }, variant: bothPlatforms);

  testWidgets('not for a session studied in part and switched away from', (
    tester,
  ) async {
    final h = todayHarness();
    final taskId = await seedEssay(tester, h);
    final id = await parkedSession(tester, h, taskId, endedMinutesAgo: -60);
    await seed(tester, () async {
      final task = (await h.tasks.find(taskId))!;
      await h.db.customStatement(
        'UPDATE study_sessions SET reasons = ? WHERE id = ?',
        [encodeReasons(soon, task), id],
      );
    });
    await open(tester, h, id);
    expect(find.byType(SessionDetailScreen), findsOneWidget);
    expect(find.text('Essay'), findsWidgets);
    expect(whyHere, findsNothing);
  }, variant: bothPlatforms);

  testWidgets('not for a session skipped with "Didn\'t start"', (tester) async {
    final h = todayHarness();
    final (_, s) = await withReasons(tester, h);
    await open(tester, h, s.id);
    expect(whyHere, findsOneWidget);
    await seed(tester, () => h.sessions.skip(s.id));
    await settleUi(tester);
    expect(whyHere, findsNothing);
  }, variant: bothPlatforms);

  testWidgets('not once the task is completed', (tester) async {
    final h = todayHarness();
    final (task, s) = await withReasons(tester, h);
    await open(tester, h, s.id);
    expect(whyHere, findsOneWidget);
    await seed(tester, () => h.tasks.complete(task.id));
    await settleUi(tester);
    expect(whyHere, findsNothing);
  }, variant: bothPlatforms);

  testWidgets('left open over the deadline, "Due today" goes', (tester) async {
    final h = todayHarness();
    final taskId = await seedEssay(tester, h);
    final id = await seed(tester, () async {
      final task = await h.tasks.update(
        taskId,
        TaskInput(
          title: 'Essay',
          type: TaskType.assignment,
          deadline: CivilDateTime(CivilDate.parse('2026-10-13'), 15 * 60 + 30),
          estimatedMinutes: 120,
        ),
      );
      // Already missed, so no missed wake can stand in for the deadline's.
      final session = await h.sessions.create(
        NewStudySession(
          taskId: taskId,
          plannedStart: h.instant('2026-10-13', 14),
          plannedEnd: h.instant('2026-10-13', 14, 30),
          reasons: encodeReasons(const [
            DeadlineSoonReason(0),
            HighPriorityReason(),
          ], task),
        ),
      );
      return session.id;
    });
    await open(tester, h, id);
    await reveal(tester);
    expect(find.textContaining('Due today'), findsOneWidget);
    const after = Duration(minutes: 31);
    await elapse(tester, h, after, step: after);
    expect(find.textContaining('Due today'), findsNothing);
    expect(find.text('High priority'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('left open over midnight, the count moves', (tester) async {
    final h = todayHarness(now: '2026-10-13 15:59'); // 23:59 Manila
    final (_, s) = await withReasons(tester, h);
    await open(tester, h, s.id);
    await reveal(tester);
    expect(find.textContaining('Due in 3 days'), findsOneWidget);
    await elapse(
      tester,
      h,
      const Duration(minutes: 1, seconds: 1),
      step: const Duration(minutes: 1, seconds: 1),
    );
    expect(find.textContaining('Due in 2 days'), findsOneWidget);
    expect(find.textContaining('Due in 3 days'), findsNothing);
  }, variant: bothPlatforms);

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('guidelines, ${dark ? 'dark' : 'light'}, text $scale: '
          'target, label, contrast, no overflow', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final h = todayHarness();
        final (_, s) = await withReasons(tester, h);
        await open(tester, h, s.id, width: 360, height: 800);
        final handle = tester.ensureSemantics();
        await reveal(tester);
        expect(tester.takeException(), isNull);
        final ios =
            Theme.of(tester.element(whyHere)).platform == TargetPlatform.iOS;
        expect(
          tester.getSemantics(whyHere),
          matchesSemantics(
            label: 'Why here? Essay, Tue 13 Oct, 18:00 to 19:00',
            isButton: true,
            hasTapAction: true,
            hasExpandedState: true,
            isExpanded: true,
          ),
        );
        final target = tester.getSize(
          find.ancestor(of: whyHere, matching: appButtons(AppButtonKind.text)),
        );
        expect(target.height, greaterThanOrEqualTo(ios ? 44 : 48));
        expect(target.width, greaterThanOrEqualTo(ios ? 44 : 48));
        // Aligned with the other content of the page.
        expect(
          tester.getTopLeft(whyHere).dx,
          tester.getTopLeft(find.textContaining('Due in 3 days')).dx,
        );
        await expectLater(
          tester,
          meetsGuideline(
            ios ? iOSTapTargetGuideline : androidTapTargetGuideline,
          ),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      }, variant: bothPlatforms);
    }
  }
}

TaskInput inputFrom(Task t, {int? estimate}) => TaskInput(
  title: t.title,
  type: t.type,
  deadline: t.deadline,
  estimatedMinutes: estimate ?? t.estimatedMinutes,
  subjectId: t.subjectId,
  priority: t.priority,
  gradeWeightPct: t.gradeWeightPct,
);
