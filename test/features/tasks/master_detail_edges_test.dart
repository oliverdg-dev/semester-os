import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';
import 'package:semester_os/features/tasks/presentation/tasks_screen.dart';

import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Master-detail edges: what a resize may not break with something open over
/// the tab (RESPONSIVE_DESIGN §3).
const _quiz = 'Memory quiz';

Future<void> _open(
  WidgetTester tester, {
  required double width,
  double height = 900,
}) async {
  final db = await testDatabase(tester, seed: true);
  await pumpApp(tester, width: width, height: height, database: db);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await goToTab(tester, 'Tasks');
}

Future<void> _resize(WidgetTester tester, double width, [double height = 900]) {
  tester.view.physicalSize = Size(width, height);
  return tester.pumpAndSettle();
}

Future<void> _openRow(WidgetTester tester) async {
  await tester.ensureVisible(find.text(_quiz).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(_quiz).first);
  await tester.pumpAndSettle();
}

Finder get _listPane => find.byKey(const ValueKey('list pane'));

void main() {
  group('a form covered by Settings while the window widens', () {
    for (final (from, to) in [(390.0, 1024.0), (320.0, 840.0)]) {
      testWidgets('$from to $to lays nothing out negative', (tester) async {
        await _open(tester, width: from);
        await _openRow(tester);
        await _openSettingsFromForm(tester, of: find.byType(TaskFormScreen));
        await _resize(tester, to);
        expect(tester.takeException(), isNull);
        await systemBack(tester);
        expect(find.byType(TaskFormScreen), findsOneWidget);
        expect(_listPane, findsOneWidget);
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }
  });

  group('a jump with something open, both ways and from narrow', () {
    final opens = <String, (Future<void> Function(WidgetTester), String)>{
      'the delete question': (
        (t) async {
          await rowAction(t, name: _quiz, action: 'Delete');
        },
        'Delete $_quiz?',
      ),
      'the row menu': (
        (t) async {
          await t.tap(find.byTooltip('More actions for $_quiz'));
          await t.pumpAndSettle();
        },
        'Mark complete',
      ),
      'quick add': (openQuickAdd, 'Save and add another'),
    };
    for (final MapEntry(:key, :value) in opens.entries) {
      for (final from in [390.0, 1024.0]) {
        testWidgets('$key, starting at $from', (tester) async {
          await _open(tester, width: from);
          await value.$1(tester);
          for (final w in [1414.0 - from, from, 1414.0 - from]) {
            await _resize(tester, w);
            expect(tester.takeException(), isNull, reason: '$w');
            expect(find.text(value.$2), findsOneWidget, reason: '$w');
          }
        }, variant: bothPlatforms);
      }
    }

    testWidgets('a picker over the pushed form, widened', (tester) async {
      await _open(tester, width: 390);
      await _openRow(tester);
      final field = find.widgetWithText(PickerField, 'Type');
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      for (final w in [1024.0, 390.0, 1024.0]) {
        await _resize(tester, w);
        expect(tester.takeException(), isNull, reason: '$w');
        expect(find.text('Project'), findsOneWidget, reason: '$w');
      }
    }, variant: bothPlatforms);

    testWidgets('a text size change that leaves room for one pane only', (
      tester,
    ) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(tester, width: 850);
      await _openRow(tester);
      await rowAction(tester, name: _quiz, action: 'Delete');
      for (final scale in [3.0, 1.0, 3.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$scale');
        // The drawer widens with the text, the iOS tab bar does not.
        expect(_listPane, scale > 2 && !isIos ? findsNothing : findsOneWidget);
      }
    }, variant: bothPlatforms);
  });

  testWidgets('covered by Settings: narrower, then wider at large text, then '
      'the text back', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(tester, width: 840);
    await _openRow(tester);
    await _openSettingsFromForm(tester, of: find.byType(TaskFormScreen));
    await _resize(tester, 839);
    tester.platformDispatcher.textScaleFactorTestValue = 3.0;
    await _resize(tester, 840);
    tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await systemBack(tester);
    expect(find.byType(TaskFormScreen), findsOneWidget);
    expect(_listPane, findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets('Android 840x768 with a 48 dp left inset keeps one pane', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(left: 48);
    tester.view.viewPadding = const FakeViewPadding(left: 48);
    await _open(tester, width: 840, height: 768);
    // 840 - 240 drawer - 48 - 1 leaves 551, under 360 + 1 + 200.
    expect(_listPane, findsNothing);
    await _resize(tester, 850, 768);
    expect(_listPane, findsOneWidget, reason: '561 is just enough');
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Tab order is two runs: the list, then the form', (tester) async {
    await _open(tester, width: 1024, height: 2400);
    await _openRow(tester);
    String where() {
      final at = FocusManager.instance.primaryFocus?.context;
      if (at?.findAncestorWidgetOfExactType<TaskFormScreen>() != null) {
        return 'form';
      }
      return at?.findAncestorWidgetOfExactType<TasksScreen>() != null
          ? 'list'
          : 'shell';
    }

    for (final back in [false, true]) {
      final runs = <String>[];
      final seen = <FocusNode>{};
      for (var i = 0; i < 150; i++) {
        if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        // One lap: stop at the first stop seen twice.
        if (!seen.add(FocusManager.instance.primaryFocus!)) break;
        if (runs.isEmpty || runs.last != where()) runs.add(where());
      }
      final panes = [
        for (final r in runs)
          if (r != 'shell') r,
      ];
      // A lap may start inside a pane, which then shows at both ends.
      if (panes.length > 1 && panes.first == panes.last) panes.removeLast();
      expect(panes..sort(), ['form', 'list'], reason: 'back $back: $runs');
    }
  }, variant: bothPlatforms);
}

Future<void> _openSettingsFromForm(
  WidgetTester tester, {
  required Finder of,
}) async {
  // The pushed form has no Settings button: go there the way the app does.
  final context = tester.element(of);
  unawaited(context.pushNamed(Routes.settingsHere(context)));
  await tester.pumpAndSettle();
}
