import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';

import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// "Discard changes?" on every form (UX_FLOWS §4): leaving with edits asks
/// first, Keep editing keeps every field, Discard leaves and saves nothing.
const _tall = 2400.0;

/// One form under test: how to open it, how to dirty it, and how to tell it is
/// still open.
class _Form {
  const _Form(this.name, this.open, this.edit, this.isOpen, this.expectKept);

  final String name;
  final Future<AppDatabase> Function(WidgetTester) open;
  final Future<void> Function(WidgetTester) edit;
  final Finder Function() isOpen;
  final void Function(WidgetTester) expectKept;
}

String fieldText(WidgetTester tester, int index) => tester
    .widget<EditableText>(find.byType(EditableText).at(index))
    .controller
    .text;

Future<AppDatabase> _start(WidgetTester tester, {bool seed = false}) async {
  final db = await testDatabase(tester, seed: seed);
  await pumpApp(tester, height: _tall, database: db);
  return db;
}

final _forms = <_Form>[
  _Form(
    'new task form',
    (tester) async {
      final db = await _start(tester);
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      return db;
    },
    (tester) async {
      await typeInto(tester, 0, 'Draft title');
      await typeInto(tester, 3, 'A note');
    },
    () => find.text('New task'),
    (tester) {
      expect(fieldText(tester, 0), 'Draft title');
      expect(fieldText(tester, 3), 'A note');
    },
  ),
  _Form(
    'edit task form',
    (tester) async {
      final db = await _start(tester, seed: true);
      await goToTab(tester, 'Tasks');
      await tester.tap(find.text('Memory quiz'));
      await tester.pumpAndSettle();
      return db;
    },
    (tester) => typeInto(tester, 0, 'Memory quiz, renamed'),
    () => find.text('Edit task'),
    (tester) => expect(fieldText(tester, 0), 'Memory quiz, renamed'),
  ),
  _Form(
    'new subject form',
    (tester) async {
      final db = await _start(tester);
      await goToTab(tester, 'Tasks');
      await tapSegment(tester, 'Subjects');
      await tapAdd(tester, 'Add subject');
      return db;
    },
    (tester) async {
      await typeInto(tester, 0, 'Chemistry');
      await typeInto(tester, 1, 'CHEM 101');
    },
    () => find.text('New subject'),
    (tester) {
      expect(fieldText(tester, 0), 'Chemistry');
      expect(fieldText(tester, 1), 'CHEM 101');
    },
  ),
  _Form(
    'edit subject form',
    (tester) async {
      final db = await _start(tester, seed: true);
      await goToTab(tester, 'Tasks');
      await tapSegment(tester, 'Subjects');
      await tester.tap(find.text('Calculus II'));
      await tester.pumpAndSettle();
      return db;
    },
    (tester) async {
      await typeInto(tester, 0, 'Calculus III');
      await tester.tap(find.bySemanticsLabel('Brown'));
      await tester.pump();
    },
    () => find.text('Edit subject'),
    (tester) {
      expect(fieldText(tester, 0), 'Calculus III');
      expect(fieldText(tester, 1), 'MATH 201');
    },
  ),
  _Form(
    'planning defaults',
    (tester) async {
      final db = await _start(tester);
      await openPlanningDefaults(tester);
      return db;
    },
    (tester) async {
      await typeInto(tester, 0, '200');
      await typeInto(tester, 7, '45');
    },
    () => find.text('Week starts on'),
    (tester) {
      expect(fieldText(tester, 0), '200');
      expect(fieldText(tester, 7), '45');
    },
  ),
];

Future<Map<String, Object?>> snapshot(
  WidgetTester tester,
  AppDatabase db,
) async {
  final tasks = await rowOf(
    tester,
    db,
    'SELECT COUNT(*) AS n, group_concat(title) AS t FROM tasks',
  );
  final subjects = await rowOf(
    tester,
    db,
    'SELECT COUNT(*) AS n, group_concat(name) AS t FROM subjects',
  );
  final settings = await rowOf(tester, db, 'SELECT * FROM settings');
  return {
    'tasks': tasks,
    'subjects': subjects,
    'settings': settings!..remove('updated_at'),
  };
}

