import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';

import 'insights_ui.dart';
import 'plan_harness.dart';
import 'today_ui.dart';
import 'ui_helpers.dart';

/// Tuesday, the day of the harness's "now" (13 Oct 2026, 15:00 in Manila).
const tuesday = DateTime.tuesday;

Future<void> setWeekStart(PlanHarness h, int day) async {
  final now = await h.settings.planningDefaults();
  await h.settings.savePlanningDefaults(now.copyWith(weekStartDay: day));
}

/// [seedBasic] with the week starting on [weekStart].
Future<String> seedReview(PlanHarness h, {int weekStart = tuesday}) async {
  final essay = await seedBasic(h);
  await setWeekStart(h, weekStart);
  return essay;
}

/// Today of the real app, settled.
Future<void> pumpHome(
  WidgetTester tester,
  PlanHarness h, {
  double width = 400,
  double height = 2000,
  SchedulerRunner? runner,
  List<Override> overrides = const [],
}) => pumpToday(
  tester,
  h,
  width: width,
  height: height,
  settle: true,
  runner: runner,
  overrides: overrides,
);

/// The review, opened from the Plan tab.
Future<void> openFromPlan(WidgetTester tester) async {
  await goToTab(tester, 'Plan');
  await tapReviewLink(tester);
}

Future<void> tapReviewLink(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Weekly review').first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Weekly review').first);
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}
