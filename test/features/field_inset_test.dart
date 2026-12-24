import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';

import '../fixtures/seed_semester.dart';
import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// Typed text and picked values start the same distance into their field
/// (DESIGN_SYSTEM §9).

/// The start of the text of every field on screen, measured from the field's
/// left edge: typed text, and the value of a picker.
List<double> _androidInsets(WidgetTester tester) => [
  for (final field in find.byType(TextField).evaluate())
    tester
            .getTopLeft(
              find.descendant(
                of: find.byWidget(field.widget),
                matching: find.byType(EditableText),
              ),
            )
            .dx -
        tester.getTopLeft(find.byWidget(field.widget)).dx,
  for (final picker in find.byType(PickerField).evaluate())
    () {
      final box = find.descendant(
        of: find.byWidget(picker.widget),
        matching: find.byType(InkWell),
      );
      final value = find.descendant(of: box, matching: find.byType(Text));
      return tester.getTopLeft(value.first).dx - tester.getTopLeft(box).dx;
    }(),
];

Future<void> _openForm(WidgetTester tester, String form) async {
  switch (form) {
    case 'Edit task':
      await goToTab(tester, 'Tasks');
      await scrollTo(tester, find.text('Midterm exam'));
      await tester.ensureVisible(find.text('Midterm exam'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Midterm exam'));
      await tester.pumpAndSettle();
    case 'New subject':
      await goToTab(tester, 'Tasks');
      await tapSegment(tester, 'Subjects');
      await tapAdd(tester, 'Add subject');
    case 'Planning defaults':
      await openPlanningDefaults(tester);
  }
}

void main() {
  setUpAll(loadAppFonts);

  for (final form in ['Edit task', 'New subject', 'Planning defaults']) {
    for (final (width, height, scale, brightness) in [
      (360.0, 800.0, 1.0, Brightness.light),
      (360.0, 800.0, 2.0, Brightness.dark),
      (852.0, 393.0, 1.3, Brightness.light),
      (1280.0, 800.0, 1.0, Brightness.dark),
    ]) {
      testWidgets('$form at $width×$height, text $scale, ${brightness.name}', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final db = await testDatabase(tester, seed: true);
        await tester.runAsync(
          () => db.customStatement(
            "UPDATE tasks SET subject_id = '${SeedSemester.calculus}' "
            "WHERE id = '${SeedSemester.midterm}'",
          ),
        );
        await pumpApp(tester, width: width, height: height, database: db);
        await _openForm(tester, form);

        final insets = _androidInsets(tester);
        expect(insets.length, greaterThanOrEqualTo(2), reason: form);
        expect(insets, everyElement(moreOrLessEquals(Space.fieldInset)));
        if (form == 'Edit task') {
          expect(find.byType(PickerField), findsAtLeast(3));
          expect(find.byType(TextField), findsAtLeast(2));
        }
        // The inset changed no height: a one-line picker is as tall as a
        // one-line text field.
        if (form == 'Edit task' && scale == 1.0) {
          final picker = find.descendant(
            of: find.byType(PickerField).first,
            matching: find.byType(InkWell),
          );
          expect(
            tester.getSize(picker).height,
            moreOrLessEquals(50, epsilon: 2),
          );
        }
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }
  }

  testWidgets('iOS: typed text starts where the row labels do', (tester) async {
    final db = await testDatabase(tester, seed: true);
    await pumpApp(tester, database: db);
    await _openForm(tester, 'Edit task');
    final title = tester.getTopLeft(find.byType(EditableText).first).dx;
    final picker = find.byType(PickerField).first;
    final label = find.descendant(
      of: picker,
      matching: find.text(tester.widget<PickerField>(picker).label),
    );
    expect(title, moreOrLessEquals(tester.getTopLeft(label).dx));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
