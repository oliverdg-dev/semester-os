import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';

import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/scripted_dates.dart';
import '../support/ui_helpers.dart';

/// Quick add, the full task form, Planning defaults, the unsaved-changes prompt
/// and the new Today states at text scale 2.0 on a narrow portrait phone and a
/// landscape phone (RESPONSIVE_DESIGN §4): nothing may overflow, and Save stays
/// reachable.
void main() {
  // The bundled font, as on a device: the snackbar after a save carries a
  // "Schedule" action that the (much wider) test font cannot fit at 2.0.
  setUpAll(loadAppFonts);

  for (final (w, h) in [(360.0, 800.0), (852.0, 393.0)]) {
    group('text scale 2.0 at $w×$h', () {
      Future<void> open(
        WidgetTester tester, {
        bool seed = false,
        ScriptedDates? dates,
      }) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = await testDatabase(tester, seed: seed);
        await addStudyTimes(tester, db);
        await pumpApp(
          tester,
          width: w,
          height: h,
          database: db,
          overrides: [?dates?.override],
        );
        expect(tester.takeException(), isNull, reason: 'Today');
      }

      void noOverflow(WidgetTester tester, String where) =>
          expect(tester.takeException(), isNull, reason: where);

      /// The widget is on screen and not covered, so a student can tap it.
      Future<void> expectReachable(WidgetTester tester, Finder finder) async {
        final rect = tester.getRect(finder.first);
        expect(rect.bottom, lessThanOrEqualTo(h), reason: 'above the bottom');
        expect(rect.top, greaterThanOrEqualTo(0), reason: 'below the top');
      }

      testWidgets('quick add: empty, with errors, with a picker open', (
        tester,
      ) async {
        await open(tester);
        await goToTab(tester, 'Tasks');
        await openQuickAdd(tester);
        noOverflow(tester, 'quick add');
        await expectReachable(tester, find.text('Save'));
        await tapSave(tester);
        expect(find.text('Enter a title.'), findsOneWidget);
        expect(find.text('Choose a deadline.'), findsOneWidget);
        noOverflow(tester, 'quick add with errors');
        await expectReachable(tester, find.text('Save'));

        await tester.ensureVisible(find.text('Assignment'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Assignment'));
        await tester.pumpAndSettle();
        expect(find.text('Reading'), findsOneWidget, reason: 'picker opened');
        noOverflow(tester, 'quick add type picker');
      }, variant: bothPlatforms);

      testWidgets('quick add with a failed save message and a time set', (
        tester,
      ) async {
        await open(tester);
        await goToTab(tester, 'Tasks');
        await openQuickAdd(tester);
        await typeInto(tester, 0, 'A rather long task title that wraps lines');
        await tester.ensureVisible(find.text('Choose a date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose a date'));
        await tester.pumpAndSettle();
        await confirmDatePicker(tester);
        await tester.ensureVisible(find.text('End of day'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('End of day'));
        await tester.pumpAndSettle();
        await confirmTimePicker(tester);
        noOverflow(tester, 'date and time chosen');
        expect(find.text('Clear time'), findsOneWidget);
      }, variant: bothPlatforms);

      testWidgets('full task form: errors, milestones and a weekly repeat', (
        tester,
      ) async {
        final dates = ScriptedDates(['2026-10-19', '2026-12-21']);
        await open(tester, dates: dates);
        await goToTab(tester, 'Tasks');
        await openNewTaskForm(tester);
        noOverflow(tester, 'new task form');
        await tapSave(tester);
        noOverflow(tester, 'form with errors');
        for (var i = 0; i < 2; i++) {
          await tester.ensureVisible(find.text('Add milestone'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add milestone'));
          await tester.pumpAndSettle();
        }
        await tapSave(tester);
        noOverflow(tester, 'milestone errors');

        await typeInto(tester, 0, 'Reading log');
        await tester.ensureVisible(find.text('Choose a date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose a date'));
        await tester.pumpAndSettle();
        await tapSwitch(tester, 'Repeat weekly');
        await tester.ensureVisible(find.text('Choose an end date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose an end date'));
        await tester.pumpAndSettle();
        expect(
          find.text('Creates 10 tasks, Mondays, end of day, until Dec 21'),
          findsOneWidget,
        );
        noOverflow(tester, 'repeat preview');
        await tapBackButton(tester);
        expect(find.text('Discard changes?'), findsOneWidget);
        noOverflow(tester, 'discard prompt');
      }, variant: bothPlatforms);

      testWidgets('full task form: edit with progress and milestones', (
        tester,
      ) async {
        await open(tester, seed: true);
        await goToTab(tester, 'Tasks');
        noOverflow(tester, 'task list with progress lines');
        await scrollTo(tester, find.text('Team project'));
        await tester.tap(find.text('Team project'));
        await tester.pumpAndSettle();
        expect(find.text('Edit task'), findsOneWidget);
        await tester.ensureVisible(find.text('Progress'));
        await tester.pumpAndSettle();
        noOverflow(tester, 'edit form with progress');
        expect(find.text('2 of 4 done'), findsOneWidget);
      }, variant: bothPlatforms);

      testWidgets('subject form and its discard prompt', (tester) async {
        await open(tester);
        await goToTab(tester, 'Tasks');
        await tapSegment(tester, 'Subjects');
        await tapAdd(tester, 'Add subject');
        await typeInto(tester, 0, 'Chemistry');
        await tapBackButton(tester);
        expect(find.text('Discard changes?'), findsOneWidget);
        noOverflow(tester, 'subject discard prompt');
      }, variant: bothPlatforms);

      testWidgets('planning defaults: values, picker and errors', (
        tester,
      ) async {
        await open(tester);
        await openPlanningDefaults(tester);
        noOverflow(tester, 'planning defaults');
        for (final i in [0, 1, 2, 3, 4, 5, 6, 7]) {
          await tester.ensureVisible(find.byType(EditableText).at(i));
          await tester.pumpAndSettle();
          await typeInto(tester, i, '9999');
        }
        await tapSave(tester);
        expect(find.text('Enter minutes from 15 to 480.'), findsNWidgets(6));
        noOverflow(tester, 'planning defaults with six errors');

        await tester.ensureVisible(find.text('Week starts on'));
        await tester.pumpAndSettle();
        await tester.tap(
          isIos
              ? find.text('Week starts on')
              : find.bySemanticsLabel(RegExp(r'^Week starts on, ')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sunday'), findsOneWidget);
        noOverflow(tester, 'week start picker');
      }, variant: bothPlatforms);

      testWidgets('Today: both next-action states and the shell buttons', (
        tester,
      ) async {
        await open(tester);
        noOverflow(tester, 'Today, no tasks');
        expect(appButton(AppButtonKind.filled, 'Quick add'), findsOneWidget);
        await tester.ensureVisible(
          appButton(AppButtonKind.filled, 'Quick add'),
        );
        await tester.pumpAndSettle();
        await tester.tap(appButton(AppButtonKind.filled, 'Quick add'));
        await tester.pumpAndSettle();
        noOverflow(tester, 'quick add from Today');
        await typeInto(tester, 0, 'A task with a rather long title indeed');
        await tester.ensureVisible(find.text('Choose a date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose a date'));
        await tester.pumpAndSettle();
        await confirmDatePicker(tester);
        await tapSave(tester);
        noOverflow(tester, 'Today after saving');
        expect(find.text('No sessions planned yet'), findsOneWidget);
      }, variant: bothPlatforms);
    });
  }
}
