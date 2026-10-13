import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/time/civil_format.dart';
import 'package:semester_os/core/time/civil_time.dart';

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
      expect(find.text('1 h 45 m of 2 h tracked (88%)'), findsOneWidget);
      // Team project: 2 of 4 milestones, nothing tracked.
      expect(find.text('2 of 4 done'), findsOneWidget);
      // Sleep reading: 50 minutes of 60. Nobody else has tracked time (a
      // skipped session with 0 minutes shows nothing).
      expect(find.text('50 m of 1 h tracked (83%)'), findsOneWidget);
      expect(find.textContaining('tracked ('), findsNWidgets(2));
    }, variant: bothPlatforms);

    testWidgets('over the estimate the number passes 100 %, the bar stays '
        'full', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await tester.runAsync(
        () => db.customStatement(
          'UPDATE tasks SET estimated_minutes = 60 WHERE title = ?',
          ['Problem set 4'],
        ),
      );
      await pumpApp(tester, height: _tall, database: db);
      await goToTab(tester, 'Tasks');
      expect(find.text('1 h 45 m of 1 h tracked (175%)'), findsOneWidget);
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
    Future<String> nextDeadline(WidgetTester tester, AppDatabase db) async {
      final row = await rowOf(
        tester,
        db,
        'SELECT title, deadline_date FROM tasks WHERE deleted_at IS NULL '
        "AND status <> 'completed' ORDER BY deadline_date, deadline_minute, "
        'title LIMIT 1',
      );
      return 'Next deadline: ${row!['title']}, '
          '${formatCivilDate(CivilDate.parse(row['deadline_date']! as String))}';
    }

    testWidgets('no tasks: add your first deadline, with a Quick add button', (
      tester,
    ) async {
      final db = await testDatabase(tester);
      await pumpApp(tester, database: db);
      expect(find.text('Add your first deadline'), findsOneWidget);
      expect(find.text('SemesterOS plans the rest.'), findsOneWidget);
      expect(find.text('Nothing planned today'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('open tasks: Nothing planned today names the next deadline, '
        'with no button that cannot work yet', (tester) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, database: db);
      expect(find.text('Nothing planned today'), findsOneWidget);
      expect(find.text(await nextDeadline(tester, db)), findsOneWidget);
      expect(find.text('Add your first deadline'), findsNothing);
      for (final cannotWorkYet in ['Study now', 'Open Plan', 'Start now']) {
        expect(find.text(cannotWorkYet), findsNothing);
      }
    }, variant: bothPlatforms);

    testWidgets('it reacts live: a task added, completed and deleted', (
      tester,
    ) async {
      final db = await testDatabase(tester);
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
      expect(find.text('Next deadline: Sooner, Thu 15 Oct'), findsOneWidget);

      await asyncDb(
        tester,
        () => db.customUpdate(
          "UPDATE tasks SET status = 'completed', completed_at = 5 "
          "WHERE id = 'b'",
          updates: {db.tasks},
        ),
      );
      expect(find.text('Next deadline: Later, Fri 20 Nov'), findsOneWidget);

      await asyncDb(
        tester,
        () => db.customUpdate(
          "UPDATE tasks SET status = 'completed', completed_at = 5 "
          "WHERE id = 'a'",
          updates: {db.tasks},
        ),
      );
      expect(
        find.text('Add your first deadline'),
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
      expect(find.text('Add your first deadline'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('an overdue open task is still the next deadline', (
      tester,
    ) async {
      final db = await testDatabase(tester);
      await tester.runAsync(
        () => db.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) '
          "VALUES ('a', 'Late essay', 'assignment', '2026-10-05', 1439, 60, 1, 1)",
        ),
      );
      await pumpApp(tester, database: db);
      expect(find.text('Next deadline: Late essay, Mon 5 Oct'), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
