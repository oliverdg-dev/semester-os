import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/presentation/proposal_review_body.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// The item's Verify step in one place: the tap target (48 dp, 44 pt on iOS),
/// label and contrast guidelines on Today, every Plan layout, Tasks (with two
/// panes and an item open) and the proposal review, light and dark. In the
/// test font: its solid glyphs give the contrast check the real colors, where
/// thin anti-aliased text reads lower than it is.
Future<void> _meets(WidgetTester tester, String where) async {
  expect(tester.takeException(), isNull, reason: where);
  await expectLater(
    tester,
    meetsGuideline(isIos ? iOSTapTargetGuideline : androidTapTargetGuideline),
  );
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

PlanHarness? _harness;
({String essay, String reading})? _ids;

Future<void> _openTasks(WidgetTester tester) => goToTab(tester, 'Tasks');

Future<void> _openEssay(WidgetTester tester) async {
  await _openTasks(tester);
  await tester.tap(find.text('Essay').first);
  await tester.pumpAndSettle();
  expect(find.byType(TaskFormScreen), findsOneWidget);
}

Future<void> _review(WidgetTester tester) async {
  await goToTab(tester, 'Plan');
  await presentRichReview(tester, _harness!, _ids!);
  expect(find.byType(ProposalReviewBody), findsOneWidget);
}

void main() {
  final screens =
      <(String, double, double, double, Future<void> Function(WidgetTester))>[
        ('Today, phone', 390, 844, 1, (t) async {}),
        ('Today, two columns', 700, 1800, 1, (t) async {}),
        ('Today, expanded', 1366, 1024, 1, (t) async {}),
        ('Plan, day strip', 320, 700, 1, (t) => goToTab(t, 'Plan')),
        ('Plan, 3-day grid', 700, 1800, 1, (t) => goToTab(t, 'Plan')),
        ('Plan, week grid', 1024, 1800, 1, (t) => goToTab(t, 'Plan')),
        ('Plan, large text', 390, 844, 1.5, (t) => goToTab(t, 'Plan')),
        ('Tasks, list', 390, 844, 1, _openTasks),
        ('Tasks, form', 390, 844, 1, _openEssay),
        ('Tasks, two panes', 1024, 900, 1, _openEssay),
        ('Tasks, two panes at large text', 1194, 834, 1.5, _openEssay),
        ('proposal, page', 390, 2400, 1, _review),
        ('proposal, side panel', 1024, 2400, 1, _review),
        ('proposal at text 2.0', 390, 2400, 2, _review),
      ];

  for (final (name, width, height, scale, open) in screens) {
    for (final dark in [false, true]) {
      testWidgets('$name, ${dark ? 'dark' : 'light'}', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final h = layoutHarness();
        final ids = await seedWeek(tester, h);
        _harness = h;
        _ids = (essay: ids.essay, reading: ids.reading);
        await pumpPlan(
          tester,
          h,
          width: width,
          height: height,
          openPlanTab: false,
        );
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        await open(tester);
        // A blank or still loading page meets every guideline: it has to
        // show the student's work first.
        if (name.startsWith('Today')) {
          expect(find.textContaining('Essay'), findsWidgets, reason: name);
          expect(find.textContaining('Reading'), findsWidgets, reason: name);
        } else if (name.startsWith('Plan')) {
          expect(find.textContaining('Essay'), findsWidgets, reason: name);
          expect(find.textContaining('Update plan'), findsOneWidget);
        } else if (name.startsWith('Tasks')) {
          // The pushed form of a narrow window covers the list.
          if (name != 'Tasks, form') {
            expect(find.text('Essay'), findsWidgets, reason: name);
            expect(find.text('Reading'), findsOneWidget, reason: name);
          }
        }
        final handle = tester.ensureSemantics();
        await _meets(tester, name);
        handle.dispose();
      }, variant: bothPlatforms);
    }
  }
}
