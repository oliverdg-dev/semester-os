import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/widgets/grouped_list.dart';

import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Settings > Planning defaults. The numeric fields in page order:
/// 0 assignment, 1 project, 2 quiz, 3 exam, 4 reading, 5 other (estimates),
/// 6 significant difference %, 7 significant difference minutes.
const _tall = 1800.0;

/// The visible label of each field, exactly as shown. The estimates sit under
/// the header "Estimates by type (minutes)" and show "min" after the value;
/// the two thresholds sit under "When to suggest a new plan".
const _labels = [
  'Assignment',
  'Project',
  'Quiz',
  'Exam',
  'Reading',
  'Other',
  'Changes by at least',
  'And at least',
];

/// What a screen reader says for each field: the label and the unit.
const _spoken = [
  'Assignment, minutes',
  'Project, minutes',
  'Quiz, minutes',
  'Exam, minutes',
  'Reading, minutes',
  'Other, minutes',
  'Changes by at least, percent',
  'And at least, minutes',
];

/// The unit shown after each value.
const _units = ['min', 'min', 'min', 'min', 'min', 'min', '%', 'min'];

const _columns = [
  'default_estimate_assignment',
  'default_estimate_project',
  'default_estimate_quiz',
  'default_estimate_exam',
  'default_estimate_reading',
  'default_estimate_other',
  'significant_diff_pct',
  'significant_diff_minutes',
];

const _standard = [120, 360, 90, 240, 60, 60, 25, 30];

/// (min, max) of each field, from AppLimits and the plan: estimates 15-480,
/// percentage 5-100, minutes 5-240.
const _ranges = [
  (15, 480),
  (15, 480),
  (15, 480),
  (15, 480),
  (15, 480),
  (15, 480),
  (5, 100),
  (5, 240),
];

const _rangeMessages = [
  'Enter minutes from 15 to 480.',
  'Enter minutes from 15 to 480.',
  'Enter minutes from 15 to 480.',
  'Enter minutes from 15 to 480.',
  'Enter minutes from 15 to 480.',
  'Enter minutes from 15 to 480.',
  'Enter a percentage from 5 to 100.',
  'Enter minutes from 5 to 240.',
];

Future<AppDatabase> openPage(WidgetTester tester) async {
  final db = await testDatabase(tester);
  await pumpApp(tester, height: _tall, database: db);
  await openPlanningDefaults(tester);
  return db;
}

String fieldText(WidgetTester tester, int index) => tester
    .widget<EditableText>(find.byType(EditableText).at(index))
    .controller
    .text;

Future<List<int>> savedValues(WidgetTester tester, AppDatabase db) async {
  final row = (await rowOf(tester, db, 'SELECT * FROM settings'))!;
  return [for (final c in _columns) row[c]! as int];
}

Future<int> dataVersion(WidgetTester tester, AppDatabase db) async =>
    (await rowOf(tester, db, 'SELECT value FROM data_version'))!['value']!
        as int;

/// After a save the page closes onto Settings: open Planning defaults again.
Future<void> reopenFromSettings(WidgetTester tester) async {
  await tester.tap(find.text('Planning defaults'));
  await tester.pumpAndSettle();
}

Future<void> openWeekStartPicker(WidgetTester tester) async {
  // Android: the bordered picker field; iOS: the list row.
  await tester.tap(
    isIos
        ? find.text('Week starts on')
        : find.bySemanticsLabel(RegExp(r'^Week starts on, ')),
  );
  await tester.pumpAndSettle();
}

Future<void> chooseWeekStart(WidgetTester tester, String day) async {
  await openWeekStartPicker(tester);
  await tester.pumpAndSettle();
  await tapSheetAction(tester, day);
}

