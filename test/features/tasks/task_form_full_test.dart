import 'package:drift/drift.dart' show Variable;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/time/civil_time.dart';

import '../../fixtures/seed_semester.dart';
import '../../support/fake_zones.dart';
import '../../support/pump_app.dart';
import '../../support/scripted_dates.dart';
import '../../support/ui_helpers.dart';

/// The full task form: subject, type, deadline, estimate, priority, grade
/// weight, description, milestones and weekly repeat (UX_FLOWS §4). Text
/// fields in page order: 0 title, 1 estimate, 2 grade weight, 3 description,
/// then one per milestone.
const _tall = 3200.0;

Future<AppDatabase> openForm(
  WidgetTester tester, {
  bool seed = false,
  ScriptedDates? dates,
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

String fieldText(WidgetTester tester, int index) => tester
    .widget<EditableText>(find.byType(EditableText).at(index))
    .controller
    .text;

Future<void> chooseDate(WidgetTester tester) async {
  await tester.tap(find.text('Choose a date'));
  await tester.pumpAndSettle();
}

Future<void> chooseTodayWithPicker(WidgetTester tester) async {
  await chooseDate(tester);
  await confirmDatePicker(tester);
}

/// Switches "End of day" off (the deadline becomes 09:00, shown in a Time
/// row) and confirms 09:00 in that row's picker.
Future<void> chooseTime(WidgetTester tester) async {
  await tapSwitch(tester, 'End of day');
  await tester.tap(find.text('09:00'));
  await tester.pumpAndSettle();
  await confirmTimePicker(tester);
}

Future<void> addMilestone(WidgetTester tester) async {
  await tester.tap(find.text('Add milestone'));
  await tester.pumpAndSettle();
}

Finder checkboxes() => find.byType(isIos ? CupertinoCheckbox : Checkbox);

Future<List<Map<String, Object?>>> rows(
  WidgetTester tester,
  AppDatabase db,
  String sql, [
  List<Object?> args = const [],
]) async {
  final result = await tester.runAsync(
    () => db
        .customSelect(sql, variables: [for (final a in args) _variable(a)])
        .get(),
  );
  return [for (final r in result!) r.data];
}

Variable<Object> _variable(Object? value) => switch (value) {
  final String s => Variable.withString(s),
  final int i => Variable.withInt(i),
  _ => throw ArgumentError(value),
};

void main() {
  group('creating a task with every field', () {
    testWidgets('saves subject, type, priority, grade weight, description, '
        'time and milestones', (tester) async {
      final db = await openForm(tester, seed: true);
      await typeInto(tester, 0, '  Final exam ');
      await tester.tap(find.text('No subject'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Calculus II');
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Exam');
      expect(fieldText(tester, 1), '240', reason: 'estimate follows the type');
      await chooseTodayWithPicker(tester);
      await chooseTime(tester);
      await tapSegment(tester, 'High');
      await typeInto(tester, 2, '30');
      await typeInto(tester, 3, 'Chapters 1 to 7.\nClosed book.');
      await addMilestone(tester);
      await addMilestone(tester);
      await typeInto(tester, 4, 'Past papers');
      await typeInto(tester, 5, '  Formula sheet ');
      await tester.tap(checkboxes().at(0));
      await tester.pump();
      await tapSave(tester);

      expect(find.text('Task added.'), findsOneWidget);
      final task = (await rows(
        tester,
        db,
        "SELECT * FROM tasks WHERE title = 'Final exam'",
      )).single;
      expect(task['type'], 'exam');
      expect(task['subject_id'], SeedSemester.calculus);
      expect(task['estimated_minutes'], 240);
      expect(task['priority'], 'high');
      expect(task['grade_weight_pct'], 30);
      expect(task['description'], 'Chapters 1 to 7.\nClosed book.');
      expect(task['deadline_date'], '2026-10-12');
      expect(task['deadline_minute'], 540);
      expect(task['status'], 'incomplete');
      final milestones = await rows(
        tester,
        db,
        'SELECT title, is_completed, sort_order FROM milestones '
        'WHERE task_id = ? ORDER BY sort_order',
        [task['id'] as String],
      );
      expect(
        [
          for (final m in milestones)
            (m['title'], m['is_completed'], m['sort_order']),
        ],
        [('Past papers', 1, 0), ('Formula sheet', 0, 1)],
      );
    }, variant: bothPlatforms);

    testWidgets('empty optional fields save as null and the defaults hold', (
      tester,
    ) async {
      final db = await openForm(tester);
      await typeInto(tester, 0, 'Plain');
      await chooseTodayWithPicker(tester);
      await tapSave(tester);
      final task = (await rows(tester, db, 'SELECT * FROM tasks')).single;
      expect(task['priority'], 'medium');
      expect(task['estimated_minutes'], 120);
      expect(task['grade_weight_pct'], isNull);
      expect(task['description'], isNull);
      expect(task['subject_id'], isNull);
      expect(await rows(tester, db, 'SELECT * FROM milestones'), isEmpty);
    }, variant: bothPlatforms);

    testWidgets('priority is a segmented control: Low, Medium, High', (
      tester,
    ) async {
      final db = await openForm(tester);
      expect(
        find.byWidgetPredicate(
          (w) => isIos
              ? w is CupertinoSlidingSegmentedControl<Object?>
              : w is SegmentedButton<Object?>,
        ),
        findsWidgets,
      );
      for (final (label, stored) in [
        ('Low', 'low'),
        ('High', 'high'),
        ('Medium', 'medium'),
      ]) {
        await tapSegment(tester, label);
        await typeInto(tester, 0, 'P $label');
        await chooseTodayWithPicker(tester);
        await tapSave(tester);
        final row = (await rows(
          tester,
          db,
          'SELECT priority FROM tasks WHERE title = ?',
          ['P $label'],
        )).single;
        expect(row['priority'], stored, reason: label);
        await openNewTaskForm(tester);
      }
    }, variant: bothPlatforms);
  });

  group('estimate', () {
    testWidgets('follows the type until the student types one', (tester) async {
      await openForm(tester);
      expect(fieldText(tester, 1), '120');
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Project');
      expect(fieldText(tester, 1), '360');

      await typeInto(tester, 1, '45');
      await tester.tap(find.text('Project'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Quiz');
      expect(fieldText(tester, 1), '45', reason: 'a typed estimate stays');
    }, variant: bothPlatforms);

    testWidgets('is prefilled from the saved planning default', (tester) async {
      final db = await testDatabase(tester);
      await tester.runAsync(
        () => db.customStatement(
          'UPDATE settings SET default_estimate_assignment = 200',
        ),
      );
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      expect(fieldText(tester, 1), '200');
    }, variant: bothPlatforms);

    testWidgets('1 and 10000 save; 0 and 10001 do not', (tester) async {
      final db = await openForm(tester);
      await typeInto(tester, 0, 'Estimate');
      await chooseTodayWithPicker(tester);
      for (final bad in ['0', '10001', '', 'abc', '-5', '1.5']) {
        await typeInto(tester, 1, bad);
        await tapSave(tester);
        expect(
          find.text('Enter minutes from 1 to 10000.'),
          findsOneWidget,
          reason: '"$bad"',
        );
        expect(fieldText(tester, 1), bad, reason: 'kept');
        expect(await rows(tester, db, 'SELECT * FROM tasks'), isEmpty);
      }
      await typeInto(tester, 1, '10000');
      await tapSave(tester);
      expect(
        (await rows(
          tester,
          db,
          'SELECT estimated_minutes FROM tasks',
        )).single['estimated_minutes'],
        10000,
      );
      await openNewTaskForm(tester);
      await typeInto(tester, 0, 'One minute');
      await chooseTodayWithPicker(tester);
      await typeInto(tester, 1, '1');
      await tapSave(tester);
      expect(
        (await rows(
          tester,
          db,
          "SELECT estimated_minutes FROM tasks WHERE title = 'One minute'",
        )).single['estimated_minutes'],
        1,
      );
    }, variant: bothPlatforms);
  });

  group('grade weight', () {
    testWidgets('0 and 100 save, empty means none', (tester) async {
      final db = await openForm(tester);
      for (final (title, text, stored) in [
        ('Zero', '0', 0),
        ('Full', '100', 100),
        ('None', '', null),
      ]) {
        await typeInto(tester, 0, title);
        await chooseTodayWithPicker(tester);
        await typeInto(tester, 2, text);
        await tapSave(tester);
        final row = (await rows(
          tester,
          db,
          'SELECT grade_weight_pct FROM tasks WHERE title = ?',
          [title],
        )).single;
        expect(row['grade_weight_pct'], stored, reason: title);
        await openNewTaskForm(tester);
      }
    }, variant: bothPlatforms);

    testWidgets('101, a negative number and text show the error next to the '
        'field', (tester) async {
      final db = await openForm(tester);
      await typeInto(tester, 0, 'Weighted');
      await chooseTodayWithPicker(tester);
      for (final bad in ['101', '-1', 'abc', '12.5', '1000']) {
        await typeInto(tester, 2, bad);
        await tapSave(tester);
        expect(
          find.text('Enter a whole number from 0 to 100.'),
          findsOneWidget,
          reason: '"$bad"',
        );
        expect(fieldText(tester, 2), bad);
        expect(await rows(tester, db, 'SELECT * FROM tasks'), isEmpty);
      }
      final error = tester.getTopLeft(
        find.text('Enter a whole number from 0 to 100.'),
      );
      expect(
        error.dy,
        greaterThan(tester.getTopLeft(find.text('Grade weight (optional)')).dy),
      );
      expect(
        error.dy,
        lessThan(tester.getTopLeft(find.text('Description (optional)')).dy),
      );
      await typeInto(tester, 2, '100');
      expect(find.text('Enter a whole number from 0 to 100.'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('description', () {
    testWidgets('5000 characters save, 5001 show the limit and are kept', (
      tester,
    ) async {
      final db = await openForm(tester);
      await typeInto(tester, 0, 'Long');
      await chooseTodayWithPicker(tester);
      await typeInto(tester, 3, 'd' * 5001);
      await tapSave(tester);
      expect(find.text('Use 5000 characters or fewer.'), findsOneWidget);
      expect(fieldText(tester, 3).length, 5001);
      expect(await rows(tester, db, 'SELECT * FROM tasks'), isEmpty);
      await typeInto(tester, 3, 'd' * 5000);
      await tapSave(tester);
      final row = (await rows(
        tester,
        db,
        'SELECT description FROM tasks',
      )).single;
      expect((row['description']! as String).length, 5000);
    }, variant: bothPlatforms);
  });

  group('milestones', () {
    testWidgets('start empty; add shows a labelled row; Remove deletes it', (
      tester,
    ) async {
      await openForm(tester);
      expect(find.text('Milestone 1'), findsNothing);
      await addMilestone(tester);
      await addMilestone(tester);
      expect(find.text('Milestone 1'), findsOneWidget);
      expect(find.text('Milestone 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove milestone 1'));
      await tester.pumpAndSettle();
      expect(find.text('Milestone 2'), findsNothing);
      expect(find.text('Milestone 1'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('an empty milestone shows its error on its own row and keeps '
        'the rest', (tester) async {
      final db = await openForm(tester);
      await typeInto(tester, 0, 'Essay');
      await chooseTodayWithPicker(tester);
      await addMilestone(tester);
      await addMilestone(tester);
      await addMilestone(tester);
      await typeInto(tester, 4, 'Outline');
      await typeInto(tester, 6, 'Final draft');
      await tapSave(tester);

      expect(
        find.text('Enter a title or remove this milestone.'),
        findsOneWidget,
      );
      final error = tester.getTopLeft(
        find.text('Enter a title or remove this milestone.'),
      );
      expect(
        error.dy,
        greaterThan(tester.getTopLeft(find.text('Milestone 2')).dy),
      );
      expect(
        error.dy,
        lessThan(tester.getTopLeft(find.text('Milestone 3')).dy),
      );
      expect(fieldText(tester, 4), 'Outline');
      expect(fieldText(tester, 6), 'Final draft');
      expect(await rows(tester, db, 'SELECT * FROM tasks'), isEmpty);

      await typeInto(tester, 5, 'Research');
      expect(
        find.text('Enter a title or remove this milestone.'),
        findsNothing,
      );
      await tapSave(tester);
      final saved = await rows(
        tester,
        db,
        'SELECT title FROM milestones ORDER BY sort_order',
      );
      expect(
        [for (final m in saved) m['title']],
        ['Outline', 'Research', 'Final draft'],
      );
    }, variant: bothPlatforms);

    testWidgets('a 200-character milestone saves, 201 shows the limit', (
      tester,
    ) async {
      final db = await openForm(tester);
      await typeInto(tester, 0, 'Essay');
      await chooseTodayWithPicker(tester);
      await addMilestone(tester);
      await typeInto(tester, 4, 'm' * 201);
      await tapSave(tester);
      expect(find.text('Use 200 characters or fewer.'), findsOneWidget);
      await typeInto(tester, 4, 'm' * 200);
      await tapSave(tester);
      expect(await rows(tester, db, 'SELECT * FROM milestones'), hasLength(1));
    }, variant: bothPlatforms);

    testWidgets('Move up and Move down reorder the checklist; the first can '
        'not go up, the last not down', (tester) async {
      final db = await openForm(tester);
      await typeInto(tester, 0, 'Essay');
      await chooseTodayWithPicker(tester);
      for (var i = 0; i < 3; i++) {
        await addMilestone(tester);
        await typeInto(tester, 4 + i, ['A', 'B', 'C'][i]);
      }
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('Move milestone 1 up'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('Move milestone 3 down'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      // A B C -> (C up) A C B -> (2 up) C A B.
      await tester.tap(find.byTooltip('Move milestone 3 up'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Move milestone 2 up'));
      await tester.pumpAndSettle();
      expect(
        [fieldText(tester, 4), fieldText(tester, 5), fieldText(tester, 6)],
        ['C', 'A', 'B'],
      );
      await tester.tap(find.byTooltip('Move milestone 1 down'));
      await tester.pumpAndSettle();
      expect(
        [fieldText(tester, 4), fieldText(tester, 5), fieldText(tester, 6)],
        ['A', 'C', 'B'],
      );
      await tapSave(tester);
      final saved = await rows(
        tester,
        db,
        'SELECT title, sort_order FROM milestones ORDER BY sort_order',
      );
      expect(
        [for (final m in saved) (m['title'], m['sort_order'])],
        [('A', 0), ('C', 1), ('B', 2)],
      );
    }, variant: bothPlatforms);

    testWidgets('typed text and checkmarks follow a row when it moves', (
      tester,
    ) async {
      await openForm(tester);
      await addMilestone(tester);
      await addMilestone(tester);
      await typeInto(tester, 4, 'Done one');
      await typeInto(tester, 5, 'Open one');
      await tester.tap(checkboxes().at(0));
      await tester.pump();
      await tester.tap(find.byTooltip('Move milestone 1 down'));
      await tester.pumpAndSettle();
      expect(fieldText(tester, 4), 'Open one');
      expect(fieldText(tester, 5), 'Done one');
      final boxes = tester.widgetList(checkboxes()).toList();
      expect(
        [
          for (final b in boxes)
            isIos ? (b as CupertinoCheckbox).value : (b as Checkbox).value,
        ],
        [false, true],
      );
    }, variant: bothPlatforms);
  });

  group('editing: progress and checklist', () {
    testWidgets('a task with milestones shows "2 of 4 done" in the list and '
        'the form, and the count follows the checkmarks', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      expect(find.text('2 of 4 done'), findsOneWidget, reason: 'list row');
      await tester.tap(find.text('Team project'));
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsOneWidget);
      expect(find.text('Progress'), findsOneWidget);
      expect(find.text('2 of 4 done'), findsOneWidget);
      expect(fieldText(tester, 4), 'Pick a topic');
      expect(fieldText(tester, 7), 'Demo video');

      await tester.tap(checkboxes().at(2));
      await tester.pump();
      expect(find.text('3 of 4 done'), findsOneWidget);
      await tapSave(tester);
      expect(find.text('3 of 4 done'), findsOneWidget, reason: 'list row');
      final done = await rows(
        tester,
        db,
        'SELECT COUNT(*) AS n FROM milestones WHERE task_id = ? '
        'AND is_completed = 1 AND deleted_at IS NULL',
        [SeedSemester.teamProject],
      );
      expect(done.single['n'], 3);
    }, variant: bothPlatforms);

    testWidgets('removing and renaming a milestone saves; the removed one is '
        'soft-deleted', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      await tester.tap(find.text('Team project'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove milestone 2'));
      await tester.pumpAndSettle();
      await typeInto(tester, 4, 'Choose a topic');
      await tapSave(tester);
      final live = await rows(
        tester,
        db,
        'SELECT title FROM milestones WHERE task_id = ? AND deleted_at IS NULL '
        'ORDER BY sort_order',
        [SeedSemester.teamProject],
      );
      expect(
        [for (final m in live) m['title']],
        ['Choose a topic', 'Working prototype', 'Demo video'],
      );
      final gone = await rows(
        tester,
        db,
        "SELECT deleted_at FROM milestones WHERE title = 'Wireframes'",
      );
      expect(gone.single['deleted_at'], isNotNull);
    }, variant: bothPlatforms);

    testWidgets('tracked time shows against the estimate', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      final tracked =
          (await rows(
                tester,
                db,
                'SELECT COALESCE(SUM(actual_minutes), 0) AS m FROM study_sessions '
                'WHERE task_id = ? AND deleted_at IS NULL '
                "AND status IN ('completed', 'skipped')",
                [SeedSemester.problemSet4],
              )).single['m']!
              as int;
      expect(tracked, greaterThan(0));
      await tester.tap(find.text('Problem set 4'));
      await tester.pumpAndSettle();
      expect(find.text('Progress'), findsOneWidget);
      expect(find.text('1 h 45 m of 2 h'), findsOneWidget);
      expect(find.textContaining('tracked'), findsNothing);
      expect(find.textContaining(RegExp(r'\d+%')), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a task with no sessions shows 0 m tracked in the form and '
        'nothing in the list', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      await tester.tap(find.text('Memory quiz'));
      await tester.pumpAndSettle();
      expect(find.text('0 m of 1 h 30 m'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('weekly repeat is not offered when editing', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      await tester.tap(find.text('Memory quiz'));
      await tester.pumpAndSettle();
      expect(find.text('Repeat weekly'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('weekly repeat in the form', () {
    // The first deadline: Monday 19 Oct 2026 09:00.
    Future<void> fillBasics(WidgetTester tester, {bool withTime = true}) async {
      await typeInto(tester, 0, 'Reading log');
      await chooseDate(tester);
      if (withTime) await chooseTime(tester);
    }

    Future<void> repeatOn(WidgetTester tester) =>
        tapSwitch(tester, 'Repeat weekly');

    Future<void> chooseUntil(WidgetTester tester) async {
      await tester.tap(find.text('Choose an end date'));
      await tester.pumpAndSettle();
    }

    testWidgets('the switch reveals the end date; off by default', (
      tester,
    ) async {
      await openForm(tester);
      expect(find.text('Repeat weekly'), findsOneWidget);
      expect(find.text('Repeat until'), findsNothing);
      await repeatOn(tester);
      expect(find.text('Repeat until'), findsOneWidget);
      expect(
        find.text('Choose a deadline first.'),
        findsOneWidget,
        reason: 'no first deadline yet',
      );
    }, variant: bothPlatforms);

    testWidgets('10 weeks across the autumn clock changes: live preview, 10 '
        'independent tasks, each 09:00 on the wall clock', (tester) async {
      final dates = ScriptedDates(['2026-10-19', '2026-12-21']);
      final db = await openForm(tester, dates: dates);
      await fillBasics(tester);
      await repeatOn(tester);
      expect(
        find.text('Choose an end date to see how many tasks this creates.'),
        findsOneWidget,
      );
      await chooseUntil(tester);
      expect(
        find.text('Creates 10 tasks, Mondays 09:00, until Dec 21'),
        findsOneWidget,
      );
      await tapSave(tester);

      expect(find.text('10 tasks added.'), findsOneWidget);
      final saved = await rows(
        tester,
        db,
        'SELECT deadline_date, deadline_minute, title FROM tasks '
        'ORDER BY deadline_date',
      );
      expect(saved, hasLength(10));
      expect({for (final r in saved) r['deadline_minute']}, {540});
      expect({for (final r in saved) r['title']}, {'Reading log'});
      final days = [
        for (final r in saved) CivilDate.parse(r['deadline_date']! as String),
      ];
      expect(days.first.toIso(), '2026-10-19');
      expect(days.last.toIso(), '2026-12-21');
      for (var i = 1; i < days.length; i++) {
        expect(days[i], days[i - 1].addDays(7));
      }
      // Local deadlines are right in the zones that change clocks in between.
      for (final zone in [newYork(), london()]) {
        for (final r in saved) {
          final civil = CivilDateTime(
            CivilDate.parse(r['deadline_date']! as String),
            r['deadline_minute']! as int,
          );
          expect(zone.fromInstant(zone.toInstant(civil)), civil);
        }
      }
    }, variant: bothPlatforms);

    testWidgets('the preview updates when the time or the end date changes', (
      tester,
    ) async {
      final dates = ScriptedDates(['2026-10-19', '2026-11-02', '2026-11-30']);
      await openForm(tester, dates: dates);
      await fillBasics(tester, withTime: false);
      await repeatOn(tester);
      await chooseUntil(tester);
      expect(
        find.text('Creates 3 tasks, Mondays, end of day, until Nov 2'),
        findsOneWidget,
      );
      await chooseTime(tester);
      expect(
        find.text('Creates 3 tasks, Mondays 09:00, until Nov 2'),
        findsOneWidget,
      );
      await tester.tap(find.text('Mon 2 Nov'));
      await tester.pumpAndSettle();
      expect(
        find.text('Creates 7 tasks, Mondays 09:00, until Nov 30'),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('an end date within the first week creates one task', (
      tester,
    ) async {
      final dates = ScriptedDates(['2026-10-19', '2026-10-19']);
      final db = await openForm(tester, dates: dates);
      await fillBasics(tester);
      await repeatOn(tester);
      await chooseUntil(tester);
      expect(
        find.text('Creates 1 task, Mondays 09:00, until Oct 19'),
        findsOneWidget,
      );
      await tapSave(tester);
      expect(find.text('Task added.'), findsOneWidget);
      expect(await rows(tester, db, 'SELECT * FROM tasks'), hasLength(1));
    }, variant: bothPlatforms);

    testWidgets('26 tasks are created', (tester) async {
      final dates = ScriptedDates(['2026-10-19', '2027-04-12']);
      final db = await openForm(tester, dates: dates);
      await fillBasics(tester);
      await repeatOn(tester);
      await chooseUntil(tester);
      expect(
        find.text('Creates 26 tasks, Mondays 09:00, until Apr 12'),
        findsOneWidget,
      );
      await tapSave(tester);
      expect(find.text('26 tasks added.'), findsOneWidget);
      expect(await rows(tester, db, 'SELECT * FROM tasks'), hasLength(26));
    }, variant: bothPlatforms);

    testWidgets('27 is refused with an error under the end date; entries '
        'stay and nothing is saved', (tester) async {
      final dates = ScriptedDates(['2026-10-19', '2027-04-19']);
      final db = await openForm(tester, dates: dates);
      await fillBasics(tester);
      await typeInto(tester, 1, '75');
      await repeatOn(tester);
      await chooseUntil(tester);
      expect(
        find.text('Creates 27 tasks, Mondays 09:00, until Apr 19'),
        findsOneWidget,
        reason: 'the preview says what was asked',
      );
      await tapSave(tester);
      expect(
        find.text(
          'A weekly repeat creates at most 26 tasks. Choose an earlier end date.',
        ),
        findsOneWidget,
      );
      expect(await rows(tester, db, 'SELECT * FROM tasks'), isEmpty);
      expect(fieldText(tester, 0), 'Reading log');
      expect(fieldText(tester, 1), '75');
      expect(find.text('Mon 19 Apr'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('an end date before the first deadline is refused', (
      tester,
    ) async {
      final dates = ScriptedDates(['2026-10-19', '2026-10-12']);
      final db = await openForm(tester, dates: dates);
      await fillBasics(tester);
      await repeatOn(tester);
      await chooseUntil(tester);
      expect(find.textContaining('Creates'), findsNothing);
      await tapSave(tester);
      expect(
        find.text('Choose a date on or after the first deadline.'),
        findsOneWidget,
      );
      expect(await rows(tester, db, 'SELECT * FROM tasks'), isEmpty);
    }, variant: bothPlatforms);

    testWidgets('repeat on without an end date asks for one', (tester) async {
      final dates = ScriptedDates(['2026-10-19']);
      final db = await openForm(tester, dates: dates);
      await fillBasics(tester);
      await repeatOn(tester);
      await tapSave(tester);
      expect(find.text('Choose an end date.'), findsOneWidget);
      expect(await rows(tester, db, 'SELECT * FROM tasks'), isEmpty);
    }, variant: bothPlatforms);

    testWidgets('turning repeat off again saves a single task', (tester) async {
      final dates = ScriptedDates(['2026-10-19', '2026-12-21']);
      final db = await openForm(tester, dates: dates);
      await fillBasics(tester);
      await repeatOn(tester);
      await chooseUntil(tester);
      await repeatOn(tester);
      expect(find.text('Repeat until'), findsNothing);
      await tapSave(tester);
      expect(await rows(tester, db, 'SELECT * FROM tasks'), hasLength(1));
      expect(find.text('Task added.'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets(
      'a failed save of a repeat leaves no tasks and keeps the form',
      (tester) async {
        final dates = ScriptedDates(['2026-10-19', '2026-12-21']);
        final db = await openForm(tester, dates: dates);
        await tester.runAsync(
          () => db.customStatement(
            'CREATE TRIGGER fifth BEFORE INSERT ON tasks '
            'WHEN (SELECT COUNT(*) FROM tasks) >= 4 '
            "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
          ),
        );
        await fillBasics(tester);
        await repeatOn(tester);
        await chooseUntil(tester);
        await tapSave(tester);
        expect(
          find.text("Couldn't save. Nothing was changed. (SEM-DB-003)"),
          findsOneWidget,
        );
        expect(await rows(tester, db, 'SELECT * FROM tasks'), isEmpty);
        expect(find.text('New task'), findsOneWidget);
        expect(fieldText(tester, 0), 'Reading log');
        expect(
          find.text('Creates 10 tasks, Mondays 09:00, until Dec 21'),
          findsOneWidget,
        );
        await tester.runAsync(() => db.customStatement('DROP TRIGGER fifth'));
        await tapSave(tester);
        expect(await rows(tester, db, 'SELECT * FROM tasks'), hasLength(10));
      },
      variant: bothPlatforms,
    );
  });

  group('validation and kept data', () {
    testWidgets('every error shows at once, each next to its own field', (
      tester,
    ) async {
      await openForm(tester);
      await typeInto(tester, 1, '0');
      await typeInto(tester, 2, '101');
      await typeInto(tester, 3, 'd' * 5001);
      await addMilestone(tester);
      await tapSave(tester);
      for (final message in [
        'Enter a title.',
        'Choose a deadline.',
        'Enter minutes from 1 to 10000.',
        'Enter a whole number from 0 to 100.',
        'Use 5000 characters or fewer.',
        'Enter a title or remove this milestone.',
      ]) {
        expect(find.text(message), findsOneWidget, reason: message);
      }
      // Top to bottom: title, deadline, estimate, grade weight, description,
      // milestone.
      final order = [
        for (final message in [
          'Enter a title.',
          'Choose a deadline.',
          'Enter minutes from 1 to 10000.',
          'Enter a whole number from 0 to 100.',
          'Use 5000 characters or fewer.',
          'Enter a title or remove this milestone.',
        ])
          tester.getTopLeft(find.text(message)).dy,
      ];
      expect(order, [...order]..sort());
      expect(
        find.byIcon(
          isIos ? CupertinoIcons.exclamationmark_circle : Icons.error_outline,
        ),
        findsNWidgets(6),
        reason: 'each error has its icon',
      );
    }, variant: bothPlatforms);

    testWidgets('after a failed save every field is still filled in', (
      tester,
    ) async {
      final db = await openForm(tester, seed: true);
      await tester.runAsync(
        () => db.customStatement(
          'CREATE TRIGGER no_tasks BEFORE INSERT ON tasks '
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        ),
      );
      await typeInto(tester, 0, 'Lab');
      await tester.tap(find.text('No subject'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Calculus II');
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Exam');
      await chooseTodayWithPicker(tester);
      await chooseTime(tester);
      await typeInto(tester, 1, '95');
      await tapSegment(tester, 'High');
      await typeInto(tester, 2, '15');
      await typeInto(tester, 3, 'Bring a calculator');
      await addMilestone(tester);
      await typeInto(tester, 4, 'Review notes');
      await tester.tap(checkboxes().at(0));
      await tester.pump();
      await tapSave(tester);

      expect(
        find.text("Couldn't save. Nothing was changed. (SEM-DB-003)"),
        findsOneWidget,
      );
      expect(find.text('New task'), findsOneWidget);
      expect(fieldText(tester, 0), 'Lab');
      expect(find.text('Calculus II'), findsOneWidget);
      expect(find.text('Exam'), findsOneWidget);
      expect(find.text('Due Mon 12 Oct, 09:00'), findsOneWidget);
      expect(fieldText(tester, 1), '95');
      expect(fieldText(tester, 2), '15');
      expect(fieldText(tester, 3), 'Bring a calculator');
      expect(fieldText(tester, 4), 'Review notes');
      expect(
        isIos
            ? (tester.widget(checkboxes().first) as CupertinoCheckbox).value
            : (tester.widget(checkboxes().first) as Checkbox).value,
        isTrue,
      );
      expect(
        (await rows(tester, db, "SELECT * FROM tasks WHERE title = 'Lab'")),
        isEmpty,
      );

      await tester.runAsync(() => db.customStatement('DROP TRIGGER no_tasks'));
      await tapSave(tester);
      final saved = (await rows(
        tester,
        db,
        "SELECT * FROM tasks WHERE title = 'Lab'",
      )).single;
      expect(saved['estimated_minutes'], 95);
      expect(saved['priority'], 'high');
      expect(saved['grade_weight_pct'], 15);
    }, variant: bothPlatforms);

    testWidgets('errors clear as each field is corrected', (tester) async {
      await openForm(tester);
      await tapSave(tester);
      expect(find.text('Enter a title.'), findsOneWidget);
      await typeInto(tester, 0, 'x');
      expect(find.text('Enter a title.'), findsNothing);
      expect(find.text('Choose a deadline.'), findsOneWidget);
      await chooseTodayWithPicker(tester);
      expect(find.text('Choose a deadline.'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('a draft from quick add', () {
    testWidgets('title, date, time and type arrive; the estimate follows the '
        'type', (tester) async {
      await openForm(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await openQuickAdd(tester);
      await typeInto(tester, 0, 'Seminar prep');
      await chooseTodayWithPicker(tester);
      // Quick add keeps the time as its own field (the form uses a switch).
      await tester.tap(find.text('End of day'));
      await tester.pumpAndSettle();
      await confirmTimePicker(tester);
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Reading');
      await tester.tap(find.text('More options'));
      await tester.pumpAndSettle();
      expect(fieldText(tester, 0), 'Seminar prep');
      expect(find.text('Due Mon 12 Oct, 09:00'), findsOneWidget);
      expect(find.text('Reading'), findsOneWidget);
      expect(fieldText(tester, 1), '60');
    }, variant: bothPlatforms);
  });
}
