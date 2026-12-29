import 'package:drift/drift.dart' show Variable;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';

import '../../fixtures/seed_semester.dart';
import '../../support/pump_app.dart';
import '../../support/repo_harness.dart' show dumpData;
import '../../support/ui_helpers.dart';

/// Tall window so the whole seeded list is built (lists are lazy).
const _tall = 2400.0;

Future<AppDatabase> openTasks(WidgetTester tester, {bool seed = true}) async {
  final db = await testDatabase(tester, seed: seed);
  await pumpApp(tester, height: _tall, database: db);
  await goToTab(tester, 'Tasks');
  return db;
}

Future<Map<String, Object?>?> taskRow(
  WidgetTester tester,
  AppDatabase db,
  String id,
) async {
  final rows = await tester.runAsync(
    () => db
        .customSelect(
          'SELECT * FROM tasks WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .get(),
  );
  return rows!.isEmpty ? null : rows.single.data;
}

Future<int> liveLiveSessions(WidgetTester tester, AppDatabase db) async {
  final row = await tester.runAsync(
    () => db
        .customSelect(
          'SELECT COUNT(*) AS n FROM study_sessions WHERE deleted_at IS NULL '
          "AND status IN ('active', 'paused')",
        )
        .getSingle(),
  );
  return row!.read<int>('n');
}

void main() {
  group('segments and empty states', () {
    testWidgets('Tasks | Subjects segment switches the list', (tester) async {
      await openTasks(tester);
      expect(
        find.byWidgetPredicate(
          (w) => isIos
              ? w is CupertinoSlidingSegmentedControl
              : w is SegmentedButton,
        ),
        findsOneWidget,
      );
      expect(find.text('Problem set 5'), findsOneWidget);

      await tapSegment(tester, 'Subjects');
      expect(find.text('Problem set 5'), findsNothing);
      expect(find.text('MATH 201'), findsOneWidget);
      expect(find.text('2 open · next due Wed 14 Oct'), findsOneWidget);

      await tapSegment(tester, 'Tasks');
      expect(find.text('Problem set 5'), findsOneWidget);
      expect(find.text('MATH 201'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('empty states keep the documented copy and actions', (
      tester,
    ) async {
      await openTasks(tester, seed: false);
      expect(find.text('Nothing due yet'), findsOneWidget);
      expect(
        find.text('Add assignments, exams and readings as they come up.'),
        findsOneWidget,
      );
      expect(find.text('Quick add'), findsOneWidget);

      await tapSegment(tester, 'Subjects');
      expect(find.text('No subjects yet'), findsOneWidget);
      expect(find.text('Subjects group your tasks by course.'), findsOneWidget);
      expect(find.text('Add subject'), findsWidgets);
      expect(find.text('Nothing due yet'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the add action follows the platform and the segment', (
      tester,
    ) async {
      await openTasks(tester, seed: false);
      if (isIos) {
        expect(find.byType(FloatingActionButton), findsNothing);
        expect(find.bySemanticsLabel('Add task'), findsOneWidget);
      } else {
        expect(find.byType(FloatingActionButton), findsOneWidget);
        expect(find.byTooltip('Add task'), findsOneWidget);
      }
      await tapSegment(tester, 'Subjects');
      if (isIos) {
        expect(find.bySemanticsLabel('Add subject'), findsWidgets);
      } else {
        expect(find.byTooltip('Add subject'), findsOneWidget);
      }
    }, variant: bothPlatforms);

    testWidgets('the seed shows open tasks first, completed ones marked', (
      tester,
    ) async {
      await openTasks(tester);
      expect(find.text('Completed'), findsNWidgets(3));
      expect(find.text('Due Tue 13 Oct, end of day'), findsOneWidget);
      expect(find.text('Due Wed 21 Oct, 09:00'), findsOneWidget);
      expect(find.text('Old lab report'), findsNothing, reason: 'deleted');
      expect(
        find.text('Overdue since Wed 7 Oct'),
        findsNothing,
        reason: 'completed tasks are never overdue',
      );
    }, variant: bothPlatforms);

    testWidgets('an open task past its date is marked overdue', (tester) async {
      final db = await testDatabase(tester);
      await tester.runAsync(() async {
        await db.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) VALUES '
          "('late', 'Late essay', 'assignment', '2026-10-09', 1439, 60, 1, 1)",
        );
      });
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      expect(find.text('Overdue since Fri 9 Oct'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('complete and reopen', () {
    testWidgets('the toggle completes then reopens a task', (tester) async {
      final db = await openTasks(tester);
      await tester.tap(find.byTooltip('Mark Problem set 5 complete'));
      await tester.pumpAndSettle();
      var row = (await taskRow(tester, db, SeedSemester.problemSet5))!;
      expect(row['status'], 'completed');
      expect(row['completed_at'], testNow.toUtc().millisecondsSinceEpoch);
      expect(find.byTooltip('Reopen Problem set 5'), findsOneWidget);

      await tester.tap(find.byTooltip('Reopen Problem set 5'));
      await tester.pumpAndSettle();
      row = (await taskRow(tester, db, SeedSemester.problemSet5))!;
      expect(row['status'], 'incomplete');
      expect(row['completed_at'], isNull);
      expect(find.byTooltip('Mark Problem set 5 complete'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the row menu offers Mark complete or Reopen to match', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await tester.tap(find.byTooltip('More actions for Problem set 5'));
      await tester.pumpAndSettle();
      expect(find.text('Mark complete'), findsOneWidget);
      expect(find.text('Reopen'), findsNothing);
      await tapSheetAction(tester, 'Mark complete');
      expect(
        (await taskRow(tester, db, SeedSemester.problemSet5))!['status'],
        'completed',
      );

      await tester.tap(find.byTooltip('More actions for Problem set 5'));
      await tester.pumpAndSettle();
      expect(find.text('Reopen'), findsOneWidget);
      await tapSheetAction(tester, 'Reopen');
      expect(
        (await taskRow(tester, db, SeedSemester.problemSet5))!['status'],
        'incomplete',
      );
    }, variant: bothPlatforms);
  });

  group('delete a task', () {
    testWidgets('the confirmation shows the sessions and tracked minutes', (
      tester,
    ) async {
      await openTasks(tester);
      await rowAction(tester, name: 'Problem set 4', action: 'Delete');
      expect(find.text('Delete Problem set 4?'), findsOneWidget);
      expect(
        find.text(
          'This removes 2 study sessions and 1 h 45 m of tracked time.',
        ),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('a task with no sessions has no line about what goes with it', (
      tester,
    ) async {
      await openTasks(tester);
      await rowAction(tester, name: 'Memory quiz', action: 'Delete');
      expect(find.text('Delete Memory quiz?'), findsOneWidget);
      expect(find.textContaining('This removes'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('one session reads in the singular', (tester) async {
      await openTasks(tester);
      await rowAction(tester, name: 'Sleep study reading', action: 'Delete');
      expect(
        find.text('This removes 1 study session and 50 m of tracked time.'),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('Cancel deletes nothing', (tester) async {
      final db = await openTasks(tester);
      await rowAction(tester, name: 'Problem set 4', action: 'Delete');
      await tapDialogButton(tester, 'Cancel');
      expect(find.text('Problem set 4'), findsOneWidget);
      expect(find.text('Task deleted'), findsNothing);
      expect(
        (await taskRow(tester, db, SeedSemester.problemSet4))!['deleted_at'],
        isNull,
      );
    }, variant: bothPlatforms);

    testWidgets('Delete removes the task and Undo brings it back', (
      tester,
    ) async {
      final db = await openTasks(tester);
      final before = await tester.runAsync(() => dumpData(db));
      await rowAction(tester, name: 'Problem set 4', action: 'Delete');
      await tapDialogButton(tester, 'Delete');

      expect(find.text('Problem set 4'), findsNothing);
      expect(find.text('Task deleted'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Problem set 4'), findsOneWidget);
      expect(await tester.runAsync(() => dumpData(db)), before);
    }, variant: bothPlatforms);

    testWidgets('Undo disappears after 10 seconds and cannot restore', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await rowAction(tester, name: 'Problem set 4', action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('Undo'), findsOneWidget, reason: 'still open at 9 s');
      await letSnackBarExpire(tester);
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Problem set 4'), findsNothing);
      expect(
        (await taskRow(tester, db, SeedSemester.problemSet4))!['deleted_at'],
        isNotNull,
      );
    }, variant: bothPlatforms);

    testWidgets('changing tab expires Undo', (tester) async {
      await openTasks(tester);
      await rowAction(tester, name: 'Problem set 4', action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      expect(find.text('Undo'), findsOneWidget);
      await goToTab(tester, 'Today');
      expect(find.text('Undo'), findsNothing, reason: 'closed on navigation');
      await goToTab(tester, 'Tasks');
      expect(find.text('Problem set 4'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('opening a form expires Undo', (tester) async {
      await openTasks(tester);
      await rowAction(tester, name: 'Problem set 4', action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      await tapAdd(tester, 'Add task');
      expect(find.text('Undo'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a second delete replaces the first Undo', (tester) async {
      final db = await openTasks(tester);
      await rowAction(tester, name: 'Problem set 4', action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      await rowAction(tester, name: 'Memory quiz', action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Memory quiz'), findsOneWidget);
      expect(find.text('Problem set 4'), findsNothing, reason: 'first expired');
      expect(
        (await taskRow(tester, db, SeedSemester.problemSet4))!['deleted_at'],
        isNotNull,
      );
    }, variant: bothPlatforms);

    testWidgets('a live session blocks the delete until it is finished', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await asyncDb(tester, () async {
        await db.customStatement(
          'INSERT INTO study_sessions (id, task_id, planned_start, planned_end, '
          'status, started_at, segment_started_at, created_at, updated_at) '
          "VALUES ('live', '${SeedSemester.problemSet5}', 1, 2, 'active', 1, 1, 1, 1)",
        );
      });

      await rowAction(tester, name: 'Problem set 5', action: 'Delete');
      expect(
        find.text('Finish or skip the current session first.'),
        findsOneWidget,
      );
      expect(find.text('Delete Problem set 5?'), findsNothing);
      await tapDialogButton(tester, 'OK');
      expect(find.text('Problem set 5'), findsOneWidget);
      expect(find.text('Task deleted'), findsNothing);

      // Skipping the session lifts the guard.
      await asyncDb(tester, () async {
        await db.customStatement(
          "UPDATE study_sessions SET status = 'skipped', "
          "segment_started_at = NULL, actual_minutes = 0 WHERE id = 'live'",
        );
      });
      await rowAction(tester, name: 'Problem set 5', action: 'Delete');
      expect(find.text('Delete Problem set 5?'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('delete, start another session, Undo: no live-session error', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await rowAction(tester, name: 'Problem set 5', action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      // Meanwhile the student starts studying another task.
      await asyncDb(tester, () async {
        await db.customStatement(
          'INSERT INTO study_sessions (id, task_id, planned_start, planned_end, '
          'status, started_at, segment_started_at, created_at, updated_at) '
          "VALUES ('other', '${SeedSemester.teamProject}', 1, 2, 'active', 1, 1, 1, 1)",
        );
      });
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(find.text('Problem set 5'), findsOneWidget, reason: 'restored');
      expect(find.textContaining('SEM-'), findsNothing, reason: 'no error');
      expect(await liveLiveSessions(tester, db), 1);
      final restored = await tester.runAsync(
        () => db
            .customSelect(
              'SELECT status FROM study_sessions WHERE id = '
              "'5eed0004-0000-4000-8000-000000000005'",
            )
            .getSingle(),
      );
      expect(restored!.read<String>('status'), 'planned');
    }, variant: bothPlatforms);
  });
}
