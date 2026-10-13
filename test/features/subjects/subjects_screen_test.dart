import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';

import '../../fixtures/seed_semester.dart';
import '../../support/pump_app.dart';
import '../../support/repo_harness.dart' show dumpData;
import '../../support/ui_helpers.dart';

const _tall = 2400.0;

Future<AppDatabase> openSubjects(
  WidgetTester tester, {
  bool seed = true,
  bool emptySubject = false,
}) async {
  final db = await testDatabase(tester, seed: seed);
  if (emptySubject) {
    await tester.runAsync(
      () => db.customStatement(
        'INSERT INTO subjects (id, name, color_index, created_at, updated_at) '
        "VALUES ('empty-subject', 'Art History', 5, 1, 1)",
      ),
    );
  }
  await pumpApp(tester, height: _tall, database: db);
  await goToTab(tester, 'Tasks');
  await tapSegment(tester, 'Subjects');
  return db;
}

/// Chooses what happens to the tasks, on the platform's own control: Android
/// selects the radio then presses Delete, iOS taps the action in the sheet.
Future<void> chooseFate(
  WidgetTester tester, {
  required bool deleteTasks,
}) async {
  final label = deleteTasks
      ? 'Delete its tasks too'
      : 'Keep its tasks without a subject';
  if (isIos) {
    await tester.tap(
      find.descendant(
        of: find.byType(CupertinoActionSheet),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  } else {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    await tapDialogButton(tester, 'Delete');
  }
}

Future<int> liveTaskCount(WidgetTester tester, AppDatabase db) async =>
    (await rowOf(
          tester,
          db,
          'SELECT COUNT(*) AS n FROM tasks WHERE deleted_at IS NULL',
        ))!['n']!
        as int;

void main() {
  group('subject rows', () {
    testWidgets('show swatch, name, code, open count and next deadline', (
      tester,
    ) async {
      await openSubjects(tester, emptySubject: true);
      for (final name in [
        'Calculus II',
        'Intro to Psychology',
        'Software Engineering',
        'Academic Writing',
        'Art History',
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.text('2 open · next due Wed 14 Oct'), findsOneWidget);
      expect(find.text('3 open · next due Thu 15 Oct'), findsOneWidget);
      expect(find.text('2 open · next due Wed 28 Oct'), findsOneWidget);
      expect(find.text('1 open · next due Fri 30 Oct'), findsOneWidget);
      expect(find.text('No tasks yet'), findsOneWidget);
      expect(find.text('CS 340'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('counts update when a task is completed', (tester) async {
      await openSubjects(tester);
      await tapSegment(tester, 'Tasks');
      await tester.tap(find.byTooltip('Mark Problem set 5 complete'));
      await tester.pumpAndSettle();
      await tapSegment(tester, 'Subjects');
      expect(find.text('1 open · next due Wed 21 Oct'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('delete a subject with no tasks', () {
    testWidgets('asks a plain question with no choice', (tester) async {
      await openSubjects(tester, emptySubject: true);
      await rowAction(tester, name: 'Art History', action: 'Delete');
      expect(find.text('Delete Art History?'), findsOneWidget);
      expect(find.text('This subject has no tasks.'), findsOneWidget);
      expect(find.text('Keep its tasks without a subject'), findsNothing);
      expect(find.text('Delete its tasks too'), findsNothing);
      expect(
        find.byType(isIos ? CupertinoAlertDialog : AlertDialog),
        findsOneWidget,
      );
      expect(find.byType(CupertinoActionSheet), findsNothing);
      expect(find.byType(RadioListTile<Object>), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('Cancel keeps the subject', (tester) async {
      await openSubjects(tester, emptySubject: true);
      await rowAction(tester, name: 'Art History', action: 'Delete');
      await tapDialogButton(tester, 'Cancel');
      expect(find.text('Art History'), findsOneWidget);
      expect(find.text('Subject deleted'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('Delete removes it and Undo brings it back', (tester) async {
      final db = await openSubjects(tester, emptySubject: true);
      final before = await tester.runAsync(() => dumpData(db));
      await rowAction(tester, name: 'Art History', action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      expect(find.text('Art History'), findsNothing);
      expect(find.text('Subject deleted'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Art History'), findsOneWidget);
      expect(await tester.runAsync(() => dumpData(db)), before);
    }, variant: bothPlatforms);

    testWidgets('a subject whose only tasks are deleted counts as empty', (
      tester,
    ) async {
      final db = await openSubjects(tester);
      await tester.runAsync(
        () => db.customStatement(
          'UPDATE tasks SET deleted_at = 1 WHERE subject_id = ?',
          [SeedSemester.writing],
        ),
      );
      await tester.pumpAndSettle();
      await rowAction(tester, name: 'Academic Writing', action: 'Delete');
      expect(find.text('This subject has no tasks.'), findsOneWidget);
      expect(find.text('Delete its tasks too'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('delete a subject with tasks', () {
    testWidgets('both options are offered, with the task count', (
      tester,
    ) async {
      await openSubjects(tester);
      await rowAction(tester, name: 'Calculus II', action: 'Delete');
      expect(find.text('Delete Calculus II?'), findsOneWidget);
      expect(find.text('It has 3 tasks.'), findsOneWidget);
      expect(find.text('Keep its tasks without a subject'), findsOneWidget);
      expect(find.text('Delete its tasks too'), findsOneWidget);
      expect(
        find.byType(isIos ? CupertinoActionSheet : AlertDialog),
        findsOneWidget,
        reason: 'iOS action sheet, Android dialog',
      );
    }, variant: bothPlatforms);

    testWidgets('one task reads in the singular', (tester) async {
      await openSubjects(tester);
      await rowAction(tester, name: 'Academic Writing', action: 'Delete');
      expect(find.text('It has 1 task.'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Cancel changes nothing', (tester) async {
      final db = await openSubjects(tester);
      final before = await tester.runAsync(() => dumpData(db));
      await rowAction(tester, name: 'Calculus II', action: 'Delete');
      if (isIos) {
        await tester.tap(
          find.descendant(
            of: find.byType(CupertinoActionSheet),
            matching: find.text('Cancel'),
          ),
        );
        await tester.pumpAndSettle();
      } else {
        await tapDialogButton(tester, 'Cancel');
      }
      expect(find.text('Subject deleted'), findsNothing);
      expect(await tester.runAsync(() => dumpData(db)), before);
    }, variant: bothPlatforms);

    testWidgets('Android: Keep is selected by default', (tester) async {
      final db = await openSubjects(tester);
      await rowAction(tester, name: 'Calculus II', action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      expect(await liveTaskCount(tester, db), 12, reason: 'tasks kept');
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('iOS: Keep is the default action of the sheet', (tester) async {
      await openSubjects(tester);
      await rowAction(tester, name: 'Calculus II', action: 'Delete');
      final keep = tester.widget<CupertinoActionSheetAction>(
        find.ancestor(
          of: find.text('Keep its tasks without a subject'),
          matching: find.byType(CupertinoActionSheetAction),
        ),
      );
      final remove = tester.widget<CupertinoActionSheetAction>(
        find.ancestor(
          of: find.text('Delete its tasks too'),
          matching: find.byType(CupertinoActionSheetAction),
        ),
      );
      expect(keep.isDefaultAction, isTrue);
      expect(remove.isDestructiveAction, isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('Keep: tasks stay without a subject; Undo restores the links', (
      tester,
    ) async {
      final db = await openSubjects(tester);
      final before = await tester.runAsync(() => dumpData(db));
      await rowAction(tester, name: 'Calculus II', action: 'Delete');
      await chooseFate(tester, deleteTasks: false);
      expect(find.text('Subject deleted'), findsOneWidget);
      expect(find.text('Calculus II'), findsNothing);
      expect(await liveTaskCount(tester, db), 12);

      await tapSegment(tester, 'Tasks');
      expect(find.text('Problem set 5'), findsOneWidget);
      expect(find.text('Calculus II'), findsNothing, reason: 'unlinked');
      expect(
        (await rowOf(tester, db, 'SELECT subject_id FROM tasks WHERE id = ?', [
          SeedSemester.problemSet5,
        ]))!['subject_id'],
        isNull,
      );

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Calculus II'), findsWidgets);
      expect(await tester.runAsync(() => dumpData(db)), before);
    }, variant: bothPlatforms);

    testWidgets('Delete its tasks too: tasks go; Undo restores everything', (
      tester,
    ) async {
      final db = await openSubjects(tester);
      final before = await tester.runAsync(() => dumpData(db));
      await rowAction(tester, name: 'Software Engineering', action: 'Delete');
      await chooseFate(tester, deleteTasks: true);
      expect(await liveTaskCount(tester, db), 9);

      await tapSegment(tester, 'Tasks');
      expect(find.text('Team project'), findsNothing);
      expect(find.text('Design document'), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Team project'), findsOneWidget);
      expect(await tester.runAsync(() => dumpData(db)), before);
    }, variant: bothPlatforms);

    testWidgets('Delete its tasks too is refused while a session is live', (
      tester,
    ) async {
      final db = await openSubjects(tester);
      await tester.runAsync(
        () => db.customStatement(
          'INSERT INTO study_sessions (id, task_id, planned_start, planned_end, '
          'status, started_at, accumulated_seconds, created_at, updated_at) '
          "VALUES ('paused', '${SeedSemester.midterm}', 1, 2, 'paused', 1, 60, 1, 1)",
        ),
      );
      final before = await tester.runAsync(() => dumpData(db));
      await rowAction(tester, name: 'Calculus II', action: 'Delete');
      await chooseFate(tester, deleteTasks: true);
      expect(
        find.text('Finish or skip the current session first.'),
        findsOneWidget,
      );
      await tapDialogButton(tester, 'OK');
      expect(find.text('Calculus II'), findsOneWidget);
      expect(await tester.runAsync(() => dumpData(db)), before);
    }, variant: bothPlatforms);

    testWidgets('Undo is gone after 10 seconds', (tester) async {
      final db = await openSubjects(tester);
      await rowAction(tester, name: 'Calculus II', action: 'Delete');
      await chooseFate(tester, deleteTasks: false);
      await letSnackBarExpire(tester);
      expect(find.text('Undo'), findsNothing);
      expect(
        (await rowOf(
          tester,
          db,
          'SELECT deleted_at FROM subjects WHERE id = ?',
          [SeedSemester.calculus],
        ))!['deleted_at'],
        isNotNull,
      );
    }, variant: bothPlatforms);
  });
}
