import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/tasks/presentation/widgets/task_tile.dart';

import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Today's wording when the earliest open task is late (UX_FLOWS §3): an
/// overdue task is "Overdue: …", not a "next deadline", and the lateness is
/// stated once in the block and once, with an icon, on the row.
///
/// "Now" is Monday 12 October 2026. Overdue is a day-level test, the same as
/// the Tasks row: a task due today is not overdue until today is over.
Future<void> _open(
  WidgetTester tester,
  List<(String title, String date, int minute)> tasks, {
  DateTime? now,
}) async {
  final db = await testDatabase(tester);
  await addStudyTimes(tester, db);
  await tester.runAsync(() async {
    for (var i = 0; i < tasks.length; i++) {
      final (title, date, minute) = tasks[i];
      await db.customStatement(
        'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
        'estimated_minutes, created_at, updated_at) '
        "VALUES ('t$i', '$title', 'assignment', '$date', $minute, 60, 1, 1)",
      );
    }
  });
  await pumpApp(tester, height: 1600, database: db, now: now);
}

void main() {
  group('the next-action block', () {
    testWidgets('earliest task overdue: "Overdue:" label, distance on line '
        'two, no "Next deadline"', (tester) async {
      await _open(tester, [('Late essay', '2026-08-09', 1439)]);
      expect(find.text('Overdue: Late essay'), findsOneWidget);
      expect(find.text('Next deadline: Late essay'), findsNothing);
      expect(find.text('Sun 9 Aug · overdue by 64 days'), findsOneWidget);
      // The row keeps its own marker with the icon, never colour alone.
      expect(find.text('Overdue since Sun 9 Aug'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TaskSummary),
          matching: find.byIcon(
            isIos ? CupertinoIcons.exclamationmark_circle : Icons.error_outline,
          ),
        ),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('overdue by exactly one day says "1 day"', (tester) async {
      await _open(tester, [('Yesterday task', '2026-10-11', 1439)]);
      expect(find.text('Overdue: Yesterday task'), findsOneWidget);
      expect(find.text('Sun 11 Oct · overdue by 1 day'), findsOneWidget);
      expect(find.textContaining('1 days'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('due today is not overdue', (tester) async {
      await _open(tester, [('Today task', '2026-10-12', 1439)]);
      expect(find.text('Next deadline: Today task'), findsOneWidget);
      expect(find.text('Mon 12 Oct · today'), findsOneWidget);
      expect(find.textContaining('Overdue'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the boundary: end of day today at 23:59 is not overdue, a '
        'minute later (tomorrow 00:00) it is', (tester) async {
      await _open(tester, [
        ('Edge task', '2026-10-12', 1439),
      ], now: DateTime(2026, 10, 12, 23, 59));
      expect(find.text('Next deadline: Edge task'), findsOneWidget);
      expect(find.textContaining('Overdue'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the boundary, one minute later', (tester) async {
      await _open(tester, [
        ('Edge task', '2026-10-12', 1439),
      ], now: DateTime(2026, 10, 13, 0, 0));
      expect(find.text('Overdue: Edge task'), findsOneWidget);
      expect(find.text('Mon 12 Oct · overdue by 1 day'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('none overdue: unchanged wording and heading', (tester) async {
      await _open(tester, [
        ('Soon', '2026-10-14', 1439),
        ('Later', '2026-10-20', 1439),
      ]);
      expect(find.text('Next deadline: Soon'), findsOneWidget);
      expect(find.text('Wed 14 Oct · in 2 days'), findsOneWidget);
      expect(find.text('Next deadlines'), findsOneWidget);
      expect(find.text('Deadlines'), findsNothing);
      expect(find.textContaining('Overdue'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('the list heading', () {
    testWidgets('mix of overdue and upcoming: "Next deadlines"', (
      tester,
    ) async {
      await _open(tester, [
        ('Late essay', '2026-10-05', 1439),
        ('Coming up', '2026-10-20', 1439),
      ]);
      expect(find.text('Overdue: Late essay'), findsOneWidget);
      expect(find.text('Next deadlines'), findsOneWidget);
      expect(find.text('Deadlines'), findsNothing);
      expect(find.text('Overdue since Mon 5 Oct'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('all overdue: "Deadlines"', (tester) async {
      await _open(tester, [
        ('Late essay', '2026-10-05', 1439),
        ('Later still', '2026-10-09', 1439),
      ]);
      expect(find.text('Overdue: Late essay'), findsOneWidget);
      expect(find.text('Deadlines'), findsOneWidget);
      expect(find.text('Next deadlines'), findsNothing);
      expect(find.text('Overdue since Mon 5 Oct'), findsOneWidget);
      expect(find.text('Overdue since Fri 9 Oct'), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