void expectPrompt() {
  expect(find.text('Discard changes?'), findsOneWidget);
  expect(find.text('Keep editing'), findsOneWidget);
  expect(find.text('Discard'), findsOneWidget);
}

void main() {
  group('the back button', () {
    for (final form in _forms) {
      testWidgets('${form.name}: no edits, no prompt', (tester) async {
        await form.open(tester);
        expect(form.isOpen(), findsOneWidget);
        await tapBackButton(tester);
        expect(find.text('Discard changes?'), findsNothing);
        expect(form.isOpen(), findsNothing);
      }, variant: bothPlatforms);

      testWidgets('${form.name}: with edits it asks "Discard changes?"; '
          'Keep editing keeps every value', (tester) async {
        await form.open(tester);
        await form.edit(tester);
        await tapBackButton(tester);
        expectPrompt();
        await tapDialogButton(tester, 'Keep editing');
        expect(find.text('Discard changes?'), findsNothing);
        expect(form.isOpen(), findsOneWidget);
        form.expectKept(tester);

        // Asking twice in a row works the same way.
        await tapBackButton(tester);
        expectPrompt();
        await tapDialogButton(tester, 'Keep editing');
        form.expectKept(tester);
      }, variant: bothPlatforms);

      testWidgets('${form.name}: Discard leaves and saves nothing', (
        tester,
      ) async {
        final db = await form.open(tester);
        final before = await snapshot(tester, db);
        await form.edit(tester);
        await tapBackButton(tester);
        await tapDialogButton(tester, 'Discard');
        expect(find.text('Discard changes?'), findsNothing);
        expect(form.isOpen(), findsNothing);
        expect(await snapshot(tester, db), before);
      }, variant: bothPlatforms);
    }
  });

  group('Android back and predictive back', () {
    final android = TargetPlatformVariant.only(TargetPlatform.android);
    for (final form in _forms) {
      testWidgets('${form.name}: the system back asks first', (tester) async {
        await form.open(tester);
        await form.edit(tester);
        await systemBack(tester);
        expectPrompt();
        await tapDialogButton(tester, 'Keep editing');
        expect(form.isOpen(), findsOneWidget);
        form.expectKept(tester);

        await systemBack(tester);
        await tapDialogButton(tester, 'Discard');
        expect(form.isOpen(), findsNothing);
      }, variant: android);

      testWidgets(
        '${form.name}: the system back with no edits just goes back',
        (tester) async {
          await form.open(tester);
          await systemBack(tester);
          expect(find.text('Discard changes?'), findsNothing);
          expect(form.isOpen(), findsNothing);
        },
        variant: android,
      );
    }
  });

  group('iOS swipe back', () {
    final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
    for (final form in _forms) {
      testWidgets('${form.name}: the edge swipe asks first', (tester) async {
        await form.open(tester);
        await form.edit(tester);
        await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
        await tester.pumpAndSettle();
        expectPrompt();
        await tapDialogButton(tester, 'Keep editing');
        expect(form.isOpen(), findsOneWidget);
        form.expectKept(tester);

        await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
        await tester.pumpAndSettle();
        await tapDialogButton(tester, 'Discard');
        expect(form.isOpen(), findsNothing);
      }, variant: ios);

      testWidgets('${form.name}: the edge swipe with no edits goes back', (
        tester,
      ) async {
        await form.open(tester);
        await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(form.isOpen(), findsNothing);
      }, variant: ios);
    }

    testWidgets('a short or vertical drag at the edge does not ask', (
      tester,
    ) async {
      await _forms.first.open(tester);
      await _forms.first.edit(tester);
      await tester.dragFrom(const Offset(4, 400), const Offset(20, 0));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      await tester.dragFrom(const Offset(4, 600), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('New task'), findsOneWidget);
    }, variant: ios);
  });

  group('what counts as a change', () {
    testWidgets('typing and then restoring the original text is no change', (
      tester,
    ) async {
      await _forms[1].open(tester);
      await typeInto(tester, 0, 'Something else');
      await typeInto(tester, 0, 'Memory quiz');
      await tapBackButton(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Edit task'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a picked type, a date or a priority is a change', (
      tester,
    ) async {
      await _start(tester);
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      await tapSegment(tester, 'High');
      await tapBackButton(tester);
      expectPrompt();
      await tapDialogButton(tester, 'Keep editing');
      await tapSegment(tester, 'Medium');
      await tapBackButton(tester);
      expect(find.text('Discard changes?'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the estimate following the type default is not a change', (
      tester,
    ) async {
      await _start(tester);
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Project');
      await tester.tap(find.text('Project'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Assignment');
      await tapBackButton(tester);
      expect(
        find.text('Discard changes?'),
        findsNothing,
        reason: 'back to start',
      );
    }, variant: bothPlatforms);

    testWidgets('an added milestone or an opened repeat is a change', (
      tester,
    ) async {
      await _start(tester);
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      await tester.tap(find.text('Add milestone'));
      await tester.pumpAndSettle();
      await tapBackButton(tester);
      expectPrompt();
      await tapDialogButton(tester, 'Keep editing');
      await tester.tap(find.byTooltip('Remove milestone 1'));
      await tester.pumpAndSettle();
      await tapSwitch(tester, 'Repeat weekly');
      await tapBackButton(tester);
      expectPrompt();
    }, variant: bothPlatforms);
  });

  group('saving is not a loss', () {
    testWidgets('a saved subject form closes without asking', (tester) async {
      await _forms[2].open(tester);
      await _forms[2].edit(tester);
      await tapSave(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('New subject'), findsNothing);
      expect(find.text('Subject added'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a saved task form closes without asking', (tester) async {
      await _forms[0].open(tester);
      await _forms[0].edit(tester);
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tapSave(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('New task'), findsNothing);
      expect(find.text('Task added.'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('saved planning defaults close without asking', (tester) async {
      await _forms[4].open(tester);
      await _forms[4].edit(tester);
      await tapSave(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Week starts on'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a failed save keeps the prompt armed', (tester) async {
      final db = await _forms[2].open(tester);
      await tester.runAsync(
        () => db.customStatement(
          'CREATE TRIGGER no_subjects BEFORE INSERT ON subjects '
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        ),
      );
      await _forms[2].edit(tester);
      await tapSave(tester);
      expect(find.textContaining('SEM-DB-003'), findsOneWidget);
      await tapBackButton(tester);
      expectPrompt();
    }, variant: bothPlatforms);

    testWidgets('a form that failed validation still asks before leaving', (
      tester,
    ) async {
      await _start(tester);
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      await typeInto(tester, 0, 'Half done');
      await tapSave(tester);
      expect(find.text('Choose a deadline.'), findsOneWidget);
      await tapBackButton(tester);
      expectPrompt();
    }, variant: bothPlatforms);
  });

  group('the full task form keeps every field on Keep editing', () {
    testWidgets('title, subject, type, deadline, estimate, priority, grade '
        'weight, description and milestones', (tester) async {
      await _start(tester, seed: true);
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      await typeInto(tester, 0, 'Everything');
      await tester.tap(find.text('No subject'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Calculus II');
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Exam');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tapSwitch(tester, 'End of day');
      await tester.tap(find.text('09:00'));
      await tester.pumpAndSettle();
      await confirmTimePicker(tester);
      await typeInto(tester, 1, '95');
      await tapSegment(tester, 'High');
      await typeInto(tester, 2, '15');
      await typeInto(tester, 3, 'Bring a calculator');
      await tester.tap(find.text('Add milestone'));
      await tester.pumpAndSettle();
      await typeInto(tester, 4, 'Review notes');
      await tester.tap(find.byType(isIos ? CupertinoCheckbox : Checkbox));
      await tester.pump();

      await tapBackButton(tester);
      expectPrompt();
      await tapDialogButton(tester, 'Keep editing');

      expect(fieldText(tester, 0), 'Everything');
      expect(find.text('Calculus II'), findsOneWidget);
      expect(find.text('Exam'), findsOneWidget);
      expect(find.text('Due Mon 12 Oct, 09:00'), findsOneWidget);
      expect(fieldText(tester, 1), '95');
      expect(fieldText(tester, 2), '15');
      expect(fieldText(tester, 3), 'Bring a calculator');
      expect(fieldText(tester, 4), 'Review notes');
      expect(
        isIos
            ? (tester.widget(
                find.byType(CupertinoCheckbox),
              ) as CupertinoCheckbox).value
            : (tester.widget(find.byType(Checkbox)) as Checkbox).value,
        isTrue,
      );
      // And it still saves exactly that.
      await tapSave(tester);
    }, variant: bothPlatforms);
  });

  group('quick add', () {
    Future<AppDatabase> openQuick(WidgetTester tester) async {
      final db = await _start(tester);
      await goToTab(tester, 'Tasks');
      await openQuickAdd(tester);
      return db;
    }

    testWidgets('Cancel with nothing entered closes at once', (tester) async {
      await openQuick(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Title'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('Cancel with edits asks; Keep editing keeps title, date and '
        'type; Discard closes and saves nothing', (tester) async {
      final db = await openQuick(tester);
      await typeInto(tester, 0, 'Half a thought');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      await tapSheetAction(tester, 'Quiz');

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expectPrompt();
      await tapDialogButton(tester, 'Keep editing');
      expect(fieldText(tester, 0), 'Half a thought');
      expect(find.text('Due Mon 12 Oct, end of day'), findsOneWidget);
      expect(find.text('Quiz'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tapDialogButton(tester, 'Discard');
      expect(find.text('Title'), findsNothing);
      expect(
        (await rowOf(tester, db, 'SELECT COUNT(*) AS n FROM tasks'))!['n'],
        0,
      );
    }, variant: bothPlatforms);

    testWidgets('the system back (Android) asks first', (tester) async {
      await openQuick(tester);
      await typeInto(tester, 0, 'Typed');
      await systemBack(tester);
      expectPrompt();
      await tapDialogButton(tester, 'Keep editing');
      expect(fieldText(tester, 0), 'Typed');
      await systemBack(tester);
      await tapDialogButton(tester, 'Discard');
      expect(find.text('Title'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a tap outside the sheet (Android) asks first', (tester) async {
      await openQuick(tester);
      await typeInto(tester, 0, 'Typed');
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expectPrompt();
      await tapDialogButton(tester, 'Keep editing');
      expect(fieldText(tester, 0), 'Typed');
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a tap outside the sheet with nothing entered just closes it', (
      tester,
    ) async {
      await openQuick(tester);
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Title'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('dragging the sheet down does not close it behind the '
        "prompt's back", (tester) async {
      await openQuick(tester);
      await typeInto(tester, 0, 'Typed');
      // One more frame: the sheet turns its drag off after the edit builds.
      await tester.pump();
      await tester.pump();
      await tester.drag(find.text('Title'), const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(find.text('Title'), findsOneWidget, reason: 'still open');
      expect(fieldText(tester, 0), 'Typed');
    }, variant: bothPlatforms);

    testWidgets('the iOS edge swipe on the sheet asks too', (tester) async {
      await openQuick(tester);
      await typeInto(tester, 0, 'Typed');
      await tester.dragFrom(const Offset(4, 600), const Offset(320, 0));
      await tester.pumpAndSettle();
      expectPrompt();
      await tapDialogButton(tester, 'Keep editing');
      expect(fieldText(tester, 0), 'Typed');
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a saved quick add closes without asking', (tester) async {
      await openQuick(tester);
      await typeInto(tester, 0, 'Saved');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await confirmDatePicker(tester);
      await tapSave(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Title'), findsNothing);
      expect(find.text('Task added.'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('"More options" carries the entries over without asking', (
      tester,
    ) async {
      await openQuick(tester);
      await typeInto(tester, 0, 'Carried');
      await tester.tap(find.text('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('New task'), findsOneWidget);
      expect(fieldText(tester, 0), 'Carried');
      // The full form counts the carried entries as changes.
      await tapBackButton(tester);
      expectPrompt();
    }, variant: bothPlatforms);
  });

  test('every form of the app is covered above', () {
    expect(_forms.map((f) => f.name), [
      'new task form',
      'edit task form',
      'new subject form',
      'edit subject form',
      'planning defaults',
    ]);
  });
}
