import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/widgets/adaptive_dialogs.dart';
import 'package:semester_os/features/subjects/presentation/subject_actions.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_os/features/tasks/presentation/task_actions.dart';

import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// Delete confirmations (UX_FLOWS §4): only the verb deletes, every other way
/// out is Cancel, and no name breaks them.
Future<List<bool?>> _confirm(WidgetTester tester) async {
  final answer = <bool?>[null];
  setWindowSize(tester, 400, 800);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light, platform: defaultTargetPlatform),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer[0] = await showConfirmDialog(
              context,
              title: 'Delete it?',
              confirmLabel: 'Delete',
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return answer;
}

final _ways = <String, Future<void> Function(WidgetTester)>{
  'Escape': (t) => t.sendKeyEvent(LogicalKeyboardKey.escape),
  'Back': (t) => t.binding.handlePopRoute(),
  'a tap outside': (t) => t.tapAt(const Offset(5, 5)),
};

/// Quotes, emoji and right-to-left text, padded to [length].
String _awkward(int length) {
  const start = '"O\'Brien" 👩‍🔬📚 مراجعة الفصل ';
  return start + 'w' * (length - start.runes.length);
}

Future<AppDatabase> _openWith(
  WidgetTester tester, {
  required String title,
  required String subject,
}) async {
  final db = await testDatabase(tester);
  await tester.runAsync(() async {
    await db.customStatement(
      'INSERT INTO subjects (id, name, color_index, created_at, updated_at) '
      "VALUES ('s', ?, 0, 1, 1)",
      [subject],
    );
    await db.customStatement(
      'INSERT INTO tasks (id, subject_id, title, type, deadline_date, deadline_minute, '
      'estimated_minutes, priority, status, created_at, updated_at) '
      "VALUES ('t', 's', ?, 'assignment', '2026-10-20', 1439, 60, 'medium', "
      "'incomplete', 1, 1)",
      [title],
    );
  });
  await pumpApp(tester, width: 320, height: 568, database: db);
  await goToTab(tester, 'Tasks');
  return db;
}

Future<int> _live(WidgetTester tester, AppDatabase db, String table) async =>
    (await tester.runAsync(
      () => db
          .customSelect(
            'SELECT COUNT(*) AS n FROM $table WHERE deleted_at IS NULL',
          )
          .getSingle(),
    ))!.read<int>('n');

void main() {
  for (final MapEntry(key: name, value: leave) in _ways.entries) {
    testWidgets('$name is Cancel', (tester) async {
      final answer = await _confirm(tester);
      await leave(tester);
      await tester.pumpAndSettle();
      expect(find.text('Delete it?'), findsNothing);
      expect(answer.single, isFalse);
    }, variant: bothPlatforms);
  }

  testWidgets('the safe choice is the default', (tester) async {
    final answer = await _confirm(tester);
    if (isIos) {
      CupertinoDialogAction action(String label) =>
          tester.widget(find.widgetWithText(CupertinoDialogAction, label));
      expect(action('Cancel').isDefaultAction, isTrue);
      expect(action('Delete').isDefaultAction, isFalse);
      expect(action('Delete').isDestructiveAction, isTrue);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Delete it?'), findsNothing);
    expect(answer.single, isFalse, reason: 'Enter cancels');
  }, variant: bothPlatforms);

  testWidgets('counts are singular and plural', (tester) async {
    String? task(int n, [int minutes = 0]) => TaskDeleteCopy.message(
      TaskDeletionImpact(
        sessionCount: n,
        trackedMinutes: minutes,
        hasLiveSession: false,
      ),
    );
    expect(task(0), isNull);
    expect(task(1), 'This removes 1 study session.');
    expect(task(2), 'This removes 2 study sessions.');
    expect(task(0, 1), 'This removes 1 m of tracked time.');
    expect(
      task(1, 50),
      'This removes 1 study session and 50 m of tracked time.',
    );
    expect(SubjectDeleteCopy.taskCount(1), 'It has 1 task.');
    expect(SubjectDeleteCopy.taskCount(2), 'It has 2 tasks.');
  });

  for (final size in ['the task', 'the subject']) {
    testWidgets('a long awkward name, 320 dp, text 3.0: $size', (tester) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final ofTask = size == 'the task';
      final title = _awkward(200), subject = _awkward(100);
      final db = await _openWith(tester, title: title, subject: subject);
      if (!ofTask) await tapSegment(tester, 'Subjects');
      final name = ofTask ? title : subject;
      final table = ofTask ? 'tasks' : 'subjects';
      // Brings a choice to the top of whatever scrolls it and taps it there: a
      // choice can be taller than the room it scrolls in.
      Future<void> choose(String choice) async {
        final text = find.text(choice).last;
        await tester.ensureVisible(text);
        await tester.pumpAndSettle();
        await tester.tapAt(tester.getRect(text).topCenter + const Offset(0, 8));
        await tester.pumpAndSettle();
      }

      Future<void> ask() async {
        tester.platformDispatcher.textScaleFactorTestValue = 1;
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('More actions for $name'));
        await tester.pumpAndSettle();
        // The long name is in the menu already; grow the text there.
        tester.platformDispatcher.textScaleFactorTestValue = 3;
        await tester.pumpAndSettle();
        await choose('Delete');
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Delete "O\'Brien"'), findsOneWidget);
      }

      await ask();
      await choose('Cancel');
      expect(await _live(tester, db, table), 1);

      await ask();
      if (ofTask) {
        await choose('Delete');
      } else {
        await choose('Delete its tasks too');
        if (!isIos) await choose('Delete');
      }
      expect(tester.takeException(), isNull);
      expect(await _live(tester, db, table), 0);
      expect(await _live(tester, db, 'tasks'), 0);
    }, variant: bothPlatforms);
  }

  for (final MapEntry(key: name, value: leave) in _ways.entries) {
    testWidgets('the subject choice: $name deletes nothing', (tester) async {
      final db = await _openWith(tester, title: 'Essay', subject: 'Biology');
      await tapSegment(tester, 'Subjects');
      await rowAction(tester, name: 'Biology', action: 'Delete');
      expect(find.text('Delete Biology?'), findsOneWidget);
      await leave(tester);
      await tester.pumpAndSettle();
      expect(find.text('Delete Biology?'), findsNothing);
      expect(await _live(tester, db, 'subjects'), 1);
      expect(await _live(tester, db, 'tasks'), 1);
    }, variant: bothPlatforms);
  }

  testWidgets('Enter on the subject choice deletes nothing', (tester) async {
    final db = await _openWith(tester, title: 'Essay', subject: 'Biology');
    await tapSegment(tester, 'Subjects');
    await rowAction(tester, name: 'Biology', action: 'Delete');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    // Android: Enter is Cancel. The iOS sheet has no default to press.
    if (!isIos) expect(find.text('Delete Biology?'), findsNothing);
    expect(await _live(tester, db, 'subjects'), 1);
    expect(await _live(tester, db, 'tasks'), 1);
  }, variant: bothPlatforms);
}
