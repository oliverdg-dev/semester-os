import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';

import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Progress on task rows and Today's reaction to tasks existing.
const _tall = 2400.0;

void main() {
  group('progress on the task list', () {
    testWidgets('tracked time against the estimate, and milestones on their '
        'own line', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      // Problem set 4: 60 + 45 minutes tracked of 120.
      expect(find.text('1 h 45 m of 2 h'), findsOneWidget);
      // Team project: 2 of 4 milestones, nothing tracked.
      expect(find.text('2 of 4 done'), findsOneWidget);
      // Sleep reading: 50 minutes of 60. Nobody else has tracked time (a
      // skipped session with 0 minutes shows nothing).
      expect(find.text('50 m of 1 h'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^[\dhm ]+ of [\dhm ]+$')),
        findsNWidgets(2),
      );
      // The row says only the numbers: no "tracked", no percentage.
      expect(find.textContaining('tracked'), findsNothing);
      expect(find.textContaining(RegExp(r'\d+%')), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('over the estimate the numbers say how far over, the bar '
        'stays full', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await tester.runAsync(
        () => db.customStatement(
          'UPDATE tasks SET estimated_minutes = 60 WHERE title = ?',
          ['Problem set 4'],
        ),
      );
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      expect(find.text('1 h 45 m of 1 h'), findsOneWidget);
      final bars = tester.widgetList<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bars.map((b) => b.value), contains(1.0));
    }, variant: bothPlatforms);

    testWidgets('a list with no sessions and no milestones shows no progress', (
      tester,
    ) async {
      final db = await testDatabase(tester);
      await tester.runAsync(
        () => db.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) '
          "VALUES ('t', 'Plain', 'exam', '2026-10-20', 1, 60, 1, 1)",
        ),
      );
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      expect(find.text('Plain'), findsOneWidget);
      expect(find.textContaining('tracked'), findsNothing);
      expect(find.textContaining('done'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the row follows a milestone checked elsewhere, live', (
      tester,
    ) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      expect(find.text('2 of 4 done'), findsOneWidget);
      await asyncDb(
        tester,
        () => db.customUpdate(
          "UPDATE milestones SET is_completed = 1 WHERE title = 'Demo video'",
          updates: {db.milestones},
        ),
      );
      expect(find.text('3 of 4 done'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('Today reacts to tasks', () {
    testWidgets('no tasks: add your first deadline, with a Quick add button', (
      tester,
    ) async {
      final db = await testDatabase(tester);
      await pumpApp(tester, database: db);
      expect(find.text('Add your first deadline'), findsOneWidget);
      expect(find.text('SemesterOS plans the rest.'), findsOneWidget);
      expect(find.text('No sessions planned yet'), findsNothing);
      expect(find.text('Next deadlines'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('open tasks: "No sessions planned yet" names the next deadline '
        'on two lines, with Study now and Open Plan', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await addStudyTimes(tester, db);
      await clearSessions(tester, db);
      await pumpApp(tester, height: _tall, database: db);
      expect(find.text('No sessions planned yet'), findsOneWidget);
      expect(find.text('Nothing planned today'), findsNothing);
      // The earliest open task is "Renew library card", due tomorrow (Monday
      // 12 October is "now"). The date has its own line, so "Oct" never wraps
      // alone onto a third line.
      expect(find.text('Next deadline: Renew library card'), findsOneWidget);
      expect(find.text('Tue 13 Oct · tomorrow'), findsOneWidget);
      expect(find.text('Add your first deadline'), findsNothing);
      expect(appButton(AppButtonKind.filled, 'Study now'), findsOneWidget);
      expect(find.text('Open Plan'), findsOneWidget);
      expect(find.text('Start now'), findsNothing, reason: 'no session yet');
    }, variant: bothPlatforms);

    testWidgets('it reacts live: a task added, completed and deleted', (
      tester,
    ) async {
      final db = await testDatabase(tester);
      await addStudyTimes(tester, db);
      await pumpApp(tester, database: db);
      expect(find.text('Add your first deadline'), findsOneWidget);

      await asyncDb(
        tester,
        () => db.customUpdate(
          'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) VALUES '
          "('a', 'Later', 'exam', '2026-11-20', 1439, 60, 1, 1), "
          "('b', 'Sooner', 'exam', '2026-10-15', 1439, 60, 1, 1)",
          updates: {db.tasks},
        ),
      );
      expect(find.text('Next deadline: Sooner'), findsOneWidget);
      expect(find.text('Thu 15 Oct · in 3 days'), findsOneWidget);

      await asyncDb(
        tester,
        () => db.customUpdate(
          "UPDATE tasks SET status = 'completed', completed_at = 5 "
          "WHERE id = 'b'",
          updates: {db.tasks},
        ),
      );
      expect(find.text('Next deadline: Later'), findsOneWidget);
      expect(find.text('Fri 20 Nov · in 39 days'), findsOneWidget);

      await asyncDb(
        tester,
        () => db.customUpdate(
          "UPDATE tasks SET status = 'completed', completed_at = 5 "
          "WHERE id = 'a'",
          updates: {db.tasks},
        ),
      );
      expect(
        find.text('Add your next deadline'),
        findsOneWidget,
        reason: 'only completed tasks left: nothing open',
      );

      await asyncDb(
        tester,
        () => db.customUpdate(
          "UPDATE tasks SET status = 'incomplete', completed_at = NULL "
          "WHERE id = 'a'",
          updates: {db.tasks},
        ),
      );
      await asyncDb(
        tester,
        () => db.customUpdate(
          "UPDATE tasks SET deleted_at = 9 WHERE id = 'a'",
          updates: {db.tasks},
        ),
      );
      // A deleted task still was one.
      expect(find.text('Add your next deadline'), findsOneWidget);
      expect(find.text('Add your first deadline'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('"Next deadlines" lists the five earliest open tasks, by '
        'deadline, never a completed one', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, height: _tall, database: db);
      expect(find.text('Next deadlines'), findsOneWidget);
      const shown = [
        'Renew library card',
        'Problem set 5',
        'Read chapters 5 and 6',
        'Memory quiz',
        'Midterm exam',
      ];
      for (var i = 0; i < shown.length; i++) {
        expect(find.text(shown[i]), findsOneWidget, reason: shown[i]);
        if (i > 0) {
          expect(
            tester.getTopLeft(find.text(shown[i])).dy,
            greaterThan(tester.getTopLeft(find.text(shown[i - 1])).dy),
            reason: '${shown[i]} after ${shown[i - 1]}',
          );
        }
      }
      // Sixth and later open tasks, and completed ones, are not listed.
      for (final hidden in [
        'Research summary',
        'Design document',
        'Essay draft',
        'Team project',
        'Problem set 4',
        'Sleep study reading',
      ]) {
        expect(find.text(hidden), findsNothing, reason: hidden);
      }
      // The rows carry the task row pieces: subject and due text.
      expect(find.text('Due Wed 14 Oct, end of day'), findsOneWidget);
      expect(find.text('Calculus II'), findsNWidgets(2));
      expect(find.text('Due Wed 21 Oct, 09:00'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('fewer than five open tasks: only those are listed', (
      tester,
    ) async {
      final db = await testDatabase(tester);
      await tester.runAsync(
        () => db.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, '
          'deadline_minute, estimated_minutes, created_at, updated_at) VALUES '
          "('a', 'First', 'exam', '2026-10-15', 1439, 60, 1, 1), "
          "('b', 'Second', 'exam', '2026-10-16', 1439, 60, 1, 1)",
        ),
      );
      await pumpApp(tester, height: _tall, database: db);
      expect(find.text('Next deadlines'), findsOneWidget);
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a row is read-only (no complete toggle, no menu) and opens '
        'the task to edit; Back returns to Today', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, height: _tall, database: db);
      expect(find.byTooltip('Mark Problem set 5 complete'), findsNothing);
      expect(find.byTooltip('More actions for Problem set 5'), findsNothing);
      await tester.tap(find.text('Problem set 5'));
      await tester.pumpAndSettle();
      expect(find.text('Edit task'), findsOneWidget);
      await tapBackButton(tester);
      expect(find.text('Edit task'), findsNothing);
      expect(find.text('Next deadlines'), findsOneWidget);
      expect(find.text('Today'), findsWidgets);
    }, variant: bothPlatforms);

    testWidgets('an overdue open task still leads Today, labelled Overdue', (
      tester,
    ) async {
      final db = await testDatabase(tester);
      await addStudyTimes(tester, db);
      await tester.runAsync(
        () => db.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) '
          "VALUES ('a', 'Late essay', 'assignment', '2026-10-05', 1439, 60, 1, 1)",
        ),
      );
      await pumpApp(tester, database: db);
      expect(find.text('Overdue: Late essay'), findsOneWidget);
      expect(find.text('Next deadline: Late essay'), findsNothing);
      expect(find.text('Mon 5 Oct · overdue by 7 days'), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
