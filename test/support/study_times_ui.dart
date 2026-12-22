import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/availability/presentation/study_times_copy.dart';

import 'plan_harness.dart';
import 'plan_ui.dart';
import 'scripted_dates.dart';
import 'ui_helpers.dart';

/// Opens Settings from the current tab's header and then Settings > Study
/// times.
Future<void> openStudyTimes(WidgetTester tester) async {
  if (isIos) {
    await tester.tap(find.bySemanticsLabel('Settings').first);
  } else {
    await tester.tap(find.byTooltip('Settings'));
  }
  await tester.pumpAndSettle();
  // Below the fold on a short window at large text.
  await tester.ensureVisible(find.text(StudyTimesCopy.title));
  await tester.pumpAndSettle();
  await tester.tap(find.text(StudyTimesCopy.title));
  await tester.pumpAndSettle();
}

/// The chip of a study time, by what a screen reader says
/// ("Monday, 18:00 to 21:00, edit").
Finder studyChip(String day, String from, String to) =>
    find.bySemanticsLabel('$day, $from to $to, edit');

Finder addChip(String day) => find.bySemanticsLabel('Add study time, $day');

/// Brings [finder] into view in the editor's scroll view and taps it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

/// Adds a study time on [day] with the form's start and end already chosen.
Future<void> addStudyTime(WidgetTester tester, String day) async {
  await tapVisible(tester, addChip(day));
  await tapSave(tester);
}

/// Waits in real time, at most [limit], until [done] is true (a database write
/// reaching a stream), then lets the widgets catch up. Fails when it never is.
Future<void> waitUntil(
  WidgetTester tester,
  bool Function() done, {
  Duration limit = const Duration(seconds: 5),
}) async {
  await tester.runAsync(() async {
    final end = DateTime.now().add(limit);
    while (!done() && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  });
  await tester.pumpAndSettle();
  expect(done(), isTrue, reason: 'not reached within $limit');
}

/// Taps a form's delete action and confirms the question that follows.
Future<void> confirmDelete(WidgetTester tester, String action) async {
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
  await tapDialogButton(tester, 'Delete');
}

/// Text of an inline error shown in the open form.
Finder formError(String message) => find.text(message);

/// The start and end shown in the open study-time or busy-time form.
Finder pickerValue(String label, String value) =>
    find.bySemanticsLabel('$label, $value');

/// The editor's Undo snackbar action.
Finder undoAction() => find.widgetWithText(SnackBarAction, 'Undo');

/// Seeds study times by repository, outside the fake-async zone.
Future<void> seedWindows(
  WidgetTester tester,
  PlanHarness h,
  List<(int day, int start, int end)> windows,
) async {
  await tester.runAsync(() async {
    for (final (day, start, end) in windows) {
      await h.availability.addWindow(
        StudyWindowInput(dayOfWeek: day, startMinute: start, endMinute: end),
      );
    }
  });
}

/// Pumps the app on [h] (Monday 12 October 2026, 09:00 in Manila) and opens
/// Settings > Study times. [minutes] and [dates] script what the pickers
/// answer, in the order the forms ask.
Future<void> openEditor(
  WidgetTester tester,
  PlanHarness h, {
  List<int?> minutes = const [],
  List<String> dates = const [],
  ScriptedDates? script,
  List<Override> overrides = const [],
  double width = 400,
  double height = 1400,
}) async {
  await pumpPlan(
    tester,
    h,
    openPlanTab: false,
    width: width,
    height: height,
    overrides: [
      ScriptedMinutes(minutes).override,
      (script ?? ScriptedDates(dates)).override,
      ...overrides,
    ],
  );
  await openStudyTimes(tester);
}

/// Taps a form row by its spoken label ("Start, 18:00").
Future<void> tapRow(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.bySemanticsLabel(label));
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsLabel(label));
  await tester.pumpAndSettle();
}

/// Rows of the stored study times as (weekday, start, end), by weekday and
/// start.
Future<List<(int, int, int)>> storedWindows(
  WidgetTester tester,
  PlanHarness h,
) async => (await tester.runAsync(
  () async => [
    for (final w in await h.availability.windows())
      (w.dayOfWeek, w.startMinute, w.endMinute),
  ],
))!;
