import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';

import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Quick add (UX_FLOWS §4): title, deadline (date, time optional), type. The
/// estimate comes from the type default, priority Medium, status Incomplete.
/// Monday 12 October 2026 is "today" in widget tests, so a confirmed date
/// picker means "Due Mon 12 Oct".
const _tall = 1400.0;

Future<AppDatabase> openTasks(WidgetTester tester) async {
  final db = await testDatabase(tester);
  await pumpApp(tester, height: _tall, database: db);
  await goToTab(tester, 'Tasks');
  return db;
}

Future<void> chooseToday(WidgetTester tester) async {
  await tester.tap(find.text('Choose a date'));
  await tester.pumpAndSettle();
  await confirmDatePicker(tester);
}

Future<void> chooseType(WidgetTester tester, String from, String to) async {
  await tester.tap(find.text(from));
  await tester.pumpAndSettle();
  await tapSheetAction(tester, to);
}

String titleText(WidgetTester tester) => tester
    .widget<EditableText>(find.byType(EditableText).first)
    .controller
    .text;

Future<Map<String, Object?>> lastTask(
  WidgetTester tester,
  AppDatabase db,
) async => (await rowOf(
  tester,
  db,
  'SELECT * FROM tasks ORDER BY created_at DESC, rowid DESC',
))!;

Future<int> taskCount(WidgetTester tester, AppDatabase db) async =>
    (await rowOf(tester, db, 'SELECT COUNT(*) AS n FROM tasks'))!['n']! as int;

