import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_strip.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/study_times_ui.dart';
import '../../support/ui_helpers.dart';

/// The walk a real install makes, from nothing: no study times were seeded
/// and the task comes from quick add. Every step is a tap on the real UI; the
/// database is only read, to show what was written.
void main() {
  testWidgets('empty install: add a task, Set study times, add one, back to '
      'Plan, generate, review, accept, sessions listed', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00'); // Mon 12 Oct, 09:00 Manila
    await pumpPlan(tester, h, openPlanTab: false);

    // A task through quick add: "Essay", due tomorrow.
    await goToTab(tester, 'Tasks');
    await openQuickAdd(tester);
    await typeInto(tester, 0, 'Essay');
    await tester.tap(find.text('Tomorrow').last);
    await tester.pumpAndSettle();
    await tapSave(tester);

    // Plan: the dead end is gone.
    await goToTab(tester, 'Plan');
    expect(find.text(PlanCopy.noStudyTimesHeadline), findsOneWidget);
    expect(find.text(PlanCopy.noStudyTimesMessage), findsOneWidget);
    expect(find.text(PlanCopy.generatePlan), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Set study times'));
    await tester.pumpAndSettle();

    // Study times: seven empty days, Monday first.
    expect(find.text('Study times'), findsWidgets);
    for (final day in StudyDays.all) {
      expect(addChip(day), findsOneWidget, reason: day);
    }

    // Add Monday 18:00-21:00 (the form opens on it) and save.
    await addStudyTime(tester, 'Monday');
    expect(find.text('Study time added'), findsOneWidget);
    expect(studyChip('Monday', '18:00', '21:00'), findsOneWidget);

    // Back returns to Plan, which now offers the plan.
    await tapBackButtonOrSystem(tester);
    expect(find.text(PlanCopy.noStudyTimesHeadline), findsNothing);
    expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
    await tapPlanAction(tester, PlanCopy.generatePlan);
    expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
    await tester.ensureVisible(
      find.widgetWithText(FilledButton, PlanCopy.accept),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, PlanCopy.accept));
    await tester.pumpAndSettle();
    expect(find.text(PlanCopy.planUpdated), findsOneWidget);

    // The sessions are listed on the Plan tab.
    // A phone: the day strip over the chosen day (today).
    expect(find.byType(DayStrip), findsOneWidget);
    expect(find.text('Essay'), findsWidgets);
    final rows = await tester.runAsync(
      () => h.db
          .customSelect(
            'SELECT planned_start, planned_end FROM study_sessions '
            'WHERE deleted_at IS NULL ORDER BY planned_start',
          )
          .get(),
    );
    expect(rows, isNotEmpty);
    final first = h.zone.fromInstant(rows!.first.read<int>('planned_start'));
    expect(first.date.toIso(), '2026-10-12');
    expect(first.minuteOfDay, 18 * 60, reason: 'inside the 18:00-21:00 time');
  }, variant: bothPlatforms);
}

abstract final class StudyDays {
  static const all = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
}

Future<void> tapBackButtonOrSystem(WidgetTester tester) =>
    tapBackButton(tester);
