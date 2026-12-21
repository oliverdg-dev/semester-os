import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';

import '../fixtures/seed_semester.dart';
import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

const _tall = 2400.0;

Future<AppDatabase> openTasks(WidgetTester tester, {bool seed = true}) async {
  final db = await testDatabase(tester, seed: seed);
  await pumpApp(tester, height: _tall, database: db);
  await goToTab(tester, 'Tasks');
  return db;
}

Future<void> openSubjectsSegment(WidgetTester tester) async {
  await tapSegment(tester, 'Subjects');
}

String _text(WidgetTester tester, int index) => tester
    .widget<EditableText>(find.byType(EditableText).at(index))
    .controller
    .text;

void main() {
  group('subject form', () {
    testWidgets('creates a subject with name, code and a palette color', (
      tester,
    ) async {
      final db = await openTasks(tester, seed: false);
      await openSubjectsSegment(tester);
      await tapAdd(tester, 'Add subject');
      expect(find.text('New subject'), findsOneWidget);

      await typeInto(tester, 0, '  Chemistry ');
      await typeInto(tester, 1, 'CHEM 101');
      await tester.tap(find.bySemanticsLabel('Plum'));
      await tester.pump();
      await tapSave(tester);

      expect(find.text('New subject'), findsNothing, reason: 'form closed');
      expect(find.text('Subject added'), findsOneWidget);
      expect(find.text('Chemistry'), findsOneWidget);
      expect(find.text('CHEM 101'), findsOneWidget);
      final row = (await rowOf(tester, db, 'SELECT * FROM subjects'))!;
      expect(row['name'], 'Chemistry');
      expect(row['course_code'], 'CHEM 101');
      expect(row['color_index'], 1);
    }, variant: bothPlatforms);

    testWidgets('a new subject starts with the first unused palette color', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await openSubjectsSegment(tester);
      await tapAdd(tester, 'Add subject');
      await typeInto(tester, 0, 'Chemistry');
      await tapSave(tester);
      final row = (await rowOf(
        tester,
        db,
        "SELECT color_index FROM subjects WHERE name = 'Chemistry'",
      ))!;
      expect(row['color_index'], 4, reason: 'seed uses 0-3');
    }, variant: bothPlatforms);

    testWidgets('the palette has ten named colors and marks the selection', (
      tester,
    ) async {
      await openTasks(tester, seed: false);
      await openSubjectsSegment(tester);
      await tapAdd(tester, 'Add subject');
      for (final name in [
        'Blue',
        'Plum',
        'Green',
        'Rose',
        'Orange',
        'Olive',
        'Ochre',
        'Sky',
        'Slate',
        'Brown',
      ]) {
        expect(find.bySemanticsLabel(name), findsOneWidget, reason: name);
      }
      expect(
        find.byIcon(isIos ? CupertinoIcons.check_mark : Icons.check),
        findsOneWidget,
      );
      await tester.tap(find.bySemanticsLabel('Slate'));
      await tester.pump();
      expect(
        find.byIcon(isIos ? CupertinoIcons.check_mark : Icons.check),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('an empty name shows an inline error and keeps the form', (
      tester,
    ) async {
      final db = await openTasks(tester, seed: false);
      await openSubjectsSegment(tester);
      await tapAdd(tester, 'Add subject');
      await typeInto(tester, 1, 'CHEM 101');
      await tapSave(tester);
      expect(find.text('Enter a name.'), findsOneWidget);
      expect(find.text('New subject'), findsOneWidget);
      expect(_text(tester, 1), 'CHEM 101', reason: 'entered data is kept');
      expect(await rowOf(tester, db, 'SELECT * FROM subjects'), isNull);

      await typeInto(tester, 0, 'Chemistry');
      expect(
        find.text('Enter a name.'),
        findsNothing,
        reason: 'cleared on edit',
      );
    }, variant: bothPlatforms);

    testWidgets('name 100 saves, 101 shows the limit; code 21 shows it too', (
      tester,
    ) async {
      final db = await openTasks(tester, seed: false);
      await openSubjectsSegment(tester);
      await tapAdd(tester, 'Add subject');
      await typeInto(tester, 0, 'n' * 101);
      await typeInto(tester, 1, 'c' * 21);
      await tapSave(tester);
      expect(find.text('Use 100 characters or fewer.'), findsOneWidget);
      expect(find.text('Use 20 characters or fewer.'), findsOneWidget);
      expect(_text(tester, 0), 'n' * 101);

      await typeInto(tester, 0, 'n' * 100);
      await typeInto(tester, 1, 'c' * 20);
      await tapSave(tester);
      expect(find.text('New subject'), findsNothing);
      final row = (await rowOf(
        tester,
        db,
        'SELECT name, course_code FROM subjects',
      ))!;
      expect((row['name'] as String).length, 100);
      expect((row['course_code'] as String).length, 20);
    }, variant: bothPlatforms);

    testWidgets('editing a subject shows its values and saves the changes', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await openSubjectsSegment(tester);
      await tester.tap(find.text('Calculus II'));
      await tester.pumpAndSettle();
      expect(find.text('Edit subject'), findsOneWidget);
      expect(_text(tester, 0), 'Calculus II');
      expect(_text(tester, 1), 'MATH 201');

      await typeInto(tester, 0, 'Calculus III');
      await typeInto(tester, 1, '');
      await tester.tap(find.bySemanticsLabel('Brown'));
      await tester.pump();
      await tapSave(tester);

      expect(find.text('Subject saved'), findsOneWidget);
      expect(find.text('Calculus III'), findsOneWidget);
      expect(find.text('Calculus II'), findsNothing);
      expect(find.text('MATH 201'), findsNothing);
      final row = (await rowOf(
        tester,
        db,
        'SELECT * FROM subjects WHERE id = ?',
        [SeedSemester.calculus],
      ))!;
      expect(row['course_code'], isNull);
      expect(row['color_index'], 9);
    }, variant: bothPlatforms);

    testWidgets('a subject deleted while open shows "no longer exists"', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await openSubjectsSegment(tester);
      await tester.tap(find.text('Calculus II'));
      await tester.pumpAndSettle();
      await asyncDb(
        tester,
        () => db.customStatement(
          'UPDATE subjects SET deleted_at = 5 WHERE id = ?',
          [SeedSemester.calculus],
        ),
      );
      await typeInto(tester, 0, 'Calculus III');
      await tapSave(tester);
      expect(find.textContaining('SEM-DATA-002'), findsOneWidget);
      expect(find.text('Edit subject'), findsOneWidget, reason: 'data kept');
    }, variant: bothPlatforms);

    testWidgets('a failed save keeps what was typed and shows SEM-DB-003', (
      tester,
    ) async {
      final db = await openTasks(tester, seed: false);
      await tester.runAsync(
        () => db.customStatement(
          'CREATE TRIGGER no_subjects BEFORE INSERT ON subjects '
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        ),
      );
      await openSubjectsSegment(tester);
      await tapAdd(tester, 'Add subject');
      await typeInto(tester, 0, 'Chemistry');
      await tapSave(tester);
      expect(
        find.text("Couldn't save. Nothing was changed. (SEM-DB-003)"),
        findsOneWidget,
      );
      expect(find.text('New subject'), findsOneWidget);
      expect(_text(tester, 0), 'Chemistry');
    }, variant: bothPlatforms);
  });

  group('task form', () {
    testWidgets('creates a task: type default estimate, Medium, incomplete', (
      tester,
    ) async {
      final db = await openTasks(tester, seed: false);
      await openNewTaskForm(tester);
      expect(find.text('New task'), findsOneWidget);
      await typeInto(tester, 0, '  Read the paper ');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
      await tapSave(tester);

      expect(find.text('Task added.'), findsOneWidget);
      expect(find.text('Read the paper'), findsOneWidget);
      expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
      final row = (await rowOf(tester, db, 'SELECT * FROM tasks'))!;
      expect(row['title'], 'Read the paper');
      expect(row['type'], 'assignment');
      expect(row['estimated_minutes'], 120);
      expect(row['priority'], 'medium');
      expect(row['status'], 'incomplete');
      expect(row['completed_at'], isNull);
      expect(row['deadline_date'], '2026-10-12');
      expect(row['deadline_minute'], 1439);
      expect(row['subject_id'], isNull);
    }, variant: bothPlatforms);

    testWidgets('the chosen type sets the estimate (Exam = 240)', (
      tester,
    ) async {
      final db = await openTasks(tester, seed: false);
      await openNewTaskForm(tester);
      await typeInto(tester, 0, 'Final');
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      expect(find.text('Reading'), findsOneWidget);
      await tapSheetAction(tester, 'Exam');
      expect(find.text('Exam'), findsOneWidget);
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tapSave(tester);
      final row = (await rowOf(
        tester,
        db,
        'SELECT type, estimated_minutes FROM tasks',
      ))!;
      expect(row['type'], 'exam');
      expect(row['estimated_minutes'], 240);
    }, variant: bothPlatforms);

    testWidgets('a task can be given a subject, and "No subject" clears it', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await openNewTaskForm(tester);
      await typeInto(tester, 0, 'Lab');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tester.tap(find.text('No subject'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Calculus II');
      await tapSave(tester);
      var row = (await rowOf(
        tester,
        db,
        "SELECT subject_id FROM tasks WHERE title = 'Lab'",
      ))!;
      expect(row['subject_id'], SeedSemester.calculus);

      await tester.tap(find.text('Lab'));
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsOneWidget);
      await tester.tap(find.text('Calculus II').last);
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'No subject');
      await tapSave(tester);
      row = (await rowOf(
        tester,
        db,
        "SELECT subject_id FROM tasks WHERE title = 'Lab'",
      ))!;
      expect(row['subject_id'], isNull);
    }, variant: bothPlatforms);

    testWidgets('dismissing a picker leaves the value alone', (tester) async {
      await openTasks(tester, seed: false);
      await openNewTaskForm(tester);
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Cancel');
      expect(find.text('Assignment'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('cancelling the date picker leaves the deadline empty', (
      tester,
    ) async {
      await openTasks(tester, seed: false);
      await openNewTaskForm(tester);
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a date'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('empty title and no deadline show both errors, data kept', (
      tester,
    ) async {
      final db = await openTasks(tester, seed: false);
      await openNewTaskForm(tester);
      await tapSave(tester);
      expect(find.text('Enter a title.'), findsOneWidget);
      expect(find.text('Choose a deadline.'), findsOneWidget);
      expect(await rowOf(tester, db, 'SELECT * FROM tasks'), isNull);

      await typeInto(tester, 0, 'Essay');
      await tapSave(tester);
      expect(find.text('Enter a title.'), findsNothing);
      expect(find.text('Choose a deadline.'), findsOneWidget);
      expect(_text(tester, 0), 'Essay');
    }, variant: bothPlatforms);

    testWidgets('title 200 saves, 201 shows the limit', (tester) async {
      final db = await openTasks(tester, seed: false);
      await openNewTaskForm(tester);
      await typeInto(tester, 0, 't' * 201);
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tapSave(tester);
      expect(find.text('Use 200 characters or fewer.'), findsOneWidget);
      expect(_text(tester, 0), 't' * 201);
      expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);

      await typeInto(tester, 0, 't' * 200);
      await tapSave(tester);
      final row = (await rowOf(tester, db, 'SELECT title FROM tasks'))!;
      expect((row['title'] as String).length, 200);
    }, variant: bothPlatforms);

    testWidgets('editing keeps priority, estimate, description and time', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await tester.tap(find.text('Midterm exam'));
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsOneWidget);
      expect(_text(tester, 0), 'Midterm exam');
      expect(find.text('Due Wed 21 Oct, 09:00'), findsOneWidget);
      expect(find.text('Exam'), findsOneWidget);
      expect(find.text('Calculus II'), findsOneWidget);

      await typeInto(tester, 0, 'Midterm exam (rescheduled)');
      await tapSave(tester);
      expect(find.text('Task saved'), findsOneWidget);
      expect(find.text('Midterm exam (rescheduled)'), findsOneWidget);
      final row = (await rowOf(tester, db, 'SELECT * FROM tasks WHERE id = ?', [
        SeedSemester.midterm,
      ]))!;
      expect(row['priority'], 'high');
      expect(row['estimated_minutes'], 240);
      expect(row['grade_weight_pct'], 30);
      expect(row['description'], 'Chapters 1 to 7. Closed book.');
      expect(row['deadline_minute'], 540);
      expect(row['subject_id'], SeedSemester.calculus);
    }, variant: bothPlatforms);

    testWidgets('editing a completed task keeps it completed', (tester) async {
      final db = await openTasks(tester);
      await tester.tap(find.text('Problem set 4'));
      await tester.pumpAndSettle();
      await typeInto(tester, 0, 'Problem set 4 (graded)');
      await tapSave(tester);
      final row = (await rowOf(
        tester,
        db,
        'SELECT status, completed_at FROM tasks WHERE id = ?',
        [SeedSemester.problemSet4],
      ))!;
      expect(row['status'], 'completed');
      expect(row['completed_at'], isNotNull);
    }, variant: bothPlatforms);

    testWidgets('the row menu Edit opens the same form', (tester) async {
      await openTasks(tester);
      await rowAction(tester, name: 'Memory quiz', action: 'Edit');
      expect(find.text('Edit task'), findsOneWidget);
      expect(_text(tester, 0), 'Memory quiz');
    }, variant: bothPlatforms);

    testWidgets('a task deleted while the form is open is reported', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await tester.tap(find.text('Memory quiz'));
      await tester.pumpAndSettle();
      await asyncDb(
        tester,
        () => db.customStatement(
          'UPDATE tasks SET deleted_at = 5 WHERE id = ?',
          [SeedSemester.memoryQuiz],
        ),
      );
      await tapSave(tester);
      expect(find.textContaining('SEM-DATA-002'), findsOneWidget);
      expect(find.text('Edit task'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the form uses the platform controls', (tester) async {
      await openTasks(tester, seed: false);
      await openNewTaskForm(tester);
      // Title, estimate, grade weight and description.
      expect(
        find.byType(isIos ? CupertinoTextField : TextField),
        findsNWidgets(4),
      );
      expect(
        find.byType(isIos ? CupertinoNavigationBar : AppBar),
        findsOneWidget,
      );
      // Labels sit above the fields, never as placeholders only.
      for (final label in [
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
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    }, variant: bothPlatforms);
  });
}
