import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/grouped_list.dart';

import '../../fixtures/seed_semester.dart';
import '../../support/pump_app.dart';
import '../../support/scripted_dates.dart';
import '../../support/ui_helpers.dart';

/// The full task form after the BD5 design gate (critique 2026-10-13): native
/// grouped rows on iOS, Material fields on Android, one order on both, and an
/// "End of day" switch in place of an always-visible optional time field.
const _tall = 3200.0;

Future<AppDatabase> openForm(
  WidgetTester tester, {
  ScriptedDates? dates,
  bool seed = false,
}) async {
  final db = await testDatabase(tester, seed: seed);
  await pumpApp(
    tester,
    height: _tall,
    database: db,
    overrides: [?dates?.override],
  );
  await goToTab(tester, 'Tasks');
  await openNewTaskForm(tester);
  return db;
}

double _top(WidgetTester tester, String label) =>
    tester.getTopLeft(find.text(label)).dy;

Future<Map<String, Object?>> savedTask(
  WidgetTester tester,
  AppDatabase db,
) async => (await rowOf(tester, db, 'SELECT * FROM tasks'))!;

void main() {
  group('order', () {
    testWidgets('Title, Deadline, Subject, Type, Estimate, Priority, then the '
        'details', (tester) async {
      await openForm(tester);
      final order = [
        'Title',
        'Deadline',
        'End of day',
        'Subject',
        'Type',
        'Estimate',
        'Priority',
        'More details',
        'Grade weight (optional)',
        'Description (optional)',
        'Milestones',
        'Repeat weekly',
      ];
      for (var i = 1; i < order.length; i++) {
        expect(
          _top(tester, order[i]),
          greaterThan(_top(tester, order[i - 1])),
          reason: '${order[i]} comes after ${order[i - 1]}',
        );
      }
    }, variant: bothPlatforms);

    testWidgets('the deadline and the estimate are on the first screen of a '
        'phone, not below the fold', (tester) async {
      final db = await testDatabase(tester);
      await pumpApp(tester, width: 390, height: 844, database: db);
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      for (final label in ['Deadline', 'Estimate']) {
        expect(
          tester.getBottomLeft(find.text(label)).dy,
          lessThan(844),
          reason: '$label is visible without scrolling',
        );
      }
    }, variant: bothPlatforms);
  });

  group('End of day', () {
    testWidgets('is on by default; there is no always-visible time field', (
      tester,
    ) async {
      await openForm(tester);
      expect(switchValue(tester, 'End of day'), isTrue);
      expect(find.text('Time'), findsNothing);
      expect(find.text('Time (optional)'), findsNothing);
      expect(find.text('Clear time'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('switching it off reveals a Time row at 09:00 and the '
        'deadline reads with that time; back on removes it', (tester) async {
      final db = await openForm(tester);
      await typeInto(tester, 0, 'Timed');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);

      await tapSwitch(tester, 'End of day');
      expect(switchValue(tester, 'End of day'), isFalse);
      expect(find.text('Time'), findsOneWidget);
      expect(find.text('09:00'), findsOneWidget);
      expect(find.text('Due Mon 12 Oct, 09:00'), findsOneWidget);

      await tapSwitch(tester, 'End of day');
      expect(find.text('Time'), findsNothing);
      expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);

      await tapSwitch(tester, 'End of day');
      await tester.tap(find.text('09:00'));
      await tester.pumpAndSettle();
      await confirmTimePicker(tester);
      await tapSave(tester);
      expect((await savedTask(tester, db))['deadline_minute'], 540);
    }, variant: bothPlatforms);

    testWidgets('a date alone still saves as 23:59', (tester) async {
      final db = await openForm(tester);
      await typeInto(tester, 0, 'Date only');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tapSave(tester);
      expect((await savedTask(tester, db))['deadline_minute'], 1439);
    }, variant: bothPlatforms);
  });

  group('the date picker window', () {
    testWidgets('a new task opens it at most a year back', (tester) async {
      final dates = ScriptedDates([]);
      await openForm(tester, dates: dates);
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      expect(dates.firsts.single, CivilDate(2025, 10, 12));
    }, variant: bothPlatforms);

    testWidgets('editing keeps an older deadline pickable', (tester) async {
      final dates = ScriptedDates([]);
      final db = await testDatabase(tester);
      await tester.runAsync(
        () => db.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, '
          'deadline_minute, estimated_minutes, created_at, updated_at) '
          "VALUES ('ancient', 'Ancient', 'assignment', '2024-01-05', 1439, 60, 1, 1), "
          "('recent', 'Recent', 'assignment', '2026-10-01', 1439, 60, 2, 2)",
        ),
      );
      await pumpApp(
        tester,
        height: _tall,
        database: db,
        overrides: [dates.override],
      );
      await goToTab(tester, 'Tasks');
      await scrollTo(tester, find.text('Ancient'));
      await tester.tap(find.text('Ancient'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Due Fri 5 Jan, end of day'));
      await tester.pumpAndSettle();
      expect(dates.firsts.single, CivilDate(2024, 1, 5));
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Discard changes?'), findsNothing, reason: 'prompt');
      expect(find.text('Edit task'), findsNothing, reason: 'back on the list');
      await tester.tap(find.text('Recent'));
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsOneWidget);
      await tester.tap(find.text('Due Thu 1 Oct, end of day'));
      await tester.pumpAndSettle();
      expect(dates.firsts.last, CivilDate(2025, 10, 12));
    }, variant: bothPlatforms);
  });

  group('iOS: grouped rows', () {
    testWidgets('sections, label-left value-right rows, no outlined boxes', (
      tester,
    ) async {
      await openForm(tester);
      expect(find.byType(GroupedSection), findsNWidgets(6));
      expect(find.byType(TextField), findsNothing);
      for (final field in tester.widgetList<CupertinoTextField>(
        find.byType(CupertinoTextField),
      )) {
        expect(field.decoration, isNull, reason: 'no outlined box');
      }
      // Subject: the label at the leading edge, the value at the trailing
      // edge, on one line.
      final label = tester.getTopLeft(find.text('Subject'));
      final value = tester.getTopRight(find.text('No subject'));
      expect(value.dx, greaterThan(label.dx + 100));
      expect((value.dy - label.dy).abs(), lessThan(6));
      // The Estimate sits on one row with its unit after the number.
      expect(find.text('min'), findsOneWidget);
      expect(
        (tester.getTopLeft(find.text('min')).dy - _top(tester, 'Estimate'))
            .abs(),
        lessThan(16),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('section headers are 13 pt regular system text', (
      tester,
    ) async {
      await openForm(tester);
      for (final header in ['More details', 'Milestones']) {
        final style = tester.widget<Text>(find.text(header)).style!;
        expect(style.fontSize, 13, reason: header);
        expect(style.fontWeight, FontWeight.w400, reason: header);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('every field and row is at least 44 pt tall', (tester) async {
      await openForm(tester);
      for (final element in find.byType(CupertinoTextField).evaluate()) {
        expect(
          (element.renderObject! as RenderBox).size.height,
          greaterThanOrEqualTo(44),
        );
      }
      for (final element in find.byType(GroupedRow).evaluate()) {
        expect(
          (element.renderObject! as RenderBox).size.height,
          greaterThanOrEqualTo(44),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the priority segments are at least 44 pt tall', (
      tester,
    ) async {
      await openForm(tester);
      for (final label in ['Low', 'Medium', 'High']) {
        final box = tester.getSize(
          find
              .ancestor(
                of: find.text(label),
                matching: find.byType(ConstrainedBox),
              )
              .first,
        );
        expect(box.height, greaterThanOrEqualTo(44), reason: label);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('Android: Material fields', () {
    testWidgets('outlined Material fields, no grouped sections', (
      tester,
    ) async {
      await openForm(tester);
      // Title, estimate, grade weight, description.
      expect(find.byType(TextField), findsNWidgets(4));
      expect(find.byType(GroupedSection), findsNothing);
      expect(find.byType(CupertinoTextField), findsNothing);
      final outline = Theme.of(tester.element(find.byType(TextField).first))
          .colorScheme
          .outline;
      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        final border = field.decoration!.enabledBorder! as OutlineInputBorder;
        expect(border.borderSide.color, outline);
      }
      // The estimate carries its unit as a suffix.
      expect(find.text('min'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('everything it did before still works', () {
    testWidgets('validation shows inline next to each field, all at once', (
      tester,
    ) async {
      await openForm(tester, seed: true);
      await typeInto(tester, 1, '0');
      await tapSave(tester);
      expect(find.text('Enter a title.'), findsOneWidget);
      expect(find.text('Choose a deadline.'), findsOneWidget);
      expect(find.text('Enter minutes from 1 to 10000.'), findsOneWidget);
      expect(
        _top(tester, 'Enter a title.'),
        greaterThan(_top(tester, 'Title')),
      );
      expect(
        _top(tester, 'Enter a title.'),
        lessThan(_top(tester, 'Deadline')),
      );
      expect(
        _top(tester, 'Enter minutes from 1 to 10000.'),
        greaterThan(_top(tester, 'Estimate')),
      );
    }, variant: bothPlatforms);

    testWidgets('a saved task lands in the database with its subject and '
        'details', (tester) async {
      final db = await openForm(tester, seed: true);
      await typeInto(tester, 0, 'Everything');
      await tester.tap(find.text('No subject'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Calculus II');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await typeInto(tester, 2, '20');
      await tester.tap(find.text('Add milestone'));
      await tester.pumpAndSettle();
      await typeInto(tester, 4, 'Step one');
      await tapSave(tester);
      final task = (await rowOf(
        tester,
        db,
        "SELECT * FROM tasks WHERE title = 'Everything'",
      ))!;
      expect(task['subject_id'], SeedSemester.calculus);
      expect(task['grade_weight_pct'], 20);
      final milestone = await rowOf(
        tester,
        db,
        "SELECT title FROM milestones WHERE title = 'Step one'",
      );
      expect(milestone, isNotNull);
    }, variant: bothPlatforms);
  });
}
