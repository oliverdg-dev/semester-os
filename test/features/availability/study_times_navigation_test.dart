import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/scripted_dates.dart';
import '../../support/study_times_ui.dart';
import '../../support/ui_helpers.dart';

/// Where the editor can be reached from (Settings, the Plan tab's empty state,
/// the proposal review) and how it is left: Back, the iOS edge swipe, Android
/// system Back, with and without unsaved edits.
PlanHarness newHarness() => PlanHarness(now: '2026-10-12 01:00');

/// A form under test: how to open it, dirty it, and tell it is open.
class StudyForm {
  const StudyForm(
    this.name,
    this.open,
    this.edit,
    this.title,
    this.clean,
    this.initialMinute,
  );

  final String name;
  final Future<void> Function(WidgetTester) open;
  final Future<void> Function(WidgetTester) edit;
  final String title;
  final String clean;

  /// The start the form opens with.
  final int initialMinute;
}

final _forms = [
  StudyForm(
    'study time',
    (tester) => tapVisible(tester, addChip('Monday')),
    (tester) => tapRow(tester, 'Start, 18:00'),
    'Add study time',
    'Start, 18:00',
    18 * 60,
  ),
  StudyForm(
    'busy time',
    (tester) => tapVisible(tester, find.text('Add busy time')),
    (tester) => tapRow(tester, 'Start, 09:00'),
    'Add busy time',
    'Start, 09:00',
    9 * 60,
  ),
];

Future<void> open(
  WidgetTester tester,
  StudyForm form, {
  List<int?>? minutes,
}) async {
  await openEditor(tester, newHarness(), minutes: minutes ?? [at(19), at(9)]);
  await form.open(tester);
  expect(find.text(form.title), findsWidgets);
}

Future<void> leaveWithBack(WidgetTester tester) =>
    isIos ? tapBackButton(tester) : systemBack(tester);

Finder prompt() => find.text('Discard changes?');

