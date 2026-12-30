import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_strip.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

PlanHarness monday() => PlanHarness(now: '2026-10-12 01:00');

void main() {
  group('generating', () {
    testWidgets('shows progress, disables the button and keeps the app '
        'usable until the plan arrives', (tester) async {
      final h = monday();
      await seedStudent(tester, h);
      final gate = Gate();
      await pumpPlan(
        tester,
        h,
        runner: (input) async {
          gate.reached.complete();
          await gate.release.future;
          return inlineRunner(input);
        },
      );
      await tester.tap(appButton(AppButtonKind.filled, PlanCopy.generatePlan));
      await tester.pump();
      await tester.pump();
      expect(gate.reached.isCompleted, isTrue);

      final button = appButton(AppButtonKind.filled, PlanCopy.generatePlan);
      expect(tester.widget<AppButton>(button).onPressed, isNull);
      expect(
        find.byType(
          isIos ? CupertinoActivityIndicator : CircularProgressIndicator,
        ),
        findsOneWidget,
      );

      // Navigation still works while the plan is being built.
      // The spinner never settles, so step the clock instead.
      Future<void> tab(String label) async {
        final bar = isIos
            ? find.byType(CupertinoTabBar)
            : find.byType(NavigationBar);
        await tester.tap(find.descendant(of: bar, matching: find.text(label)));
        await tester.pump(const Duration(seconds: 1));
      }

      await tab('Tasks');
      expect(find.text('Essay'), findsOneWidget);
      await tab('Today');
      await tab('Plan');
      expect(find.text(PlanCopy.reviewTitle), findsNothing);

      gate.release.complete();
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a second tap while generating starts nothing more', (
      tester,
    ) async {
      final h = monday();
      await seedStudent(tester, h);
      final gate = Gate();
      var runs = 0;
      await pumpPlan(
        tester,
        h,
        runner: (input) async {
          runs++;
          if (!gate.reached.isCompleted) gate.reached.complete();
          await gate.release.future;
          return inlineRunner(input);
        },
      );
      final button = appButton(AppButtonKind.filled, PlanCopy.generatePlan);
      await tester.tap(button);
      await tester.pump();
      await tester.pump();
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      gate.release.complete();
      await tester.pumpAndSettle();
      expect(runs, 1);
    }, variant: bothPlatforms);
  });

  group('empty states', () {
    testWidgets('no tasks: "No plan yet" with Generate plan', (tester) async {
      final h = monday();
      await pumpPlan(tester, h);
      expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
      expect(find.text(PlanCopy.noStudyTimesHeadline), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('open tasks but no study times: says so and offers '
        '"Set study times"', (tester) async {
      final h = monday();
      await tester.runAsync(() => h.addTask('Essay', estimate: 90));
      await pumpPlan(tester, h);
      expect(find.text(PlanCopy.noStudyTimesHeadline), findsOneWidget);
      expect(find.text(PlanCopy.noStudyTimesMessage), findsOneWidget);
      expect(appButtons(AppButtonKind.filled), findsOneWidget);
      expect(
        appButton(AppButtonKind.filled, PlanCopy.setStudyTimes),
        findsOneWidget,
        reason: 'the only button, and it opens the editor',
      );
      expect(find.text(PlanCopy.generatePlan), findsNothing);
    }, variant: bothPlatforms);
  });

  group('after Accept, the Plan tab lists upcoming sessions by day', () {
    testWidgets('grouped by day, with time range, duration and the task', (
      tester,
    ) async {
      final h = monday();
      await seedStudent(tester, h);
      await pumpPlan(tester, h);
      await tapPlanAction(tester, PlanCopy.generatePlan);
      await tester.ensureVisible(appButton(AppButtonKind.filled, 'Accept'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        appButton(AppButtonKind.filled, PlanCopy.accept),
      );
      await tester.pumpAndSettle();
      await tester.tap(appButton(AppButtonKind.filled, PlanCopy.accept));
      await tester.pumpAndSettle();

      final sessions = (await tester.runAsync(h.sessions.listAll))!;
      expect(sessions, isNotEmpty);
      // A phone shows the day strip over today's agenda.
      expect(find.byType(DayStrip), findsOneWidget);
      expect(find.text(PlanCopy.noPlanHeadline), findsNothing);
      expect(
        appButton(AppButtonKind.filled, PlanCopy.updatePlan),
        findsOneWidget,
      );
      // The first session's day heading and its task are on screen.
      expect(find.textContaining('Today'), findsWidgets);
      expect(find.text('Essay'), findsWidgets);
      expect(find.textContaining('16:00'), findsWidgets);
    }, variant: bothPlatforms);
  });
}
