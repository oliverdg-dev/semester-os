import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/proposal_review_screen.dart';
import 'package:semester_scheduler/semester_scheduler.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// Starting a plan while a review is open, a late generation after Back, and a
/// plan that arrives while the student is on another tab.
PlanHarness monday() => PlanHarness(now: '2026-10-12 01:00');

/// Review pages (compact, medium) plus side panels (expanded) alive in the
/// tree, offstage ones included.
int reviews() =>
    find.byType(ProposalReviewScreen, skipOffstage: false).evaluate().length +
    find.byType(ProposalSidePanel, skipOffstage: false).evaluate().length;

Future<void> userBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// A runner that holds every run after [hold] is switched on until its own
/// gate is released.
class _Held {
  bool hold = false;
  final gates = <Gate>[];

  Future<ScheduleResult> run(SchedulerInput input) async {
    if (hold) {
      final gate = Gate();
      gates.add(gate);
      await gate.release.future;
    }
    return inlineRunner(input);
  }
}

void main() {
  group('planning again while the review is open', () {
    for (final (name, width, height) in [
      ('compact', 400.0, 900.0),
      ('expanded', 1100.0, 800.0),
    ]) {
      testWidgets('Today banner, $name: one review, regenerated, nothing '
          'written', (tester) async {
        final h = monday();
        await seedStudent(tester, h);
        await pumpPlan(tester, h, width: width, height: height);
        await tapPlanAction(tester, PlanCopy.generatePlan);
        expect(reviews(), 1);
        final first = reviewState(tester).proposal!;

        await goToTab(tester, 'Today');
        await asyncDb(tester, () => h.addTask('Lab report', estimate: 60));
        final before = await asyncDb(tester, () => fullDump(h.db));
        await tester.tap(
          find.widgetWithText(OutlinedButton, PlanCopy.updatePlan),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(reviews(), 1);
        expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
        final second = reviewState(tester).proposal!;
        expect(second.id, isNot(first.id), reason: 'regenerated');
        expect(
          second.sessions.map((s) => s.taskKey).toSet(),
          hasLength(3),
          reason: 'the new task is in it',
        );
        expect(await asyncDb(tester, () => fullDump(h.db)), before);

        await userBack(tester);
        if (width < 840) {
          expect(reviews(), 0);
          expect(reviewState(tester).hasProposal, isFalse);
        }
      }, variant: bothPlatforms);

      testWidgets('"Schedule it now?", $name: one review, regenerated, '
          'nothing written', (tester) async {
        final h = monday();
        await seedStudent(tester, h);
        await pumpPlan(tester, h, width: width, height: height);
        await tapPlanAction(tester, PlanCopy.generatePlan);
        final first = reviewState(tester).proposal!;

        await goToTab(tester, 'Tasks');
        await openQuickAdd(tester);
        await typeInto(tester, 0, 'Lab report');
        await tester.tap(find.text('Today').last);
        await tester.pumpAndSettle();
        await tapSave(tester);
        final before = await asyncDb(tester, () => fullDump(h.db));
        await tester.tap(find.widgetWithText(SnackBarAction, 'Schedule'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(reviews(), 1);
        expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
        final second = reviewState(tester).proposal!;
        expect(second.id, isNot(first.id));
        expect(second.sessions.map((s) => s.taskKey).toSet(), hasLength(3));
        expect(await asyncDb(tester, () => fullDump(h.db)), before);
      }, variant: bothPlatforms);
    }
  });

  group('a generation that finishes after the review was left', () {
    testWidgets('Back during a regenerate: the late result is ignored', (
      tester,
    ) async {
      final h = monday();
      await seedStudent(tester, h);
      final held = _Held();
      await pumpPlan(tester, h, runner: (i) => held.run(i));
      await tapPlanAction(tester, PlanCopy.generatePlan);
      held.hold = true;
      unawaited(reviewOf(tester).generate());
      await tester.pump();
      await tester.pump();
      await userBack(tester);
      expect(reviewState(tester).hasProposal, isFalse);

      held.gates.single.release.complete();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(reviewState(tester).hasProposal, isFalse);
      expect(reviews(), 0);
    }, variant: bothPlatforms);

    testWidgets('Back, then a new generation: the old result arriving last '
        'does not replace it', (tester) async {
      final h = monday();
      await seedStudent(tester, h);
      final held = _Held();
      await pumpPlan(tester, h, runner: (i) => held.run(i));
      await tapPlanAction(tester, PlanCopy.generatePlan);
      held.hold = true;
      unawaited(reviewOf(tester).generate());
      await tester.pump();
      await tester.pump();
      await userBack(tester);
      unawaited(reviewOf(tester).generate());
      await tester.pump();
      await tester.pump();
      expect(held.gates, hasLength(2));

      held.gates[1].release.complete();
      await tester.pumpAndSettle();
      final shown = reviewState(tester).proposal!.id;
      expect(reviews(), 1);

      held.gates[0].release.complete();
      await tester.pumpAndSettle();
      expect(reviewState(tester).proposal!.id, shown);
      expect(reviews(), 1);
    }, variant: bothPlatforms);
  });

  group('one review page', () {
    testWidgets('generating three times in a row opens one', (tester) async {
      final h = monday();
      await seedStudent(tester, h);
      await pumpPlan(tester, h);
      await tapPlanAction(tester, PlanCopy.generatePlan);
      expect(reviews(), 1);
      unawaited(reviewOf(tester).generate());
      unawaited(reviewOf(tester).generate());
      await tester.pumpAndSettle();
      expect(reviews(), 1);
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      await userBack(tester);
      expect(reviews(), 0);
    }, variant: bothPlatforms);

    testWidgets('a plan that arrives on another tab does not switch tabs and '
        'opens once when the student returns to Plan', (tester) async {
      final h = monday();
      await seedStudent(tester, h);
      final held = _Held()..hold = true;
      await pumpPlan(tester, h, runner: (i) => held.run(i));
      await tester.tap(
        find.widgetWithText(FilledButton, PlanCopy.generatePlan),
      );
      await tester.pump();
      await tester.pump();
      final bar = isIos
          ? find.byType(CupertinoTabBar)
          : find.byType(NavigationBar);
      await tester.tap(find.descendant(of: bar, matching: find.text('Today')));
      await tester.pump(const Duration(seconds: 1));

      held.gates.single.release.complete();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(reviewState(tester).hasProposal, isTrue);
      expect(find.text(PlanCopy.reviewTitle), findsNothing, reason: 'Today');
      expect(find.text('Study now'), findsNothing);
      expect(reviews(), lessThanOrEqualTo(1));

      held.hold = false;
      await goToTab(tester, 'Plan');
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      expect(reviews(), 1);
    }, variant: bothPlatforms);
  });
}