void main() {
  group('the page', () {
    testWidgets('opens from Settings with the standard values', (tester) async {
      await openPage(tester);
      expect(find.text('Planning defaults'), findsWidgets);
      for (var i = 0; i < _standard.length; i++) {
        expect(fieldText(tester, i), '${_standard[i]}', reason: _labels[i]);
      }
      expect(find.text('Monday'), findsOneWidget);
      // Headers read the same on both platforms: sentence case, with the unit.
      expect(find.text('Estimates by type (minutes)'), findsOneWidget);
      expect(find.text('When to suggest a new plan'), findsOneWidget);
      expect(find.text('ESTIMATES BY TYPE'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('iOS: an inset grouped list; Android: Material fields', (
      tester,
    ) async {
      await openPage(tester);
      if (isIos) {
        expect(find.byType(GroupedSection), findsNWidgets(3));
        expect(find.byType(CupertinoTextField), findsNWidgets(8));
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(CupertinoListTile), findsNothing);
      } else {
        expect(find.byType(TextField), findsNWidgets(8));
        expect(find.byType(GroupedSection), findsNothing);
      }
      final handle = tester.ensureSemantics();
      for (final label in _spoken) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('the unit is stated once: no "(%) (%)" and no "(minutes) '
        '(minutes)" in any label', (tester) async {
      await openPage(tester);
      final handle = tester.ensureSemantics();
      // Visible text: a label never carries its unit in brackets, the unit
      // follows the value.
      for (final label in _labels) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.textContaining('('), findsOneWidget, reason: 'header only');
      expect(find.text('Estimates by type (minutes)'), findsOneWidget);
      expect(find.text('min'), findsNWidgets(7));
      expect(find.text('%'), findsOneWidget);
      // Spoken: each field announces its unit exactly once.
      expect(
        find.bySemanticsLabel(
          RegExp(r'^(?!Estimates by type)[^]*(\(|\)|, \w+, )'),
        ),
        findsNothing,
        reason: 'no bracketed or repeated unit in any field label',
      );
      for (var i = 0; i < _labels.length; i++) {
        expect(find.bySemanticsLabel(_spoken[i]), findsOneWidget);
        expect(find.text(_units[i]), findsWidgets);
      }
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('the threshold rows explain the rule: at least both amounts', (
      tester,
    ) async {
      await openPage(tester);
      expect(
        find.text(
          'SemesterOS suggests a new plan when the time a task really takes '
          'differs from its estimate by at least this percentage and at '
          'least this many minutes.',
        ),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('iOS section headers are 13 pt regular system text and '
        'headings', (tester) async {
      await openPage(tester);
      final handle = tester.ensureSemantics();
      for (final header in [
        'Estimates by type (minutes)',
        'When to suggest a new plan',
      ]) {
        final style = tester.widget<Text>(find.text(header)).style!;
        expect(style.fontSize, 13, reason: header);
        expect(style.fontWeight, FontWeight.w400, reason: header);
        expect(style.fontFamily, kIosSystemFontFamily, reason: header);
        expect(
          tester.getSemantics(find.text(header)).flagsCollection.isHeader,
          isTrue,
          reason: header,
        );
      }
      handle.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('iOS number rows: no decorative boxes, tappable values at '
        'least 44 pt tall', (tester) async {
      await openPage(tester);
      for (final field in tester.widgetList<CupertinoTextField>(
        find.byType(CupertinoTextField),
      )) {
        expect(field.decoration, isNull, reason: 'no outlined box');
      }
      for (final field in find.byType(CupertinoTextField).evaluate()) {
        final size = (field.renderObject! as RenderBox).size;
        expect(size.height, greaterThanOrEqualTo(44));
        expect(size.width, greaterThanOrEqualTo(44));
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('Android number fields keep a 3:1 outline (scheme.outline)', (
      tester,
    ) async {
      await openPage(tester);
      final outline = Theme.of(tester.element(find.byType(TextField).first))
          .colorScheme
          .outline;
      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        final border = field.decoration!.enabledBorder! as OutlineInputBorder;
        expect(border.borderSide.color, outline);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('every field has its label next to or above it', (
      tester,
    ) async {
      await openPage(tester);
      for (final label in [..._labels, 'Week starts on']) {
        expect(
          find.textContaining(label),
          findsWidgets,
          reason: 'a visible label for $label',
        );
      }
    }, variant: bothPlatforms);
  });

  group('editing a default', () {
    testWidgets('changes the next quick add, not the tasks already there', (
      tester,
    ) async {
      final db = await openPage(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // A task made before the edit takes the old default.
      await goToTab(tester, 'Tasks');
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'Before');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tapSave(tester);

      await goToTab(tester, 'Today');
      await openPlanningDefaults(tester);
      final versionBefore = await dataVersion(tester, db);
      await typeInto(tester, 0, '200');
      await tapSave(tester);
      expect(find.text('Planning defaults saved'), findsOneWidget);
      expect(find.text('Week starts on'), findsNothing, reason: 'closed');
      expect(
        await dataVersion(tester, db),
        versionBefore,
        reason: 'a planning default is not a scheduling input',
      );

      await goToTab(tester, 'Tasks');
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'After');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tapSave(tester);

      final rows = {
        for (final title in ['Before', 'After'])
          title: (await rowOf(
            tester,
            db,
            'SELECT estimated_minutes FROM tasks WHERE title = ?',
            [title],
          ))!['estimated_minutes'],
      };
      expect(rows, {'Before': 120, 'After': 200});
    }, variant: bothPlatforms);

    testWidgets('every type default is used by the matching type', (
      tester,
    ) async {
      final db = await openPage(tester);
      for (var i = 0; i < 6; i++) {
        await typeInto(tester, i, '${(i + 1) * 30}');
      }
      await tapSave(tester);
      expect(await savedValues(tester, db), [
        30,
        60,
        90,
        120,
        150,
        180,
        25,
        30,
      ]);

      await goToTab(tester, 'Tasks');
      const types = [
        'Assignment',
        'Project',
        'Quiz',
        'Exam',
        'Reading',
        'Other',
      ];
      for (var i = 0; i < types.length; i++) {
        await openQuickAdd(tester);
        await typeInto(tester, 0, '${types[i]} task');
        await tester.tap(find.text('Choose a date'));
        await tester.pumpAndSettle();
        await confirmDatePicker(tester);
        if (i > 0) {
          await tester.tap(find.text('Assignment').last);
          await tester.pumpAndSettle();
          await tapSheetAction(tester, types[i]);
        }
        await tapSave(tester);
        final row = (await rowOf(
          tester,
          db,
          'SELECT estimated_minutes FROM tasks WHERE title = ?',
          ['${types[i]} task'],
        ))!;
        expect(row['estimated_minutes'], (i + 1) * 30, reason: types[i]);
      }
    }, variant: bothPlatforms);
  });

  group('out-of-range values show field errors and keep what was typed', () {
    for (var field = 0; field < _labels.length; field++) {
      final (lo, hi) = _ranges[field];
      testWidgets(
        '${_labels[field]}: $lo and $hi save; ${lo - 1} and ${hi + 1} '
        'do not',
        (tester) async {
          final db = await openPage(tester);
          for (final (bad, good) in [(lo - 1, lo), (hi + 1, hi)]) {
            await typeInto(tester, field, '$bad');
            await tapSave(tester);
            expect(
              find.text(_rangeMessages[field]),
              findsOneWidget,
              reason: '$bad is refused',
            );
            expect(find.text('Planning defaults saved'), findsNothing);
            expect(
              fieldText(tester, field),
              '$bad',
              reason: 'typed value kept',
            );
            expect(
              await savedValues(tester, db),
              _standard,
              reason: 'nothing written',
            );
            // Only this field is marked.
            for (final other in _rangeMessages.toSet()) {
              if (other != _rangeMessages[field]) {
                expect(find.text(other), findsNothing);
              }
            }

            // Typing clears the field's error.
            await typeInto(tester, field, '$good');
            expect(find.text(_rangeMessages[field]), findsNothing);
            await tapSave(tester);
            expect(find.text('Planning defaults saved'), findsOneWidget);
            final saved = await savedValues(tester, db);
            expect(saved[field], good, reason: 'boundary $good saves');
            // Back to the standard value for the next round.
            await reopenFromSettings(tester);
            await typeInto(tester, field, '${_standard[field]}');
            await tapSave(tester);
            await letSnackBarExpire(tester);
            await reopenFromSettings(tester);
          }
        },
        variant: bothPlatforms,
      );
    }

    testWidgets('several bad fields show every error at once', (tester) async {
      final db = await openPage(tester);
      await typeInto(tester, 0, '14');
      await typeInto(tester, 3, '481');
      await typeInto(tester, 6, '101');
      await typeInto(tester, 7, '4');
      await tapSave(tester);
      expect(find.text('Enter minutes from 15 to 480.'), findsNWidgets(2));
      expect(find.text('Enter a percentage from 5 to 100.'), findsOneWidget);
      expect(find.text('Enter minutes from 5 to 240.'), findsOneWidget);
      expect(
        find.byIcon(
          isIos ? CupertinoIcons.exclamationmark_circle : Icons.error_outline,
        ),
        findsNWidgets(4),
        reason: 'each error has an icon',
      );
      expect(await savedValues(tester, db), _standard);
      expect(fieldText(tester, 0), '14');
      expect(fieldText(tester, 3), '481');
      expect(fieldText(tester, 6), '101');
      expect(fieldText(tester, 7), '4');
    }, variant: bothPlatforms);

    testWidgets('an error sits under its own field', (tester) async {
      await openPage(tester);
      await typeInto(tester, 3, '999');
      await tapSave(tester);
      final error = tester.getTopLeft(
        find.text('Enter minutes from 15 to 480.'),
      );
      final exam = tester.getTopLeft(find.text('Exam'));
      final reading = tester.getTopLeft(find.text('Reading'));
      expect(error.dy, greaterThan(exam.dy));
      expect(error.dy, lessThan(reading.dy));
    }, variant: bothPlatforms);

    testWidgets('empty and non-numeric text are refused like out of range', (
      tester,
    ) async {
      final db = await openPage(tester);
      await typeInto(tester, 1, '');
      await typeInto(tester, 2, 'abc');
      await typeInto(tester, 6, '2.5');
      await tapSave(tester);
      expect(find.text('Enter minutes from 15 to 480.'), findsNWidgets(2));
      expect(find.text('Enter a percentage from 5 to 100.'), findsOneWidget);
      expect(await savedValues(tester, db), _standard);
    }, variant: bothPlatforms);

    testWidgets('surrounding spaces are tolerated', (tester) async {
      final db = await openPage(tester);
      await typeInto(tester, 0, '  45 ');
      await tapSave(tester);
      expect((await savedValues(tester, db))[0], 45);
    }, variant: bothPlatforms);
  });

  group('week start day', () {
    testWidgets('all seven weekdays can be chosen and are saved', (
      tester,
    ) async {
      final db = await openPage(tester);
      const days = [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      for (var iso = 1; iso <= 7; iso++) {
        // Pick a different day than the one showing, then save.
        final other = days[iso % 7];
        await chooseWeekStart(tester, days[iso - 1]);
        expect(find.text(days[iso - 1]), findsOneWidget);
        await tapSave(tester);
        final row = (await rowOf(
          tester,
          db,
          'SELECT week_start_day FROM settings',
        ))!;
        expect(row['week_start_day'], iso, reason: days[iso - 1]);
        await reopenFromSettings(tester);
        expect(find.text(days[iso - 1]), findsOneWidget, reason: 'reopened');
        expect(find.text(other), findsNothing);
      }
    }, variant: bothPlatforms);

    testWidgets('the picker marks the current day and offers all seven', (
      tester,
    ) async {
      await openPage(tester);
      await openWeekStartPicker(tester);
      for (final day in [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ]) {
        expect(find.text(day), findsWidgets, reason: day);
      }
      expect(
        find.byIcon(isIos ? CupertinoIcons.check_mark : Icons.check),
        findsOneWidget,
      );
    }, variant: bothPlatforms);
  });

  group('a failed save', () {
    testWidgets('keeps everything typed and shows SEM-DB-003', (tester) async {
      final db = await openPage(tester);
      await tester.runAsync(
        () => db.customStatement(
          'CREATE TRIGGER no_settings BEFORE UPDATE ON settings '
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        ),
      );
      await typeInto(tester, 0, '200');
      await typeInto(tester, 7, '45');
      await chooseWeekStart(tester, 'Friday');
      await tapSave(tester);
      expect(
        find.text("Couldn't save. Nothing was changed. (SEM-DB-003)"),
        findsOneWidget,
      );
      expect(find.text('Planning defaults saved'), findsNothing);
      expect(fieldText(tester, 0), '200');
      expect(fieldText(tester, 7), '45');
      expect(find.text('Friday'), findsOneWidget);
      expect(await savedValues(tester, db), _standard);
    }, variant: bothPlatforms);
  });
}
