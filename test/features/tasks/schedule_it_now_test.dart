import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// "Schedule it now?" (UX_FLOWS §4): offered once after a new task is saved,
/// never after an edit, and ignoring it writes nothing.
PlanHarness monday() => PlanHarness(now: '2026-10-12 01:00');

Finder scheduleAction() => find.widgetWithText(SnackBarAction, 'Schedule');

Future<void> addViaQuickAdd(WidgetTester tester, String title) async {
  await openQuickAdd(tester);
  await typeInto(tester, 0, title);
  await tester.tap(find.text('Today').last);
  await tester.pumpAndSettle();
}

void main() {
  group('after a new task is saved', () {
    testWidgets('quick add offers it, and Schedule opens the review of a '
        'plan that includes the new task', (tester) async {
      final h = monday();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, openPlanTab: false);
      await goToTab(tester, 'Tasks');
      await addViaQuickAdd(tester, 'Lab report');
      await tapSave(tester);

      expect(find.text('Task added.'), findsOneWidget);
      expect(find.text('Schedule it now?'), findsOneWidget);
      expect(scheduleAction(), findsOneWidget);

      await tester.tap(scheduleAction());
      await tester.pumpAndSettle();

      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      expect(reviewState(tester).proposal, isNotNull);
      final titles = reviewState(tester).proposal!.sessions
          .map((s) => s.taskKey)
          .toSet();
      expect(titles, hasLength(3), reason: 'Essay, Reading and Lab report');
    }, variant: bothPlatforms);

    testWidgets('dismissing it writes nothing and builds no plan', (
      tester,
    ) async {
      final h = monday();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, openPlanTab: false);
      await goToTab(tester, 'Tasks');
      await addViaQuickAdd(tester, 'Lab report');
      await tapSave(tester);
      final before = await asyncDb(tester, () => fullDump(h.db));

      await letSnackBarExpire(tester);

      expect(find.text('Schedule it now?'), findsNothing);
      expect(reviewState(tester).proposal, isNull);
      expect(await asyncDb(tester, () => fullDump(h.db)), before);
      expect(await tester.runAsync(h.sessions.listAll), isEmpty);
    }, variant: bothPlatforms);

    testWidgets('the full form offers it too', (tester) async {
      final h = monday();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, openPlanTab: false);
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      await typeInto(tester, 0, 'Lab report');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tapSave(tester);

      expect(find.text('Task added.'), findsOneWidget);
      expect(find.text('Schedule it now?'), findsOneWidget);
      await tester.tap(scheduleAction());
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('"Save and add another" keeps the sheet open without the '
        'offer, which comes once the sheet closes', (tester) async {
      final h = monday();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, openPlanTab: false);
      await goToTab(tester, 'Tasks');
      await addViaQuickAdd(tester, 'First task');
      await tester.tap(find.text('Save and add another'));
      await tester.pumpAndSettle();

      expect(find.text('"First task" added.'), findsOneWidget);
      expect(find.text('Schedule it now?'), findsNothing);
      expect(scheduleAction(), findsNothing);
      expect(find.text('Title'), findsOneWidget, reason: 'sheet still open');

      await typeInto(tester, 0, 'Second task');
      await tapSave(tester);
      expect(find.text('2 tasks added.'), findsOneWidget);
      expect(find.text('Schedule it now?'), findsOneWidget);
      expect(scheduleAction(), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('when no task was added', () {
    testWidgets('editing a task says "Task saved" and offers nothing', (
      tester,
    ) async {
      final h = monday();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, openPlanTab: false);
      await goToTab(tester, 'Tasks');
      await tester.tap(find.text('Essay'));
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsOneWidget);
      await typeInto(tester, 0, 'Essay v2');
      await tapSave(tester);

      expect(find.text('Task saved'), findsOneWidget);
      expect(find.text('Schedule it now?'), findsNothing);
      expect(scheduleAction(), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a refused save (no title) offers nothing and writes '
        'nothing', (tester) async {
      final h = monday();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, openPlanTab: false);
      await goToTab(tester, 'Tasks');
      final before = await asyncDb(tester, () => fullDump(h.db));
      await openQuickAdd(tester);
      await tapSave(tester);

      expect(find.text('Enter a title.'), findsOneWidget);
      expect(find.text('Schedule it now?'), findsNothing);
      expect(await asyncDb(tester, () => fullDump(h.db)), before);
    }, variant: bothPlatforms);

    testWidgets('cancelling quick add offers nothing', (tester) async {
      final h = monday();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, openPlanTab: false);
      await goToTab(tester, 'Tasks');
      await addViaQuickAdd(tester, 'Never saved');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      // Discarding asks first on Android and iOS alike.
      if (find.text('Discard').evaluate().isNotEmpty) {
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Schedule it now?'), findsNothing);
    }, variant: bothPlatforms);
  });
}