void main() {
  group('quick add saves with the type defaults', () {
    testWidgets('an Assignment: 120 min, Medium, incomplete', (tester) async {
      final db = await openTasks(tester);
      await openQuickAdd(tester);
      await typeInto(tester, 0, '  Read chapter 3 ');
      await chooseToday(tester);
      await tapSave(tester);

      final row = await lastTask(tester, db);
      expect(row['title'], 'Read chapter 3');
      expect(row['type'], 'assignment');
      expect(row['estimated_minutes'], 120);
      expect(row['priority'], 'medium');
      expect(row['status'], 'incomplete');
      expect(row['completed_at'], isNull);
      expect(row['deadline_date'], '2026-10-12');
      expect(row['deadline_minute'], 1439);
      expect(row['subject_id'], isNull);
      expect(row['grade_weight_pct'], isNull);
      expect(row['description'], isNull);

      expect(find.text('Title'), findsNothing, reason: 'the sheet closed');
      expect(find.text('Task added.'), findsOneWidget);
      expect(find.text('Read chapter 3'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('each type takes its own default estimate', (tester) async {
      final db = await openTasks(tester);
      final expected = {
        'Assignment': ('assignment', 120),
        'Project': ('project', 360),
        'Quiz': ('quiz', 90),
        'Exam': ('exam', 240),
        'Reading': ('reading', 60),
        'Other': ('other', 60),
      };
      for (final entry in expected.entries) {
        await openQuickAdd(tester);
        await typeInto(tester, 0, 'A ${entry.key}');
        await chooseToday(tester);
        if (entry.key != 'Assignment') {
          await chooseType(tester, 'Assignment', entry.key);
        }
        await tapSave(tester);
        final row = await lastTask(tester, db);
        expect(row['type'], entry.value.$1, reason: entry.key);
        expect(row['estimated_minutes'], entry.value.$2, reason: entry.key);
        expect(row['priority'], 'medium', reason: entry.key);
        expect(row['status'], 'incomplete', reason: entry.key);
      }
      expect(await taskCount(tester, db), 6);
    }, variant: bothPlatforms);

    testWidgets(
      'a date alone is 23:59 and reads "Due Mon 12 Oct, end of day"',
      (tester) async {
        final db = await openTasks(tester);
        await openQuickAdd(tester);
        expect(find.text('Choose a date'), findsOneWidget);
        expect(find.text('End of day'), findsOneWidget, reason: 'time unset');
        await typeInto(tester, 0, 'Essay');
        await chooseToday(tester);
        expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
        await tapSave(tester);
        expect((await lastTask(tester, db))['deadline_minute'], 1439);
        // The list row shows the same words.
        expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
      },
      variant: bothPlatforms,
    );

    testWidgets('a chosen time is the deadline, and Clear time goes back to '
        'end of day', (tester) async {
      final db = await openTasks(tester);
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'Lab report');
      await chooseToday(tester);
      expect(find.text('Clear time'), findsNothing);
      await tester.tap(find.text('End of day'));
      await tester.pumpAndSettle();
      await confirmTimePicker(tester);
      expect(find.text('Due Mon 12 Oct, 09:00'), findsOneWidget);
      expect(find.text('09:00'), findsOneWidget);

      await tester.tap(find.text('Clear time'));
      await tester.pumpAndSettle();
      expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
      expect(find.text('Clear time'), findsNothing);

      await tester.tap(find.text('End of day'));
      await tester.pumpAndSettle();
      await confirmTimePicker(tester);
      await tapSave(tester);
      final row = await lastTask(tester, db);
      expect(row['deadline_minute'], 540);
      expect(find.text('Due Mon 12 Oct, 09:00'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('cancelling the time picker keeps end of day', (tester) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      await tester.tap(find.text('End of day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(find.text('End of day'), findsOneWidget);
      expect(find.text('Clear time'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('quick add validation', () {
    testWidgets('empty title and no deadline show both errors, nothing saved, '
        'the sheet stays open', (tester) async {
      final db = await openTasks(tester);
      await openQuickAdd(tester);
      await tapSave(tester);
      expect(find.text('Enter a title.'), findsOneWidget);
      expect(find.text('Choose a deadline.'), findsOneWidget);
      expect(find.text('Title'), findsOneWidget, reason: 'still open');
      expect(await taskCount(tester, db), 0);

      // The error clears as the student types; the other one stays.
      await typeInto(tester, 0, 'Essay');
      expect(find.text('Enter a title.'), findsNothing);
      expect(find.text('Choose a deadline.'), findsOneWidget);
      await chooseToday(tester);
      expect(find.text('Choose a deadline.'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a blank title (spaces only) is refused', (tester) async {
      final db = await openTasks(tester);
      await openQuickAdd(tester);
      await typeInto(tester, 0, '     ');
      await chooseToday(tester);
      await tapSave(tester);
      expect(find.text('Enter a title.'), findsOneWidget);
      expect(await taskCount(tester, db), 0);
    }, variant: bothPlatforms);

    testWidgets(
      'a 200-character title saves, 201 shows the limit and is kept',
      (tester) async {
        final db = await openTasks(tester);
        await openQuickAdd(tester);
        await typeInto(tester, 0, 't' * 201);
        await chooseToday(tester);
        await tapSave(tester);
        expect(find.text('Use 200 characters or fewer.'), findsOneWidget);
        expect(titleText(tester), 't' * 201, reason: 'entered data is kept');
        expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
        expect(await taskCount(tester, db), 0);

        await typeInto(tester, 0, 't' * 200);
        await tapSave(tester);
        expect(((await lastTask(tester, db))['title']! as String).length, 200);
      },
      variant: bothPlatforms,
    );

    testWidgets('the error sits under the title field, not elsewhere', (
      tester,
    ) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      await tapSave(tester);
      final error = tester.getTopLeft(find.text('Enter a title.'));
      final title = tester.getTopLeft(find.text('Title'));
      final deadline = tester.getTopLeft(find.text('Deadline'));
      expect(error.dy, greaterThan(title.dy));
      expect(error.dy, lessThan(deadline.dy));
      expect(
        find.byIcon(
          isIos ? CupertinoIcons.exclamationmark_circle : Icons.error_outline,
        ),
        findsWidgets,
        reason: 'an error is never color alone',
      );
    }, variant: bothPlatforms);

    testWidgets(
      'a failed save keeps everything and shows SEM-DB-003 in the sheet',
      (tester) async {
        final db = await openTasks(tester);
        await tester.runAsync(
          () => db.customStatement(
            'CREATE TRIGGER no_tasks BEFORE INSERT ON tasks '
            "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
          ),
        );
        await openQuickAdd(tester);
        await typeInto(tester, 0, 'Essay');
        await chooseToday(tester);
        await chooseType(tester, 'Assignment', 'Exam');
        await tapSave(tester);

        expect(
          find.text("Couldn't save. Nothing was changed. (SEM-DB-003)"),
          findsOneWidget,
        );
        expect(find.text('Title'), findsOneWidget, reason: 'still open');
        expect(titleText(tester), 'Essay');
        expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
        expect(find.text('Exam'), findsOneWidget);
        expect(await taskCount(tester, db), 0);

        // Fixing the cause and saving again works with the same entries.
        await tester.runAsync(
          () => db.customStatement('DROP TRIGGER no_tasks'),
        );
        await tapSave(tester);
        expect(find.text('Quick add'), findsNothing);
        final row = await lastTask(tester, db);
        expect(
          (row['title'], row['type'], row['estimated_minutes']),
          ('Essay', 'exam', 240),
        );
      },
      variant: bothPlatforms,
    );
  });

  group('quick add and the rest of the app', () {
    testWidgets('"More options" opens the full form with what was entered', (
      tester,
    ) async {
      final db = await openTasks(tester);
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'Group project');
      await chooseToday(tester);
      await chooseType(tester, 'Assignment', 'Project');
      await tester.tap(find.text('More options'));
      await tester.pumpAndSettle();

      expect(find.text('New task'), findsOneWidget);
      expect(titleText(tester), 'Group project');
      expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
      expect(find.text('Project'), findsOneWidget);
      expect(find.text('360'), findsOneWidget, reason: 'the Project default');
      expect(await taskCount(tester, db), 0, reason: 'nothing saved yet');
    }, variant: bothPlatforms);

    testWidgets('the Tasks empty-state Quick add button opens the sheet', (
      tester,
    ) async {
      final db = await testDatabase(tester);
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      await tester.tap(find.widgetWithText(FilledButton, 'Quick add'));
      await tester.pumpAndSettle();
      expect(find.text('Title'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Today with no tasks has a working Quick add button; after the '
        'save Today names the next deadline', (tester) async {
      final db = await testDatabase(tester);
      await pumpApp(tester, height: _tall, database: db);
      expect(find.text('Add your first deadline'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Quick add'));
      await tester.pumpAndSettle();
      expect(find.text('Title'), findsOneWidget);

      await typeInto(tester, 0, 'Statistics homework');
      await chooseToday(tester);
      await tapSave(tester);

      expect(find.text('Task added.'), findsOneWidget);
      expect(find.text('Add your first deadline'), findsNothing);
      expect(find.text('Nothing planned today'), findsOneWidget);
      expect(
        find.text('Next deadline: Statistics homework, Mon 12 Oct'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(FilledButton, 'Quick add'),
        findsNothing,
        reason: 'no button that cannot work yet, and no dead Study now',
      );
      expect(find.text('Study now'), findsNothing);
      expect(find.text('Open Plan'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the snackbar says "Task added." and offers no action that '
        'does not exist yet', (tester) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'Essay');
      await chooseToday(tester);
      await tapSave(tester);
      expect(find.text('Task added.'), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
      expect(find.text('Schedule'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('quick add follows the platform', () {
    testWidgets('Android: a bottom sheet with Cancel, More options and Save', (
      tester,
    ) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(CupertinoNavigationBar), findsNothing);
      for (final label in ['Cancel', 'More options', 'Save']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.byType(TextField), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('iOS: a Cupertino sheet with Cancel and Save in its bar', (
      tester,
    ) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      expect(find.byType(BottomSheet), findsNothing);
      final bar = find.byType(CupertinoNavigationBar);
      expect(bar, findsOneWidget);
      for (final label in ['Cancel', 'Quick add', 'Save']) {
        expect(
          find.descendant(of: bar, matching: find.text(label)),
          findsOneWidget,
          reason: label,
        );
      }
      expect(find.byType(CupertinoTextField), findsOneWidget);
      expect(find.text('More options'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });
}