void main() {
  for (final form in _forms) {
    group('${form.name} form', () {
      testWidgets('Back with no edits leaves without asking', (tester) async {
        await open(tester, form);
        await leaveWithBack(tester);
        expect(prompt(), findsNothing);
        expect(find.text('Save'), findsNothing, reason: 'back on the editor');
        expect(find.text('Study times'), findsWidgets);
      }, variant: bothPlatforms);

      testWidgets('Back with edits asks; Keep editing keeps them', (
        tester,
      ) async {
        await open(tester, form);
        await form.edit(tester);
        expect(find.bySemanticsLabel(form.clean), findsNothing);
        await leaveWithBack(tester);
        expect(prompt(), findsOneWidget);
        expect(find.text("Your changes haven't been saved."), findsOneWidget);
        await tapDialogButton(tester, 'Keep editing');
        expect(find.text(form.title), findsWidgets);
        expect(find.text('Save'), findsOneWidget);
        expect(find.bySemanticsLabel(form.clean), findsNothing, reason: 'kept');
      }, variant: bothPlatforms);

      testWidgets('Discard leaves and saves nothing', (tester) async {
        await open(tester, form);
        await form.edit(tester);
        await leaveWithBack(tester);
        await tapDialogButton(tester, 'Discard');
        expect(prompt(), findsNothing);
        expect(find.text('Save'), findsNothing);
        expect(find.text('Study time added'), findsNothing);
        expect(find.text('Busy time added'), findsNothing);
      }, variant: bothPlatforms);

      testWidgets('putting the value back is no change', (tester) async {
        await open(tester, form, minutes: [at(19), form.initialMinute]);
        await form.edit(tester);
        await tapRow(tester, 'Start, 19:00');
        await leaveWithBack(tester);
        expect(prompt(), findsNothing);
      }, variant: bothPlatforms);

      testWidgets('the Android back button on the bar asks too', (
        tester,
      ) async {
        await open(tester, form);
        await form.edit(tester);
        await tapBackButton(tester);
        expect(prompt(), findsOneWidget);
      }, variant: bothPlatforms);

      testWidgets('iOS edge swipe asks with edits and goes back without', (
        tester,
      ) async {
        await open(tester, form);
        await form.edit(tester);
        await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
        await tester.pumpAndSettle();
        expect(prompt(), findsOneWidget);
        await tapDialogButton(tester, 'Keep editing');
        expect(find.text('Save'), findsOneWidget);
        await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
        await tester.pumpAndSettle();
        await tapDialogButton(tester, 'Discard');
        expect(find.text('Save'), findsNothing);

        await form.open(tester);
        await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
        await tester.pumpAndSettle();
        expect(prompt(), findsNothing);
        expect(find.text('Save'), findsNothing);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    });
  }

  group('entry points', () {
    testWidgets('Settings lists "Study times" and opens the editor; Back '
        'returns to Settings', (tester) async {
      final h = newHarness();
      await pumpPlan(tester, h, openPlanTab: false);
      await tester.tap(
        isIos
            ? find.bySemanticsLabel('Settings').first
            : find.byTooltip('Settings'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Study times'), findsOneWidget);
      expect(find.text('When you can study each week'), findsOneWidget);
      await tester.tap(find.text('Study times'));
      await tester.pumpAndSettle();
      expect(find.text('Every week'), findsOneWidget);
      await leaveWithBack(tester);
      expect(find.text('Planning defaults'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Settings reaches it from every tab, inside that tab', (
      tester,
    ) async {
      final h = newHarness();
      await pumpPlan(tester, h, openPlanTab: false);
      for (final tab in ['Today', 'Plan', 'Tasks', 'Insights']) {
        await goToTab(tester, tab);
        await openStudyTimes(tester);
        expect(find.text('Every week'), findsOneWidget, reason: tab);
        await goToTab(tester, tab);
      }
    }, variant: bothPlatforms);

    testWidgets('Plan "Set study times" opens it; Back returns to Plan', (
      tester,
    ) async {
      final h = newHarness();
      await tester.runAsync(
        () => h.addTask('Essay', estimate: 60, date: '2026-10-16'),
      );
      await pumpPlan(tester, h);
      expect(find.text(PlanCopy.noStudyTimesHeadline), findsOneWidget);
      await tester.tap(find.text('Set study times'));
      await tester.pumpAndSettle();
      expect(find.text('Every week'), findsOneWidget);
      await addStudyTime(tester, 'Friday');
      await leaveWithBack(tester);
      expect(find.text(PlanCopy.noStudyTimesHeadline), findsNothing);
      expect(find.text(PlanCopy.generatePlan), findsOneWidget);
      expect(find.text(PlanCopy.title), findsWidgets);
    }, variant: bothPlatforms);

    testWidgets('the Plan empty state with no open task has no such button', (
      tester,
    ) async {
      final h = newHarness();
      await pumpPlan(tester, h);
      expect(find.text('Set study times'), findsNothing);
      expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('the review offers "Add study time"', () {
    Future<void> review(
      WidgetTester tester,
      PlanHarness h, {
      double width = 400,
      SchedulerRunner? runner,
    }) async {
      final ids = await seedStudent(tester, h);
      await pumpPlan(
        tester,
        h,
        width: width,
        height: 1200,
        runner: runner,
        overrides: [
          ScriptedMinutes([at(20), at(21)]).override,
        ],
      );
      await presentProposal(
        tester,
        handmadeProposal(
          zone: h.zone,
          generatedAtUtcMs: h.now.millisecondsSinceEpoch,
          added: [(ids.essay, h.ms('2026-10-13', 16), 60)],
          unscheduled: [
            sched.UnscheduledItem(
              taskKey: ids.essay,
              minutes: 90,
              reason: sched.UnscheduledReason.notEnoughTime,
            ),
            sched.UnscheduledItem(
              taskKey: ids.reading,
              minutes: 60,
              reason: sched.UnscheduledReason.noAvailability,
            ),
            sched.UnscheduledItem(
              taskKey: ids.reading,
              minutes: 60,
              reason: sched.UnscheduledReason.beyondPlanningWindow,
            ),
          ],
          warnings: const [sched.TermOverload(120)],
        ),
      );
    }

    testWidgets('once for the "Doesn\'t fit" section, whatever its rows, not '
        'for planned-later', (tester) async {
      await review(tester, newHarness());
      expect(find.text('Add study time'), findsOneWidget);
      expect(find.text('No study times set'), findsOneWidget);
      expect(find.text("Doesn't fit before its deadline"), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a term overload alone offers it too', (tester) async {
      final h = newHarness();
      final ids = await seedStudent(tester, h);
      await pumpPlan(tester, h, height: 1200);
      await presentProposal(
        tester,
        handmadeProposal(
          zone: h.zone,
          generatedAtUtcMs: h.now.millisecondsSinceEpoch,
          added: [(ids.essay, h.ms('2026-10-13', 16), 60)],
          warnings: const [sched.TermOverload(120)],
        ),
      );
      expect(find.text('Add study time'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('it opens the editor on top of the review; a change builds '
        'the proposal again', (tester) async {
      final h = newHarness();
      await review(tester, h);
      expect(reviewState(tester).proposal!.id, 'handmade');
      await tester.tap(find.text('Add study time').first);
      await tester.pumpAndSettle();
      expect(find.text('Every week'), findsOneWidget);
      await tapVisible(tester, addChip('Monday'));
      await tapRow(tester, 'Start, 18:00');
      await tapRow(tester, 'End, 21:00');
      await tapSave(tester);
      await waitUntil(
        tester,
        () =>
            containerOf(tester).read(studyWindowsProvider).value?.isNotEmpty ??
            false,
      );
      await leaveWithBack(tester); // editor to review
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      expect(reviewState(tester).proposal, isNotNull);
      expect(
        reviewState(tester).proposal!.id,
        isNot('handmade'),
        reason: 'built again from the new study times',
      );
    }, variant: bothPlatforms);

    testWidgets('leaving the editor with nothing changed keeps the proposal', (
      tester,
    ) async {
      final h = newHarness();
      await review(tester, h);
      await tester.tap(find.text('Add study time').first);
      await tester.pumpAndSettle();
      await leaveWithBack(tester);
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      expect(reviewState(tester).proposal!.id, 'handmade');
    }, variant: bothPlatforms);

    testWidgets('the side panel on an expanded window works the same', (
      tester,
    ) async {
      final h = newHarness();
      await review(tester, h, width: 1024);
      await tester.tap(find.text('Add study time').first);
      await tester.pumpAndSettle();
      expect(find.text('Every week'), findsOneWidget);
      await leaveWithBack(tester);
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      expect(reviewState(tester).proposal!.id, 'handmade');
    }, variant: bothPlatforms);

    testWidgets('the side panel: a change builds the proposal again, and '
        'Accept waits until the new one is there', (tester) async {
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      Future<sched.ScheduleResult> held(sched.SchedulerInput input) async {
        await release.future;
        return sched.plan(input);
      }

      final h = newHarness();
      await review(tester, h, width: 1024, runner: held);
      expect(find.text('Review plan'), findsWidgets, reason: 'side panel');
      await tester.tap(find.text('Add study time').first);
      await tester.pumpAndSettle();
      await tapVisible(tester, addChip('Monday'));
      await tapRow(tester, 'Start, 18:00');
      await tapRow(tester, 'End, 21:00');
      await tapSave(tester);
      await waitUntil(
        tester,
        () =>
            containerOf(tester).read(studyWindowsProvider).value?.isNotEmpty ??
            false,
      );
      // Back to the review; the rebuild is running, so its spinner never lets
      // the page settle: step the clock instead.
      if (isIos) {
        await tester.tap(find.byType(CupertinoNavigationBarBackButton));
      } else {
        await tester.binding.handlePopRoute();
      }
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final accept = appButton(AppButtonKind.filled, PlanCopy.accept);
      expect(accept, findsOneWidget);
      expect(
        tester.widget<AppButton>(accept).onPressed,
        isNull,
        reason: 'the proposal is being built again',
      );
      expect(reviewState(tester).proposal!.id, 'handmade');

      release.complete();
      await tester.pumpAndSettle();
      expect(reviewState(tester).proposal!.id, isNot('handmade'));
      expect(tester.widget<AppButton>(accept).onPressed, isNotNull);
    }, variant: bothPlatforms);
  });
}
