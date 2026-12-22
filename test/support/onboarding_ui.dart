import 'dart:ui' show CheckedState;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/features/onboarding/domain/onboarding.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';

import 'plan_harness.dart';
import 'plan_ui.dart';
import 'pump_app.dart';
import 'study_times_ui.dart';
import 'ui_helpers.dart';

/// Pumps the real app on [h]'s database with the first-run decision switched
/// on (an empty database opens onboarding). Monday 12 October 2026, 09:00 in
/// Manila unless [h] says otherwise.
Future<void> pumpOnboarding(
  WidgetTester tester,
  PlanHarness h, {
  double width = 400,
  double height = 900,
  List<Override> overrides = const [],
  bool settle = true,
}) => pumpApp(
  tester,
  width: width,
  height: height,
  database: h.db,
  clock: h.clock,
  onboarding: true,
  settle: settle,
  overrides: [...planOverrides(h), ...overrides],
);

/// Scrolls to the text [label] and taps it.
Future<void> tapText(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).first);
  await tester.pumpAndSettle();
}

/// The stored mark (`settings.onboarding_completed_at`).
Future<int?> storedMark(WidgetTester tester, PlanHarness h) async =>
    (await tester.runAsync(
      () => h.db
          .customSelect('SELECT onboarding_completed_at AS m FROM settings')
          .getSingle(),
    ))!.read<int?>('m');

/// The settings row's three planning choices and the theme.
Future<(int session, int breaks, int limit, String theme)> storedChoices(
  WidgetTester tester,
  PlanHarness h,
) async {
  final row = (await tester.runAsync(
    () => h.db
        .customSelect(
          'SELECT preferred_session_minutes AS s, break_minutes AS b, '
          'daily_limit_minutes AS l, theme_mode AS t FROM settings',
        )
        .getSingle(),
  ))!;
  return (
    row.read<int>('s'),
    row.read<int>('b'),
    row.read<int>('l'),
    row.read<String>('t'),
  );
}

/// The router of the running app.
GoRouter routerOf(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first));

/// Walks the default path to the daily limit step: Get started, Continue on
/// the study times (presets already ticked by the caller), Continue on the
/// session length.
Future<void> toLimitsStep(WidgetTester tester) async {
  await tapText(tester, OnboardingCopy.continueLabel);
  await tapText(tester, OnboardingCopy.continueLabel);
}

/// The first-run walk up to the study times step.
Future<void> getStarted(WidgetTester tester) async {
  await tapText(tester, OnboardingCopy.getStarted);
}

/// Where Today is shown (its date line is on screen and no onboarding step).
Finder get onToday => find.text('Today');

/// Rows of the stored study times as (weekday, start, end).
Future<List<(int, int, int)>> windowsOf(WidgetTester tester, PlanHarness h) =>
    storedWindows(tester, h);

/// The minutes selected in the [index]th segmented control of the page.
int selectedMinutes(WidgetTester tester, int index) => isIos
    ? tester
          .widgetList<CupertinoSlidingSegmentedControl<int>>(
            find.byType(CupertinoSlidingSegmentedControl<int>),
          )
          .elementAt(index)
          .groupValue!
    : tester
          .widgetList<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .elementAt(index)
          .selected
          .single;

/// Whether [preset]'s row is ticked: the checkbox on Android, the row's
/// checked state for a screen reader on iOS.
bool presetChecked(WidgetTester tester, StudyPreset preset) {
  if (!isIos) {
    return tester
        .widget<CheckboxListTile>(
          find.widgetWithText(CheckboxListTile, preset.label),
        )
        .value!;
  }
  final days = preset == StudyPreset.weekends
      ? OnboardingCopy.weekendsDays
      : OnboardingCopy.weekdayEveningsDays;
  return tester
          .getSemantics(find.bySemanticsLabel('${preset.label}, $days'))
          .flagsCollection
          .isChecked ==
      CheckedState.isTrue;
}
