import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/core/widgets/subject_swatch.dart';
import 'package:semester_os/features/dashboard/presentation/today_screen.dart';
import 'package:semester_os/features/sessions/presentation/session_timer_screen.dart';
import 'package:semester_os/features/subjects/data/subject_repository.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/subjects/presentation/subject_form_screen.dart';
import 'package:semester_os/features/tasks/application/task_providers.dart';
import 'package:semester_os/features/tasks/data/task_repository.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_os/features/tasks/presentation/master_detail.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';
import 'package:semester_os/features/tasks/presentation/tasks_screen.dart';
import 'package:semester_os/features/tasks/presentation/widgets/task_tile.dart';

import '../../support/pump_app.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// Tasks and Subjects as master-detail (RESPONSIVE_DESIGN §2, §3).
const _quiz = 'Memory quiz';
const _other = 'Problem set 5';
const _subject = 'Calculus II';
const _discard = 'Discard changes?';

TaskRepository taskRepo(AppDatabase db) =>
    TaskRepository(db, clock: Clock.fixed(testNow));

Future<AppDatabase> _open(
  WidgetTester tester, {
  double width = 1024,
  double height = 2400,
  bool seed = true,
  double scale = 1,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final db = await testDatabase(tester, seed: seed);
  await pumpApp(tester, width: width, height: height, database: db);
  // Unmount before the database closes, or a failed test hangs the runner.
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await goToTab(tester, 'Tasks');
  return db;
}

Future<void> _resize(
  WidgetTester tester,
  double width, [
  double height = 2400,
]) async {
  tester.view.physicalSize = Size(width, height);
  await tester.pumpAndSettle();
}

final _form = find.byType(TaskFormScreen);
final _list = find.byWidgetPredicate((w) => w is TaskTile);
final _empty = find.byType(TasksEmptyDetail);

/// The row text in the list (the form holds the title in a text field).
Finder _row(String title) => find.descendant(
  of: find.byWidgetPredicate((w) => w is SelectableRow),
  matching: find.text(title),
);

Future<void> _tapRow(WidgetTester tester, String title) async {
  await tester.ensureVisible(_row(title));
  await tester.pumpAndSettle();
  await tester.tap(_row(title));
  await tester.pumpAndSettle();
}

EditableText _field(WidgetTester tester, [int index = 0]) =>
    tester.widget<EditableText>(find.byType(EditableText).at(index));

String _titleText(WidgetTester tester) => _field(tester).controller.text;

bool _marked(WidgetTester tester, String title) => tester
    .widget<SelectableRow>(
      find.ancestor(
        of: _row(title),
        matching: find.byWidgetPredicate((w) => w is SelectableRow),
      ),
    )
    .selected;

GoRouter _router(WidgetTester tester, {Finder? within}) =>
    GoRouter.of(tester.element(within ?? find.byType(TasksMasterDetail)));

String _path(WidgetTester tester) =>
    _router(tester).routerDelegate.currentConfiguration.uri.path;

/// Closes the detail the way its bar button does.
Future<void> _close(WidgetTester tester) async {
  await tester.tap(
    isIos ? find.bySemanticsLabel('Close') : find.byType(CloseButton),
  );
  await tester.pumpAndSettle();
}

Future<String> _id(WidgetTester tester, AppDatabase db, String title) async =>
    (await rowOf(tester, db, 'SELECT id FROM tasks WHERE title = ?', [
          title,
        ]))!['id']!
        as String;

void main() {
  group('layout', () {
    testWidgets('empty detail beside a 360 dp list, per segment', (
      tester,
    ) async {
      await _open(tester);
      expect(find.text('Select a task'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('list pane'))).width,
        360,
      );
      expect(
        tester.getRect(_empty).left,
        greaterThan(tester.getRect(_row(_quiz)).right),
      );
      await tester.tap(
        find.descendant(of: _empty, matching: find.text('Quick add')),
      );
      await tester.pumpAndSettle();
      expect(find.text('More options'), findsOneWidget);
      await systemBack(tester);

      await tapSegment(tester, 'Subjects');
      expect(find.text('Select a subject'), findsOneWidget);
      await tester.tap(
        find.descendant(of: _empty, matching: find.text('Add subject')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SubjectFormScreen), findsOneWidget);
      expect(_row(_subject), findsOneWidget, reason: 'the list stays');
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    testWidgets('one pane below expanded and on a landscape phone', (
      tester,
    ) async {
      await _open(tester);
      for (final (w, h) in [(320.0, 700.0), (839.0, 768.0), (852.0, 393.0)]) {
        await _resize(tester, w, h);
        expect(_empty, findsNothing, reason: '$w x $h');
        expect(_list, findsWidgets);
      }
      await _resize(tester, 840);
      expect(_empty, findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    testWidgets('the open row is marked, visibly and in semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      await _tapRow(tester, _quiz);
      expect(_form, findsOneWidget);
      expect(_row(_other), findsOneWidget);
      expect(_marked(tester, _quiz), isTrue);
      expect(_marked(tester, _other), isFalse);
      // A shape at the edge, not only a fill.
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.ancestor(
                of: _row(_quiz),
                matching: find.byWidgetPredicate((w) => w is SelectableRow),
              ),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect((box.decoration as BoxDecoration).border, isNotNull);
      expect(
        tester.getSemantics(_row(_quiz)),
        isSemantics(isSelected: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(_row(_other)),
        isSemantics(isSelected: false, hasTapAction: true),
      );
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('Back and Close shut the detail before leaving', (
      tester,
    ) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      expect(
        isIos ? find.bySemanticsLabel('Close') : find.byType(CloseButton),
        findsOneWidget,
      );
      await systemBack(tester);
      expect(_form, findsNothing);
      expect(_empty, findsOneWidget);
      expect(_marked(tester, _quiz), isFalse);

      await _tapRow(tester, _quiz);
      await _close(tester);
      expect(_empty, findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('More options opens the new task in the pane', (tester) async {
      await _open(tester);
      await openNewTaskForm(tester);
      expect(_form, findsOneWidget);
      expect(_row(_quiz), findsOneWidget);
      expect(_path(tester), '/tasks/task/new');
    }, variant: bothPlatforms);
  });

  group('resize', () {
    testWidgets('keeps the item, typed text, focus and both scroll positions', (
      tester,
    ) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      await _resize(tester, 1024, 500);
      await typeInto(tester, 0, 'Typed, not saved');
      // Scroll the form and the list.
      final formScroll = find
          .descendant(of: _form, matching: find.byType(Scrollable))
          .first;
      await tester.drag(formScroll, const Offset(0, -200));
      await tester.pumpAndSettle();
      double formAt() =>
          tester.state<ScrollableState>(formScroll).position.pixels;
      final listScroll = find
          .descendant(
            of: find.byKey(const ValueKey('list pane')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(listScroll, const Offset(0, -120));
      await tester.pumpAndSettle();
      double listAt() =>
          tester.state<ScrollableState>(listScroll).position.pixels;
      // Back into the title after the drags, which may drop the keyboard.
      final focus = _field(tester).focusNode..requestFocus();
      await tester.pumpAndSettle();
      expect(focus.hasPrimaryFocus, isTrue);
      final form = formAt();
      final list = listAt();
      expect(form, greaterThan(0));
      expect(list, greaterThan(0));

      for (final (w, h) in [
        (700.0, 500.0),
        (1024.0, 500.0),
        (360.0, 500.0),
        (852.0, 393.0),
        (1366.0, 500.0),
      ]) {
        // 1366 comes last: the list scroll is compared there.
        await _resize(tester, w, h);
        expect(tester.takeException(), isNull, reason: '$w');
        final field = tester.widget<EditableText>(
          find.byType(EditableText, skipOffstage: false).first,
        );
        expect(field.controller.text, 'Typed, not saved', reason: '$w');
        expect(focus.hasPrimaryFocus, isTrue, reason: 'focus at $w');
        if (h == 500) expect(formAt(), form, reason: 'form scroll at $w');
        // One pane: the item is a pushed page with Back to the list.
        if (w < 840 || h < 480) {
          expect(_list, findsNothing);
          expect(
            isIos
                ? find.byType(CupertinoNavigationBarBackButton)
                : find.byType(BackButton),
            findsOneWidget,
          );
        }
      }
      expect(listAt(), list, reason: 'list scroll');
      await _resize(tester, 1024);
      expect(_marked(tester, _quiz), isTrue);
    }, variant: bothPlatforms);

    testWidgets('portrait and landscape rotation of a tablet', (tester) async {
      await _open(tester, width: 1194, height: 834);
      await _tapRow(tester, _quiz);
      await typeInto(tester, 0, 'Rotated');
      await _resize(tester, 834, 1194);
      expect(_titleText(tester), 'Rotated');
      await _resize(tester, 1194, 834);
      expect(_titleText(tester), 'Rotated');
      expect(_row(_quiz), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets(
      'a page opened narrow moves into the pane, and back leaves it',
      (tester) async {
        await _open(tester, width: 390, height: 844);
        await tester.tap(find.text(_quiz));
        await tester.pumpAndSettle();
        await typeInto(tester, 0, 'From a phone');
        await _resize(tester, 1024);
        expect(_titleText(tester), 'From a phone');
        expect(_marked(tester, _quiz), isTrue);
        await _resize(tester, 390, 844);
        await tapBackButton(tester);
        expect(find.text(_discard), findsOneWidget);
        await tapDialogButton(tester, 'Discard');
        expect(find.text(_other), findsOneWidget);
      },
      variant: bothPlatforms,
    );

    testWidgets('the new subject form survives a resize', (tester) async {
      await _open(tester);
      await tapSegment(tester, 'Subjects');
      await tapAdd(tester, 'Add subject');
      await typeInto(tester, 0, 'Chemistry');
      await _resize(tester, 700);
      expect(_titleText(tester), 'Chemistry');
      await _resize(tester, 1024);
      expect(_titleText(tester), 'Chemistry');
    }, variant: bothPlatforms);
  });

  group('direct jumps between two panes and one', () {
    const jumps = [
      ((1024.0, 900.0), (390.0, 844.0)),
      ((1024.0, 900.0), (599.0, 900.0)),
      ((840.0, 900.0), (412.0, 915.0)),
      ((1280.0, 800.0), (400.0, 800.0)),
      ((1280.0, 800.0), (852.0, 393.0)),
    ];

    double listAt(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const ValueKey('list pane')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;

    Future<void> scrollList(WidgetTester tester) async {
      await tester.drag(_row(_quiz), const Offset(0, -100));
      await tester.pumpAndSettle();
    }

    String heldTitle(WidgetTester tester) => tester
        .widget<EditableText>(
          find
              .descendant(
                of: find.byType(TaskFormScreen, skipOffstage: false),
                matching: find.byType(EditableText, skipOffstage: false),
                skipOffstage: false,
              )
              .first,
        )
        .controller
        .text;

    for (final (wide, narrow) in jumps) {
      testWidgets('open and edited: $wide and $narrow, both ways', (
        tester,
      ) async {
        await _open(tester, width: wide.$1, height: wide.$2);
        await _tapRow(tester, _quiz);
        await typeInto(tester, 0, 'Typed');
        await scrollList(tester);
        final list = listAt(tester);
        expect(list, greaterThan(0));
        final focus = _field(tester).focusNode..requestFocus();
        await tester.pumpAndSettle();
        for (var i = 0; i < 2; i++) {
          await _resize(tester, narrow.$1, narrow.$2);
          expect(tester.takeException(), isNull, reason: 'narrow');
          expect(heldTitle(tester), 'Typed');
          expect(focus.hasPrimaryFocus, isTrue);
          expect(_list, findsNothing);
          await _resize(tester, wide.$1, wide.$2);
          expect(tester.takeException(), isNull, reason: 'wide');
          expect(_titleText(tester), 'Typed');
          expect(focus.hasPrimaryFocus, isTrue);
          expect(listAt(tester), list);
          expect(_marked(tester, _quiz), isTrue);
        }
      }, variant: bothPlatforms);

      testWidgets('starting narrow: $narrow to $wide and back', (tester) async {
        await _open(tester, width: narrow.$1, height: narrow.$2);
        await tester.scrollUntilVisible(
          find.text(_quiz),
          100,
          scrollable: find
              .descendant(
                of: find.byType(TasksScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(_quiz));
        await tester.pumpAndSettle();
        await typeInto(tester, 0, 'Typed');
        await _resize(tester, wide.$1, wide.$2);
        expect(tester.takeException(), isNull);
        expect(_titleText(tester), 'Typed');
        await _resize(tester, narrow.$1, narrow.$2);
        expect(tester.takeException(), isNull);
        expect(heldTitle(tester), 'Typed');
      }, variant: bothPlatforms);
    }

    testWidgets('nothing open, the list keeps its place', (tester) async {
      await _open(tester, height: 900);
      await scrollList(tester);
      final list = listAt(tester);
      await _resize(tester, 390, 844);
      expect(tester.takeException(), isNull);
      await _resize(tester, 1024, 900);
      expect(tester.takeException(), isNull);
      expect(listAt(tester), list);
    }, variant: bothPlatforms);

    for (final (name, open, shown) in [
      (
        'the row menu',
        (WidgetTester t) async {
          await t.tap(find.byTooltip('More actions for $_quiz'));
          await t.pumpAndSettle();
        },
        'Mark complete',
      ),
      (
        'the type picker',
        (WidgetTester t) async {
          final field = find.widgetWithText(PickerField, 'Type');
          await t.ensureVisible(field);
          await t.pumpAndSettle();
          await t.tap(field);
          await t.pumpAndSettle();
        },
        'Project',
      ),
      ('quick add', openQuickAdd, 'Save and add another'),
      (
        'the discard question',
        (WidgetTester t) => _tapRow(t, 'Midterm exam'),
        _discard,
      ),
    ]) {
      testWidgets('with $name open', (tester) async {
        await _open(tester, height: 900);
        await _tapRow(tester, _quiz);
        await typeInto(tester, 0, 'Typed');
        await open(tester);
        expect(find.text(shown), findsOneWidget);
        for (final (w, h) in [(390.0, 844.0), (1024.0, 900.0)]) {
          await _resize(tester, w, h);
          expect(tester.takeException(), isNull, reason: '$w');
          expect(find.text(shown), findsOneWidget, reason: '$w');
          expect(heldTitle(tester), 'Typed');
        }
      }, variant: bothPlatforms);
    }

    testWidgets('with the Tasks tab hidden', (tester) async {
      await _open(tester, height: 900);
      await _tapRow(tester, _quiz);
      await typeInto(tester, 0, 'Typed');
      await goToTab(tester, 'Today');
      for (final (w, h) in [(390.0, 844.0), (1024.0, 900.0), (390.0, 844.0)]) {
        await _resize(tester, w, h);
        expect(tester.takeException(), isNull, reason: '$w');
      }
      await goToTab(tester, 'Tasks');
      expect(_titleText(tester), 'Typed');
      await _resize(tester, 1024, 900);
      expect(_titleText(tester), 'Typed');
      expect(_marked(tester, _quiz), isTrue);
    }, variant: bothPlatforms);

    testWidgets('with the timer over the tab', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await pumpToday(tester, h, width: 1024, height: 900);
      await goToTab(tester, 'Tasks');
      await _tapRow(tester, 'Essay');
      await typeInto(tester, 0, 'Typed');
      // A running session ticks, so nothing here ever settles.
      Future<void> frames() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
      }

      await tester.tap(barText('Essay'));
      await frames();
      expect(find.byType(SessionTimerScreen), findsOneWidget);
      for (final (w, h) in [(390.0, 844.0), (1024.0, 900.0), (390.0, 844.0)]) {
        tester.view.physicalSize = Size(w, h);
        await frames();
        expect(tester.takeException(), isNull, reason: '$w');
        expect(find.byType(SessionTimerScreen), findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await frames();
      expect(_titleText(tester), 'Typed');
      tester.view.physicalSize = const Size(1024, 900);
      await frames();
      expect(_titleText(tester), 'Typed');
      expect(_marked(tester, 'Essay'), isTrue);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    testWidgets('with Settings over the tab', (tester) async {
      await _open(tester, height: 900);
      await _tapRow(tester, _quiz);
      await typeInto(tester, 0, 'Typed');
      await tester.tap(
        isIos ? find.bySemanticsLabel('Settings') : find.byTooltip('Settings'),
      );
      await tester.pumpAndSettle();
      for (final (w, h) in [(390.0, 844.0), (1024.0, 900.0), (390.0, 844.0)]) {
        await _resize(tester, w, h);
        expect(tester.takeException(), isNull, reason: '$w');
        expect(find.text('Planning defaults'), findsOneWidget);
      }
      await systemBack(tester);
      expect(_titleText(tester), 'Typed');
    }, variant: bothPlatforms);
  });

  group('cold start', () {
    for (final (width, kind, table, column, name) in [
      (390.0, 'task', 'tasks', 'title', _quiz),
      (1024.0, 'task', 'tasks', 'title', _quiz),
      (390.0, 'subject', 'subjects', 'name', _subject),
      (1024.0, 'subject', 'subjects', 'name', _subject),
    ]) {
      testWidgets('at a $kind route, $width wide', (tester) async {
        final db = await testDatabase(tester, seed: true);
        final id = (await rowOf(
          tester,
          db,
          'SELECT id FROM $table WHERE $column = ?',
          [name],
        ))!['id']!;
        tester.platformDispatcher.defaultRouteNameTestValue =
            '/tasks/$kind/$id';
        addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
        await pumpApp(tester, width: width, database: db);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        expect(_titleText(tester), name);
        expect(tester.takeException(), isNull);
        await systemBack(tester);
        expect(_row(name), findsOneWidget, reason: 'the list, its segment');
      }, variant: bothPlatforms);
    }
  });

  group('unsaved changes', () {
    testWidgets('another row asks once; Keep editing keeps form and row', (
      tester,
    ) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      await typeInto(tester, 0, 'Half typed');
      await _tapRow(tester, _quiz);
      expect(find.text(_discard), findsNothing, reason: 'the same item');

      await _tapRow(tester, _other);
      expect(find.text(_discard), findsOneWidget);
      await tapDialogButton(tester, 'Keep editing');
      expect(find.text(_discard), findsNothing);
      expect(_titleText(tester), 'Half typed');
      expect(_marked(tester, _quiz), isTrue);
      expect(_marked(tester, _other), isFalse);

      await _tapRow(tester, _other);
      await tapDialogButton(tester, 'Discard');
      expect(find.text(_discard), findsNothing);
      expect(_titleText(tester), _other, reason: 'a fresh form');
      expect(_marked(tester, _other), isTrue);
    }, variant: bothPlatforms);

    for (final (name, leave, kept) in [
      (
        'the Subjects segment',
        (WidgetTester t) => tapSegment(t, 'Subjects'),
        'Select a subject',
      ),
      ('Close', _close, 'Select a task'),
      ('system Back', systemBack, 'Select a task'),
      (
        're-tapping the tab',
        (WidgetTester t) => goToTab(t, 'Tasks'),
        'Select a task',
      ),
    ]) {
      testWidgets('$name asks once', (tester) async {
        await _open(tester);
        await _tapRow(tester, _quiz);
        await typeInto(tester, 0, 'Half typed');
        await leave(tester);
        expect(find.text(_discard), findsOneWidget);
        await tapDialogButton(tester, 'Keep editing');
        expect(find.text(_discard), findsNothing);
        expect(_titleText(tester), 'Half typed');
        expect(_marked(tester, _quiz), isTrue);

        await leave(tester);
        await tapDialogButton(tester, 'Discard');
        expect(find.text(_discard), findsNothing);
        expect(find.text(kept), findsOneWidget);
        expect(_form, findsNothing);
      }, variant: bothPlatforms);
    }

    testWidgets('another tab keeps the form; a jump back to the root asks', (
      tester,
    ) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      await typeInto(tester, 0, 'Half typed');
      await goToTab(tester, 'Today');
      expect(find.text(_discard), findsNothing);
      final done = goToTabRoot(
        GoRouter.of(tester.element(find.byType(Navigator).first)),
        Routes.tasks,
      );
      await tester.pumpAndSettle();
      expect(find.text(_discard), findsOneWidget);
      await tapDialogButton(tester, 'Keep editing');
      await done;
      await goToTab(tester, 'Tasks');
      expect(_titleText(tester), 'Half typed');
    }, variant: bothPlatforms);

    testWidgets('Settings over the pane covers the tab and returns to it', (
      tester,
    ) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      await typeInto(tester, 0, 'Half typed');
      await tester.tap(
        isIos ? find.bySemanticsLabel('Settings') : find.byTooltip('Settings'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Planning defaults'), findsOneWidget);
      expect(_row(_quiz), findsNothing);
      await systemBack(tester);
      expect(_titleText(tester), 'Half typed');
      expect(_marked(tester, _quiz), isTrue);
    }, variant: bothPlatforms);
  });

  group('after the item changes', () {
    testWidgets('Save shuts the detail; complete keeps it open', (
      tester,
    ) async {
      final db = await _open(tester);
      await _tapRow(tester, _quiz);
      await tester.tap(find.byTooltip('Mark $_quiz complete'));
      await tester.pumpAndSettle();
      expect(_titleText(tester), _quiz);
      expect(_marked(tester, _quiz), isTrue);
      await typeInto(tester, 0, 'Renamed quiz');
      await tapSave(tester);
      expect(_empty, findsOneWidget);
      expect(find.text('Task saved'), findsOneWidget);
      expect(_row('Renamed quiz'), findsOneWidget);
      final row = await rowOf(
        tester,
        db,
        "SELECT completed_at FROM tasks WHERE title = 'Renamed quiz'",
      );
      expect(row!['completed_at'], isNotNull, reason: 'save keeps it done');
    }, variant: bothPlatforms);

    for (final dirty in [false, true]) {
      testWidgets('deleting the open task, unsaved $dirty, then Undo', (
        tester,
      ) async {
        await _open(tester);
        await _tapRow(tester, _quiz);
        if (dirty) await typeInto(tester, 0, 'Half typed');
        await rowAction(tester, name: _quiz, action: 'Delete');
        await tapDialogButton(tester, 'Delete');
        if (dirty) {
          await tapDialogButton(tester, 'Keep editing');
          expect(_titleText(tester), 'Half typed');
          expect(_row(_quiz), findsOneWidget, reason: 'not deleted');
          await rowAction(tester, name: _quiz, action: 'Delete');
          await tapDialogButton(tester, 'Delete');
          await tapDialogButton(tester, 'Discard');
        }
        expect(_form, findsNothing);
        expect(_row(_quiz), findsNothing);
        expect(find.text('Select a task'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(_row(_quiz), findsOneWidget);
        expect(_empty, findsOneWidget);
      }, variant: bothPlatforms);
    }

    testWidgets('deleting another task keeps the open one and its text', (
      tester,
    ) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      await typeInto(tester, 0, 'Half typed');
      await rowAction(tester, name: _other, action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      expect(find.text(_discard), findsNothing);
      expect(_titleText(tester), 'Half typed');
    }, variant: bothPlatforms);

    testWidgets('a task deleted elsewhere leaves the empty detail', (
      tester,
    ) async {
      final db = await _open(tester);
      final id = await _id(tester, db, _quiz);
      await _tapRow(tester, _quiz);
      await asyncDb(tester, () => taskRepo(db).delete(id));
      expect(find.text('Select a task'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      expect(_row(_quiz), findsNothing);
      expect(_path(tester), '/tasks', reason: 'no page left to go back from');
      // Not the stale form on a narrow window either.
      await _resize(tester, 700);
      expect(find.byType(EditableText), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a subject deleted elsewhere leaves the empty detail', (
      tester,
    ) async {
      final db = await _open(tester);
      await tapSegment(tester, 'Subjects');
      await _tapRow(tester, _subject);
      final id =
          (await rowOf(tester, db, 'SELECT id FROM subjects WHERE name = ?', [
                _subject,
              ]))!['id']!
              as String;
      await asyncDb(
        tester,
        () => SubjectRepository(
          db,
          clock: Clock.fixed(testNow),
        ).delete(id, tasks: SubjectTasksFate.keep),
      );
      expect(find.text('Select a subject'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('deleting the open subject empties the pane', (tester) async {
      await _open(tester);
      await tapSegment(tester, 'Subjects');
      await _tapRow(tester, _subject);
      expect(_marked(tester, _subject), isTrue);
      await rowAction(tester, name: _subject, action: 'Delete');
      if (isIos) {
        await tapSheetAction(tester, 'Keep its tasks without a subject');
      } else {
        await tapDialogButton(tester, 'Delete');
      }
      expect(find.byType(SubjectFormScreen), findsNothing);
      expect(find.text('Select a subject'), findsOneWidget);
      expect(_row(_subject), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(_row(_subject), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('one action, one bar, one page', () {
    testWidgets('an empty list is offered its action once', (tester) async {
      await _open(tester, seed: false);
      expect(find.text('Quick add'), findsNWidgets(isIos ? 1 : 2));
      expect(
        find.descendant(of: _empty, matching: find.byType(AppButton)),
        findsNothing,
      );
      await tapSegment(tester, 'Subjects');
      expect(
        find.descendant(of: _empty, matching: find.byType(AppButton)),
        findsNothing,
      );
      expect(find.widgetWithText(AppButton, 'Add subject'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the bar leaves the subject swatch clear and moves nothing', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      await tapSegment(tester, 'Subjects');
      final row = find.ancestor(
        of: _row(_subject),
        matching: find.byType(SelectableRow),
      );
      Finder swatch() =>
          find.descendant(of: row, matching: find.byType(SubjectSwatch));
      final before = tester.getRect(swatch());
      expect(
        tester.getSemantics(_row(_subject)),
        isSemantics(isSelected: false),
      );
      await _tapRow(tester, _subject);
      expect(tester.getRect(swatch()), before);
      expect(
        before.left - tester.getRect(row).left,
        greaterThanOrEqualTo(SelectableRow.barWidth),
      );
      expect(
        tester.getSemantics(_row(_subject)),
        isSemantics(isSelected: true, hasTapAction: true),
      );
      handle.dispose();
    }, variant: bothPlatforms);

    for (final answer in ['Keep editing', 'Discard']) {
      testWidgets('a row tap while Save writes, then $answer', (tester) async {
        final write = Completer<void>();
        final db = await testDatabase(tester, seed: true);
        await pumpApp(
          tester,
          width: 1024,
          height: 2400,
          database: db,
          overrides: [
            taskRepositoryProvider.overrideWithValue(_Slow(db, write.future)),
          ],
        );
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        await goToTab(tester, 'Tasks');
        await _tapRow(tester, _quiz);
        await typeInto(tester, 0, 'Renamed');
        await tester.tap(find.text('Save'));
        await tester.pump();
        await _tapRow(tester, _other);
        expect(find.text(_discard), findsOneWidget);
        write.complete();
        await tester.pumpAndSettle();
        expect(_form, findsNothing, reason: 'the saved form closed itself');
        expect(find.text(_discard), findsOneWidget, reason: 'not the dialog');
        await tapDialogButton(tester, answer);
        if (answer == 'Discard') {
          expect(_titleText(tester), _other);
          await typeInto(tester, 0, 'Edited later');
          await _tapRow(tester, 'Renamed');
          expect(find.text(_discard), findsOneWidget, reason: 'still asks');
        } else {
          expect(_empty, findsOneWidget);
          expect(_path(tester), '/tasks');
        }
        expect(_row('Renamed'), findsOneWidget);
      }, variant: bothPlatforms);
    }

    testWidgets('a save that ends on a hidden tab closes on return', (
      tester,
    ) async {
      final write = Completer<void>();
      final db = await testDatabase(tester, seed: true);
      await pumpApp(
        tester,
        width: 1024,
        height: 2400,
        database: db,
        overrides: [
          taskRepositoryProvider.overrideWithValue(_Slow(db, write.future)),
        ],
      );
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await goToTab(tester, 'Tasks');
      await _tapRow(tester, _quiz);
      await typeInto(tester, 0, 'Renamed');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await goToTab(tester, 'Today');
      write.complete();
      await tester.pumpAndSettle();
      expect(find.byType(TasksMasterDetail), findsNothing, reason: 'stays put');
      expect(tester.takeException(), isNull);
      await goToTab(tester, 'Tasks');
      expect(_empty, findsOneWidget);
      expect(_path(tester), '/tasks');
    }, variant: bothPlatforms);

    testWidgets('a task Today already read does not take the old form text', (
      tester,
    ) async {
      final db = await _open(tester);
      final id = await _id(tester, db, _other);
      await goToTab(tester, 'Today');
      unawaited(
        _router(
          tester,
          within: find.byType(TodayScreen),
        ).pushNamed(Routes.todayTaskEdit, pathParameters: {'id': id}),
      );
      await tester.pumpAndSettle();
      expect(_titleText(tester), _other);
      await goToTab(tester, 'Tasks');
      await _tapRow(tester, _quiz);
      await _tapRow(tester, _other);
      expect(_titleText(tester), _other);
    }, variant: bothPlatforms);

    testWidgets('switching subjects shows the other subject', (tester) async {
      await _open(tester);
      await tapSegment(tester, 'Subjects');
      await _tapRow(tester, _subject);
      await _tapRow(tester, 'Intro to Psychology');
      expect(_titleText(tester), 'Intro to Psychology');
    }, variant: bothPlatforms);

    testWidgets('opening another row ends a pending Undo', (tester) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      await rowAction(tester, name: 'Midterm exam', action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      expect(find.text('Undo'), findsOneWidget);
      await _tapRow(tester, _other);
      expect(find.text('Undo'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the timer and Settings transition over two panes', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await pumpToday(tester, h, width: 1024, height: 768);
      await goToTab(tester, 'Tasks');
      await _tapRow(tester, 'Essay');
      await tester.tap(barText('Essay'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull, reason: 'timer, frame $i');
      }
      await tester.binding.handlePopRoute();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull, reason: 'back, frame $i');
      }
    }, variant: bothPlatforms);
  });

  group('routes', () {
    testWidgets('a deep link to a task or subject works at every width', (
      tester,
    ) async {
      final db = await _open(tester);
      final id = await _id(tester, db, _quiz);
      final subject =
          (await rowOf(tester, db, 'SELECT id FROM subjects WHERE name = ?', [
                _subject,
              ]))!['id']!
              as String;
      for (final width in [390.0, 700.0, 1024.0]) {
        await _resize(tester, width);
        _router(tester).go('/tasks/task/$id');
        await tester.pumpAndSettle();
        expect(_titleText(tester), _quiz, reason: '$width');
        _router(tester).go('/tasks/subject/$subject');
        await tester.pumpAndSettle();
        expect(_titleText(tester), _subject, reason: '$width');
        if (width >= 840) expect(_marked(tester, _subject), isTrue);
        await systemBack(tester);
        expect(_row(_subject), findsOneWidget, reason: 'its segment');
        await tapSegment(tester, 'Tasks');
      }
    }, variant: bothPlatforms);

    testWidgets('Today still opens a task in its own tab', (tester) async {
      await _open(tester);
      await goToTab(tester, 'Today');
      await tester.ensureVisible(find.text(_quiz).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(_quiz).first);
      await tester.pumpAndSettle();
      expect(_titleText(tester), _quiz);
      expect(find.byType(TasksMasterDetail), findsNothing);
      expect(
        isIos
            ? find.byType(CupertinoNavigationBarBackButton)
            : find.byType(BackButton),
        findsOneWidget,
      );
    }, variant: bothPlatforms);
  });

  group('gestures and quick add', () {
    testWidgets('the iOS edge swipe leaves the pushed form, asking if edited', (
      tester,
    ) async {
      await _open(tester, width: 390);
      Future<void> swipe() async {
        await tester.dragFrom(const Offset(5, 400), const Offset(350, 0));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text(_quiz));
      await tester.pumpAndSettle();
      await swipe();
      expect(_form, findsNothing);

      await tester.tap(find.text(_quiz));
      await tester.pumpAndSettle();
      await typeInto(tester, 0, 'Half typed');
      await swipe();
      expect(find.text(_discard), findsOneWidget);
      await tapDialogButton(tester, 'Keep editing');
      expect(_titleText(tester), 'Half typed');
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('More options over an edited form asks, and keeps the sheet', (
      tester,
    ) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      await typeInto(tester, 0, 'Half typed');
      await openQuickAdd(tester);
      await tester.enterText(find.byType(EditableText).last, 'Lab report');
      await tester.ensureVisible(find.text('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More options'));
      await tester.pumpAndSettle();
      expect(find.text(_discard), findsOneWidget);
      await tapDialogButton(tester, 'Keep editing');
      expect(find.text('Save and add another'), findsOneWidget);
      expect(find.text('Lab report'), findsOneWidget, reason: 'draft kept');
      await tester.tap(find.text('More options'));
      await tester.pumpAndSettle();
      await tapDialogButton(tester, 'Discard');
      expect(find.text('New task'), findsOneWidget);
      expect(_titleText(tester), 'Lab report');
      await _tapRow(tester, _quiz);
      await tapDialogButton(tester, 'Discard');
      expect(_titleText(tester), _quiz, reason: 'discarded means gone');
    }, variant: bothPlatforms);

    testWidgets('a new task replaces the open one, so deleting it is safe', (
      tester,
    ) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      await openNewTaskForm(tester);
      await typeInto(tester, 0, 'Second draft');
      await rowAction(tester, name: _quiz, action: 'Delete');
      await tapDialogButton(tester, 'Delete');
      expect(_titleText(tester), 'Second draft');
      expect(_path(tester), '/tasks/task/new');
      await systemBack(tester);
      await tapDialogButton(tester, 'Discard');
      expect(_empty, findsOneWidget);
      expect(_path(tester), '/tasks');
    }, variant: bothPlatforms);

    testWidgets('a second More options starts from the new draft', (
      tester,
    ) async {
      await _open(tester);
      for (final title in ['First', 'Second']) {
        await openQuickAdd(tester);
        await tester.enterText(find.byType(EditableText).last, title);
        await tester.ensureVisible(find.text('More options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('More options'));
        await tester.pumpAndSettle();
        // The first draft is itself unsaved work.
        if (title == 'Second') await tapDialogButton(tester, 'Discard');
        expect(_titleText(tester), title);
      }
    }, variant: bothPlatforms);

    testWidgets('Task added and Schedule show after a rotation mid sheet', (
      tester,
    ) async {
      await _open(tester, width: 1194, height: 834);
      await tester.tap(
        find.descendant(of: _empty, matching: find.text('Quick add')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'Lab report');
      await tester.tap(find.text('Today').last);
      await tester.pumpAndSettle();
      await _resize(tester, 834, 1194);
      await tapSave(tester);
      expect(find.text('Task added.'), findsOneWidget);
      expect(find.text('Schedule'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    testWidgets('quick add More options from Today on a wide window', (
      tester,
    ) async {
      await _open(tester);
      await goToTab(tester, 'Today');
      if (isIos) {
        await goToTab(tester, 'Plan');
        await tapAdd(tester, 'Quick add');
      } else {
        await tester.tap(find.text('Quick add').first);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More options'));
      await tester.pumpAndSettle();
      expect(find.text('New task'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await systemBack(tester);
      expect(find.text('New task'), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    testWidgets('More options over Settings on the Tasks tab', (tester) async {
      await _open(tester);
      await tester.tap(
        isIos ? find.bySemanticsLabel('Settings') : find.byTooltip('Settings'),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationDrawer),
          matching: find.text('Quick add'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More options'));
      await tester.pumpAndSettle();
      expect(find.text('New task'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await systemBack(tester);
      expect(find.text('Planning defaults'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('lists and sizes', () {
    testWidgets('no task and one task', (tester) async {
      final db = await _open(tester, seed: false);
      expect(find.text('Nothing due yet'), findsOneWidget);
      expect(find.text('Select a task'), findsOneWidget);
      await asyncDb(
        tester,
        () => db.customInsert(
          'INSERT INTO tasks (id, title, type, deadline_date, '
          'deadline_minute, estimated_minutes, priority, status, created_at, '
          "updated_at) SELECT 't1', 'Only one', 'assignment', '2026-10-20', "
          "1439, 60, 'medium', 'incomplete', 1, 1",
          updates: {db.tasks},
        ),
      );
      await _tapRow(tester, 'Only one');
      expect(_titleText(tester), 'Only one');
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    testWidgets('200 tasks stay lazy and the open row can scroll away', (
      tester,
    ) async {
      final db = await _open(tester, height: 768, seed: false);
      await asyncDb(tester, () async {
        final repo = taskRepo(db);
        await db.transaction(() async {
          for (var i = 100; i < 300; i++) {
            await db.customInsert(
              'INSERT INTO tasks (id, title, type, deadline_date, '
              'deadline_minute, estimated_minutes, priority, status, '
              "created_at, updated_at) VALUES ('t$i', 'Task $i', "
              "'assignment', '2026-10-20', 1439, 60, 'medium', 'incomplete', "
              '$i, $i)',
              updates: {db.tasks},
            );
          }
        });
        return repo;
      });
      expect(_list.evaluate().length, lessThan(40));
      final first = tester.widget<TaskTile>(_list.first).item.task.title;
      await _tapRow(tester, first);
      final scroll = find
          .ancestor(of: _row(first), matching: find.byType(Scrollable))
          .first;
      await tester.drag(scroll, const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(_row(first), findsNothing);
      expect(_titleText(tester), first, reason: 'still open');
      await _resize(tester, 700, 768);
      expect(_titleText(tester), first);
      await _resize(tester, 1024, 768);
      expect(_row(first), findsNothing, reason: 'the list kept its place');
      expect(_list.evaluate().length, lessThan(40));
    }, variant: bothPlatforms);

    for (final scale in [1.0, 2.0, 3.0]) {
      for (final (w, h) in [
        (320.0, 700.0),
        (390.0, 844.0),
        (700.0, 900.0),
        (839.0, 768.0),
        (840.0, 768.0),
        (1024.0, 768.0),
        (1366.0, 1024.0),
        (852.0, 393.0),
      ]) {
        testWidgets('$w x $h at text $scale: no overflow, all reachable', (
          tester,
        ) async {
          // Two overflows at large text predate this layout and show on
          // every tab: the iOS tab bar, and a 56 dp tile of the Android
          // drawer (336 dp wide at its widest). Every other one still fails.
          final report = FlutterError.onError!;
          FlutterError.onError = (details) {
            final text = details.toString();
            if (isIos
                ? text.contains('CupertinoTabBar')
                : text.contains('w<=336.0, 0.0<=h<=56.0')) {
              return;
            }
            report(details);
          };
          try {
            final db = await _open(tester, width: w, height: h, scale: scale);
            expect(tester.takeException(), isNull, reason: 'list');
            _router(tester).go('/tasks/task/${await _id(tester, db, _quiz)}');
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: 'form');
            expect(find.text('Save').hitTestable(), findsOneWidget);
            final last = find.text('Add milestone');
            await tester.scrollUntilVisible(
              last,
              150,
              scrollable: find
                  .descendant(of: _form, matching: find.byType(Scrollable))
                  .first,
              maxScrolls: 200,
            );
            await tester.ensureVisible(last);
            await tester.pumpAndSettle();
            expect(last.hitTestable(), findsOneWidget);
            expect(tester.takeException(), isNull, reason: 'scrolled');

            final subject = (await rowOf(
              tester,
              db,
              'SELECT id FROM subjects WHERE name = ?',
              [_subject],
            ))!['id'];
            _router(tester).go('/tasks/subject/$subject');
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: 'subject');
            expect(find.text('Save').hitTestable(), findsOneWidget);
            final color = find.bySemanticsLabel(AppPalette.subjectNames.last);
            await tester.ensureVisible(color);
            await tester.pumpAndSettle();
            expect(color.hitTestable(), findsOneWidget);
            expect(tester.takeException(), isNull, reason: 'subject scrolled');
          } finally {
            FlutterError.onError = report;
          }
        }, variant: bothPlatforms);
      }
    }

    testWidgets('Tab walks each pane whole, in both directions', (
      tester,
    ) async {
      await _open(tester);
      await _tapRow(tester, _quiz);
      String? where() {
        final at = FocusManager.instance.primaryFocus?.context;
        if (at == null) return null;
        if (at.findAncestorWidgetOfExactType<TaskFormScreen>() != null) {
          return 'form';
        }
        return at.findAncestorWidgetOfExactType<TasksScreen>() != null
            ? 'list'
            : null;
      }

      for (final back in [false, true]) {
        final seen = <String>[];
        for (var i = 0; i < 150; i++) {
          if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          final pane = where();
          if (pane != null) seen.add(pane);
        }
        expect(seen.toSet(), {'form', 'list'}, reason: 'back $back');
        // A run cut short at either end of the walk is not measured.
        final runs = <(String, int)>[];
        for (final pane in seen) {
          if (runs.isNotEmpty && runs.last.$1 == pane) {
            runs.last = (pane, runs.last.$2 + 1);
          } else {
            runs.add((pane, 1));
          }
        }
        final whole = runs.sublist(1, runs.length - 1);
        for (final pane in ['form', 'list']) {
          final lengths = whole.where((r) => r.$1 == pane).map((r) => r.$2);
          expect(
            lengths.toSet().length,
            lessThanOrEqualTo(1),
            reason: '$pane, back $back: $runs',
          );
        }
      }
    }, variant: bothPlatforms);

    testWidgets('a screen reader reads the list pane, then the detail', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, height: 900);
      await _tapRow(tester, _quiz);
      final panes = [
        for (final node in tester.semantics.simulatedAccessibilityTraversal())
          if (node.label.startsWith('Due ') || node.label.contains('\nDue '))
            'list'
          else if (node.label == 'Title' || node.label == 'Priority')
            'form',
      ];
      expect(panes, contains('form'));
      expect(panes, contains('list'));
      expect(panes, [...panes]..sort((a, b) => b.compareTo(a)));
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('with a running session the bar sits under both panes', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await pumpToday(tester, h, width: 1024, height: 768);
      await goToTab(tester, 'Tasks');
      await _tapRow(tester, 'Essay');
      expect(_form, findsOneWidget);
      expect(miniBar, findsOneWidget);
      final bar = tester.getRect(miniBar);
      for (final pane in ['list pane', 'detail pane']) {
        expect(
          tester.getRect(find.byKey(ValueKey(pane))).bottom,
          lessThanOrEqualTo(bar.top),
          reason: pane,
        );
      }
      expect(tester.takeException(), isNull);

      // The timer covers both panes and Back returns to the open form.
      await typeInto(tester, 0, 'Half typed');
      Future<void> frames() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
      }

      await tester.tap(barText('Essay'));
      await frames();
      expect(find.byType(SessionTimerScreen), findsOneWidget);
      expect(_row('Essay'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await frames();
      expect(_titleText(tester), 'Half typed');
    }, variant: bothPlatforms);
  });
}

/// A repository whose update waits for [_gate], so Save is still writing.
class _Slow extends TaskRepository {
  _Slow(super.db, this._gate) : super(clock: Clock.fixed(testNow));

  final Future<void> _gate;

  @override
  Future<Task> update(String id, TaskInput input) async {
    await _gate;
    return super.update(id, input);
  }
}
