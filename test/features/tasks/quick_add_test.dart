import 'dart:ui' show Tristate;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/grouped_list.dart';

import '../../support/pump_app.dart';
import '../../support/scripted_dates.dart';
import '../../support/ui_helpers.dart';

/// Quick add (UX_FLOWS §4): title, deadline (date, time optional), type. The
/// estimate comes from the type default, priority Medium, status Incomplete.
/// Monday 12 October 2026 is "today" in widget tests, so a confirmed date
/// picker means "Due Mon 12 Oct".
const _tall = 1400.0;

Future<AppDatabase> openTasks(
  WidgetTester tester, {
  ScriptedDates? dates,
  double width = 400,
}) async {
  final db = await testDatabase(tester);
  await pumpApp(
    tester,
    width: width,
    height: _tall,
    database: db,
    overrides: [?dates?.override],
  );
  await goToTab(tester, 'Tasks');
  return db;
}

/// The Today / Tomorrow chip: the sheet is above the tab bar, whose "Today"
/// label comes first in the tree.
Finder chip(String label) => find.text(label).last;

/// Whether the chip or button named [label] reads as selected.
bool isSelected(WidgetTester tester, String label) =>
    tester
        .getSemantics(find.bySemanticsLabel(label).last)
        .flagsCollection
        .isSelected ==
    Tristate.isTrue;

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
      await tester.tap(appButton(AppButtonKind.filled, 'Quick add'));
      await tester.pumpAndSettle();
      expect(find.text('Title'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Today with no tasks has a working Quick add button; after the '
        'save Today names the next deadline', (tester) async {
      final db = await testDatabase(tester);
      await addStudyTimes(tester, db);
      await pumpApp(tester, height: _tall, database: db);
      expect(find.text('Add your first deadline'), findsOneWidget);
      await tester.tap(appButton(AppButtonKind.filled, 'Quick add'));
      await tester.pumpAndSettle();
      expect(find.text('Title'), findsOneWidget);

      await typeInto(tester, 0, 'Statistics homework');
      await chooseToday(tester);
      await tapSave(tester);

      expect(find.text('Task added.'), findsOneWidget);
      expect(find.text('Add your first deadline'), findsNothing);
      expect(find.text('No sessions planned yet'), findsOneWidget);
      expect(find.text('Next deadline: Statistics homework'), findsOneWidget);
      expect(find.text('Mon 12 Oct · today'), findsOneWidget);
      expect(appButton(AppButtonKind.filled, 'Quick add'), findsNothing);
      expect(appButton(AppButtonKind.filled, 'Study now'), findsOneWidget);
      expect(find.text('Open Plan'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the snackbar says "Task added." and asks "Schedule it now?" '
        'with a Schedule action', (tester) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'Essay');
      await chooseToday(tester);
      await tapSave(tester);
      expect(find.text('Task added.'), findsOneWidget);
      expect(find.text('Schedule it now?'), findsOneWidget);
      expect(find.byType(SnackBarAction), findsOneWidget);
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
      for (final label in [
        'Cancel',
        'More options',
        'Save and add another',
        'Save',
      ]) {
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
      expect(find.text('Save and add another'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('quick add shortcuts', () {
    testWidgets('Today and Tomorrow chips set the deadline and show which one '
        'is chosen', (tester) async {
      final db = await openTasks(tester);
      await openQuickAdd(tester);
      expect(find.text('Tomorrow'), findsOneWidget);
      // The chips sit above the deadline.
      expect(
        tester.getTopLeft(chip('Today')).dy,
        lessThan(tester.getTopLeft(find.text('Deadline')).dy),
      );
      expect(isSelected(tester, 'Today'), isFalse);
      expect(isSelected(tester, 'Tomorrow'), isFalse);

      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
      expect(find.text('Due Tue 13 Oct, end of day'), findsOneWidget);
      expect(isSelected(tester, 'Tomorrow'), isTrue);
      expect(isSelected(tester, 'Today'), isFalse);

      await tester.tap(chip('Today'));
      await tester.pumpAndSettle();
      expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
      expect(isSelected(tester, 'Today'), isTrue);

      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
      await typeInto(tester, 0, 'Tomorrow task');
      await tapSave(tester);
      expect((await lastTask(tester, db))['deadline_date'], '2026-10-13');
    }, variant: bothPlatforms);

    testWidgets('a chip clears the "Choose a deadline." error', (tester) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      await tapSave(tester);
      expect(find.text('Choose a deadline.'), findsOneWidget);
      await tester.tap(chip('Today'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a deadline.'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('Return on the title opens the date picker when no date is '
        'set, and does not save', (tester) async {
      final dates = ScriptedDates(['2026-10-20']);
      final db = await openTasks(tester, dates: dates);
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'Lab report');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(dates.opened, hasLength(1), reason: 'the picker opened');
      expect(find.text('Due Tue 20 Oct, end of day'), findsOneWidget);
      expect(await taskCount(tester, db), 0, reason: 'not saved yet');
      expect(find.text('Title'), findsOneWidget, reason: 'sheet still open');

      // With a date, Return saves.
      await typeInto(tester, 0, 'Lab report');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(dates.opened, hasLength(1));
      expect(await taskCount(tester, db), 1);
      expect(find.text('Title'), findsNothing, reason: 'the sheet closed');
    }, variant: bothPlatforms);

    testWidgets('Return with an empty title shows the title error and opens no '
        'picker', (tester) async {
      final dates = ScriptedDates([]);
      await openTasks(tester, dates: dates);
      await openQuickAdd(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Enter a title.'), findsOneWidget);
      expect(find.text('Choose a deadline.'), findsNothing);
      expect(dates.opened, isEmpty);
    }, variant: bothPlatforms);

    testWidgets('the date picker opens at most a year back', (tester) async {
      final dates = ScriptedDates([]);
      await openTasks(tester, dates: dates);
      await openQuickAdd(tester);
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      expect(dates.firsts.single, CivilDate(2025, 10, 12));
    }, variant: bothPlatforms);

    testWidgets('the Type field says what it plans, from Planning defaults', (
      tester,
    ) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      expect(find.text('Plans 2 h. Change in Settings.'), findsOneWidget);
      await chooseType(tester, 'Assignment', 'Exam');
      expect(find.text('Plans 4 h. Change in Settings.'), findsOneWidget);
      await chooseType(tester, 'Exam', 'Quiz');
      expect(find.text('Plans 1 h 30 m. Change in Settings.'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Save and add another keeps the sheet open, clears the title, '
        'keeps the type and deadline and names the task', (tester) async {
      final db = await openTasks(tester);
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'First task');
      await tester.tap(chip('Today'));
      await tester.pumpAndSettle();
      await chooseType(tester, 'Assignment', 'Reading');
      await tester.tap(find.text('Save and add another'));
      await tester.pumpAndSettle();

      expect(await taskCount(tester, db), 1);
      expect(find.text('Title'), findsOneWidget, reason: 'sheet still open');
      expect(titleText(tester), '', reason: 'title cleared');
      expect(find.text('"First task" added.'), findsOneWidget);
      // Once in the sheet, once in the new row of the list behind it.
      expect(find.text('Due Mon 12 Oct, end of day'), findsNWidgets(2));
      expect(find.text('Reading'), findsOneWidget, reason: 'type kept');
      expect(find.text('Done'), findsOneWidget, reason: 'Cancel became Done');
      expect(find.text('Cancel'), findsNothing);

      // The title field has focus again: typing goes into it.
      await typeInto(tester, 0, 'Second task');
      expect(find.text('"First task" added.'), findsNothing);
      await tapSave(tester);
      expect(await taskCount(tester, db), 2);
      final second = await lastTask(tester, db);
      expect(second['title'], 'Second task');
      expect(second['type'], 'reading');
      expect(second['deadline_date'], '2026-10-12');
      expect(find.text('Title'), findsNothing, reason: 'the sheet closed');
      expect(find.text('2 tasks added.'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Save and add another validates like Save and keeps the '
        'entries', (tester) async {
      final db = await openTasks(tester);
      await openQuickAdd(tester);
      await tester.tap(find.text('Save and add another'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a title.'), findsOneWidget);
      expect(find.text('Choose a deadline.'), findsOneWidget);
      expect(await taskCount(tester, db), 0);
    }, variant: bothPlatforms);

    testWidgets('Done after saving another closes without asking and says '
        '"Task added."; typing again brings the prompt back', (tester) async {
      final db = await openTasks(tester);
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'One');
      await tester.tap(chip('Today'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save and add another'));
      await tester.pumpAndSettle();

      await typeInto(tester, 0, 'Half typed');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tapDialogButton(tester, 'Keep editing');

      await typeInto(tester, 0, '');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Title'), findsNothing, reason: 'the sheet closed');
      expect(find.text('Task added.'), findsOneWidget);
      expect(await taskCount(tester, db), 1);
    }, variant: bothPlatforms);

    testWidgets('a clean sheet can be dragged away; with edits the drag is '
        'refused and Cancel asks first', (tester) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      Future<void> dragDown() async {
        if (isIos) {
          await tester.drag(
            find.byType(CupertinoNavigationBar),
            const Offset(0, 700),
          );
        } else {
          await tester.fling(
            find.descendant(
              of: find.byType(BottomSheet),
              matching: find.text('Quick add'),
            ),
            const Offset(0, 600),
            2000,
          );
        }
        await tester.pumpAndSettle();
      }

      await typeInto(tester, 0, 'Typed');
      await tester.pump();
      await tester.pump();
      await dragDown();
      expect(find.text('Title'), findsOneWidget, reason: 'edits keep it open');

      await typeInto(tester, 0, '');
      await tester.pump();
      await tester.pump();
      await dragDown();
      expect(find.text('Title'), findsNothing, reason: 'clean: dragged away');
    }, variant: bothPlatforms);
  });

  group('quick add layout', () {
    testWidgets('Android: date and time share a row on a phone; iOS stacks '
        'them as grouped rows', (tester) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      final date = tester.getTopLeft(find.text('Deadline'));
      final time = tester.getTopLeft(find.text('Time (optional)'));
      if (isIos) {
        expect(time.dy, greaterThan(date.dy));
      } else {
        expect(time.dy, date.dy, reason: 'one row');
        expect(time.dx, greaterThan(date.dx));
      }
    }, variant: bothPlatforms);

    testWidgets('Android: the sheet is at most 640 dp wide', (tester) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      setWindowSize(tester, 1000, _tall);
      await tester.pumpAndSettle();
      final sheet = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Material),
      );
      expect(tester.getSize(sheet.first).width, 640);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('iOS: the form is inset grouped rows, not outlined boxes', (
      tester,
    ) async {
      await openTasks(tester);
      await openQuickAdd(tester);
      expect(find.byType(GroupedSection), findsWidgets);
      final field = tester.widget<CupertinoTextField>(
        find.byType(CupertinoTextField),
      );
      expect(field.decoration, isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });
}
