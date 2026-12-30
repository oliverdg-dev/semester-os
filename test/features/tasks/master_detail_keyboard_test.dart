import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../../support/a11y_ui.dart';

import '../../support/plan_harness.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Tab and Shift+Tab on an expanded window go round the list, the pane and the
/// drawer or tab bar, with nothing selected, a form open and after a resize.
void main() {
  Future<void> open(
    WidgetTester tester, {
    required double width,
    bool filled = false,
    bool subjects = false,
  }) async {
    final h = PlanHarness();
    if (filled) {
      await tester.runAsync(() async {
        await h.addTask('Essay');
        await h.subjects.create(
          const SubjectInput(name: 'Biology', colorIndex: 0),
        );
      });
    }
    await pumpApp(tester, width: width, database: h.db);
    // Unmounted before the database closes, or a failure hangs the run.
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await goToTab(tester, 'Tasks');
    if (subjects) {
      await tester.tap(find.text('Subjects'));
      await tester.pumpAndSettle();
    }
  }

  /// Which part of the window the focus is in.
  String area() {
    final node = FocusManager.instance.primaryFocus!;
    if (node is FocusScopeNode) return 'nothing';
    final context = node.context!;
    bool under<T extends Widget>() =>
        context.findAncestorWidgetOfExactType<T>() != null;
    if (under<NavigationDrawer>() || under<CupertinoTabBar>()) {
      return 'navigation';
    }
    // The list pane ends at its divider.
    final divider = find.byKey(const ValueKey('divider')).evaluate().single;
    final edge = (divider.renderObject! as RenderBox).localToGlobal(
      Offset.zero,
    );
    return node.rect.center.dx < edge.dx ? 'list' : 'pane';
  }

  /// The areas of more than a full cycle: the first few stops after a page
  /// closes can repeat before the round settles.
  Future<Set<String>> cycle(WidgetTester tester, {required bool back}) async {
    final (stops, problems) = await keyboardWalk(tester, back: back);
    expect(problems, isEmpty, reason: 'back $back');
    expect(stops, greaterThan(3), reason: 'back $back');
    final areas = <String>{};
    for (var i = 0; i < 40; i++) {
      await tab(tester, back: back);
      areas.add(area());
    }
    return areas;
  }

  Future<void> expectCycles(
    WidgetTester tester, {
    required bool paneStops,
  }) async {
    for (final back in [false, true]) {
      final areas = await cycle(tester, back: back);
      expect(
        areas,
        containsAll(['list', 'navigation', if (paneStops) 'pane']),
        reason: 'back $back',
      );
      expect(areas, isNot(contains('nothing')), reason: 'back $back');
    }
  }

  /// Tabs until the focus is on the shell's quick add.
  Future<void> reachQuickAdd(WidgetTester tester, {bool back = false}) async {
    for (var i = 0; i < 40; i++) {
      await tab(tester, back: back);
      final context = FocusManager.instance.primaryFocus?.context;
      if (context?.findAncestorWidgetOfExactType<FloatingActionButton>() !=
              null &&
          context?.findAncestorWidgetOfExactType<NavigationDrawer>() != null) {
        return;
      }
    }
    fail('the drawer\'s "Quick add" was never reached');
  }

  for (final width in [840.0, 1280.0]) {
    for (final subjects in [false, true]) {
      for (final filled in [false, true]) {
        testWidgets('a full cycle both ways at $width, '
            '${filled ? 'filled' : 'empty'} '
            '${subjects ? 'Subjects' : 'Tasks'}', (tester) async {
          await open(tester, width: width, filled: filled, subjects: subjects);
          // Both lists hold something or nothing, and so does the pane.
          await expectCycles(tester, paneStops: filled);
          if (!isIos) {
            await reachQuickAdd(tester);
            await reachQuickAdd(tester, back: true);
          }
        }, variant: bothPlatforms);
      }
    }

    testWidgets('a form open and closed again at $width', (tester) async {
      await open(tester, width: width, filled: true);
      await tester.tap(find.text('Essay'));
      await tester.pumpAndSettle();
      // With a form open Tab goes round all three too.
      final seen = <String>{};
      for (var i = 0; i < 60; i++) {
        await tab(tester);
        seen.add(area());
      }
      expect(seen, containsAll(['list', 'navigation', 'pane']));
      await tester.tap(
        isIos ? find.bySemanticsLabel('Close') : find.byType(CloseButton),
      );
      await tester.pumpAndSettle();
      await expectCycles(tester, paneStops: true);
    }, variant: bothPlatforms);

    testWidgets('a form closed over an empty list at $width', (tester) async {
      await open(tester, width: width, subjects: true);
      await tester.tap(
        isIos
            ? find.bySemanticsLabel('Add subject').first
            : find.byTooltip('Add subject'),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        isIos ? find.bySemanticsLabel('Close') : find.byType(CloseButton),
      );
      await tester.pumpAndSettle();
      await expectCycles(tester, paneStops: false);
    }, variant: bothPlatforms);
  }

  for (final filled in [false, true]) {
    testWidgets('839 to 840 and back, ${filled ? 'filled' : 'empty'}', (
      tester,
    ) async {
      await open(tester, width: 839, filled: filled);
      // Onto the list's segment control.
      for (var i = 0; i < 20; i++) {
        await tab(tester);
        final context = FocusManager.instance.primaryFocus?.context;
        final node = FocusManager.instance.primaryFocus;
        if (node is! FocusScopeNode &&
            context != null &&
            node!.rect.top < 200 &&
            node.rect.width > 100) {
          break;
        }
      }
      final held = FocusManager.instance.primaryFocus;
      expect(held, isNot(isA<FocusScopeNode>()));
      setWindowSize(tester, 840, 900);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, held, reason: 'kept');
      await expectCycles(tester, paneStops: filled);
      setWindowSize(tester, 839, 900);
      await tester.pumpAndSettle();
      final (stops, problems) = await keyboardWalk(tester);
      expect(problems, isEmpty);
      expect(stops, greaterThan(3));
      setWindowSize(tester, 840, 900);
      await tester.pumpAndSettle();
      await expectCycles(tester, paneStops: filled);
    }, variant: bothPlatforms);
  }

  Future<void> tabTo(WidgetTester tester, String where) async {
    for (var i = 0; i < 40; i++) {
      await tab(tester);
      if (area() == where) return;
    }
    fail('never reached the $where');
  }

  testWidgets('a resize with the focus on the pane\'s button', (tester) async {
    await open(tester, width: 840, filled: true);
    await tabTo(tester, 'pane');
    for (final width in [839.0, 840.0]) {
      setWindowSize(tester, width, 900);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await expectCycles(tester, paneStops: true);
  }, variant: bothPlatforms);

  testWidgets('a resize with the focus in the form keeps it there', (
    tester,
  ) async {
    await open(tester, width: 840, filled: true);
    await tester.tap(find.text('Essay'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(EditableText).first);
    await tester.pumpAndSettle();
    final held = FocusManager.instance.primaryFocus;
    for (final width in [839.0, 840.0]) {
      setWindowSize(tester, width, 900);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, held, reason: '$width');
    }
  }, variant: bothPlatforms);

  testWidgets('the last task deleted with the focus in the pane', (
    tester,
  ) async {
    final h = PlanHarness();
    final task = (await tester.runAsync(() => h.addTask('Essay')))!;
    await pumpApp(tester, width: 840, database: h.db);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await goToTab(tester, 'Tasks');
    await tabTo(tester, 'pane');
    await tester.runAsync(() => h.tasks.delete(task.id));
    await tester.pumpAndSettle();
    await expectCycles(tester, paneStops: false);
  }, variant: bothPlatforms);
}
