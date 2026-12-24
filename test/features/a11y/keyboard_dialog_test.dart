import 'dart:ui' show Tristate;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/widgets/adaptive_dialogs.dart';
import 'package:semester_os/features/sessions/presentation/session_sheets.dart';

import '../../support/a11y_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Dialogs and action sheets by keyboard alone: every action is reached and
/// shows it, Enter and Space use it, Escape only ever cancels, and the focus
/// stays inside until the dialog closes, then returns to the page.
const _pending = 'pending';
final _page = FocusNode(debugLabel: 'opener');

/// A page whose focused button opens [open]; the result lands in the list.
Future<List<Object?>> _host(
  WidgetTester tester,
  Future<Object?> Function(BuildContext) open,
) async {
  final result = <Object?>[_pending];
  // The walk compares pixels at a ratio of 1.
  setWindowSize(tester, 800, 600);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light, platform: defaultTargetPlatform),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            focusNode: _page,
            onPressed: () async => result[0] = await open(context),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  _page.requestFocus();
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  return result;
}

String _here() {
  final node = FocusManager.instance.primaryFocus!;
  // A text field's stop has no words of its own.
  return node.context!.findAncestorWidgetOfExactType<EditableText>() != null
      ? 'the field'
      : describeFocus(node);
}

/// Tabs until the focus is on [words].
Future<void> _reach(WidgetTester tester, String words) async {
  for (var i = 0; i < 10; i++) {
    await tab(tester);
    if (_here().contains(words)) return;
  }
  fail('$words not reached by Tab');
}

/// Both directions: every stop looks focused, is one of [stops], and all of
/// them come up, so the focus never leaves the dialog.
Future<void> _walk(WidgetTester tester, List<String> stops) async {
  for (final back in [false, true]) {
    final (_, problems) = await keyboardWalk(tester, back: back);
    expect(problems, isEmpty, reason: 'back $back');
    final seen = <String>{};
    for (var i = 0; i < stops.length * 3; i++) {
      await tab(tester, back: back);
      final at = _here();
      final on = stops.where(at.contains);
      expect(on, isNotEmpty, reason: 'back $back: outside the dialog, at $at');
      seen.add(on.first);
    }
    expect(seen, stops.toSet(), reason: 'back $back');
  }
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  final cases =
      <
        ({
          String name,
          Future<Object?> Function(BuildContext) open,
          List<String> stops,
          Object? cancelled,
          Map<String, Object?> picks,
        })
      >[
        (
          name: 'a destructive confirm',
          open: (c) =>
              showConfirmDialog(c, title: 'Delete it?', confirmLabel: 'Delete'),
          stops: ['Cancel', 'Delete'],
          cancelled: false,
          picks: {'Cancel': false, 'Delete': true},
        ),
        (
          name: 'a notice',
          open: (c) async {
            await showNoticeDialog(c, message: 'Finish it first.');
            return 'closed';
          },
          stops: ['OK'],
          cancelled: 'closed',
          picks: {'OK': 'closed'},
        ),
        (
          name: 'the long session question',
          open: (c) => showLongSessionDialog(
            c,
            taskTitle: 'Essay',
            openFor: '3 h',
            prefillMinutes: 50,
          ),
          stops: ['Keep studying', 'Save', 'the field'],
          cancelled: null,
          picks: {'Keep studying': null, 'Save': 50},
        ),
        (
          name: 'an action sheet',
          open: (c) => showActionList<int?>(
            c,
            message: 'Already studying.',
            actions: const [
              AdaptiveAction(label: 'Pause and switch', value: 1),
              AdaptiveAction(label: 'Finish and switch', value: 2),
              // Android's own sheet takes Cancel as a row.
              AdaptiveAction(label: 'Cancel', value: null),
            ],
          ),
          stops: ['Pause and switch', 'Finish and switch', 'Cancel'],
          cancelled: null,
          picks: {'Pause and switch': 1, 'Finish and switch': 2},
        ),
      ];

  for (final c in cases) {
    testWidgets('${c.name}: Tab stays inside and shows where it is', (
      tester,
    ) async {
      await _host(tester, c.open);
      // The iOS sheet adds its own Cancel under the Cancel row given here.
      await _walk(tester, c.stops);
    }, variant: bothPlatforms);

    testWidgets('${c.name}: Escape cancels, also from inside', (tester) async {
      for (final tabs in [0, 1, 2]) {
        final result = await _host(tester, c.open);
        for (var i = 0; i < tabs; i++) {
          await tab(tester);
        }
        await _press(tester, LogicalKeyboardKey.escape);
        expect(result.single, c.cancelled, reason: '$tabs tabs in');
        expect(FocusManager.instance.primaryFocus, _page, reason: '$tabs');
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: bothPlatforms);

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets('${c.name}: ${key.debugName} uses the focused action', (
        tester,
      ) async {
        for (final MapEntry(key: label, :value) in c.picks.entries) {
          final result = await _host(tester, c.open);
          await _reach(tester, label);
          await _press(tester, key);
          expect(result.single, value, reason: label);
          expect(FocusManager.instance.primaryFocus, _page, reason: label);
          await tester.pumpWidget(const SizedBox());
        }
      }, variant: bothPlatforms);
    }
  }

  testWidgets('an iOS alert action is one node, a button', (tester) async {
    final handle = tester.ensureSemantics();
    await _host(
      tester,
      (c) => showConfirmDialog(c, title: 'Delete it?', confirmLabel: 'Delete'),
    );
    await _reach(tester, 'Delete');
    expect(spokenNodes(tester).where((n) => n == 'Delete'), hasLength(1));
    expect(
      tester.getSemantics(find.text('Delete')),
      isSemantics(label: 'Delete', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the node that holds an alert\'s focus is not spoken', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _host(
      tester,
      (context) => showConfirmDialog(
        context,
        title: 'Delete it?',
        confirmLabel: 'Delete',
      ),
    );
    final holder = tester.widget<Focus>(
      find
          .descendant(
            of: find.byType(AdaptiveAlert),
            matching: find.byType(Focus),
          )
          .first,
    );
    expect(holder.includeSemantics, isFalse);
    // And nothing nameless can take screen reader focus in the alert.
    final nameless = <SemanticsNode>[];
    bool visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.flagsCollection.isFocused != Tristate.none &&
          data.label.isEmpty) {
        nameless.add(node);
      }
      node.visitChildren(visit);
      return true;
    }

    visit(
      tester
          .binding
          .renderViews
          .single
          .owner!
          .semanticsOwner!
          .rootSemanticsNode!,
    );
    expect(nameless, isEmpty);
    handle.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Enter in an alert: the default, unless something else has the '
      'focus', (tester) async {
    Future<List<Object?>> open(Widget? field) => _host(
      tester,
      (context) => showCupertinoDialog<String>(
        context: context,
        builder: (context) => AdaptiveAlert(
          content: field,
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(context).pop('other'),
              child: const Text('Other'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(context).pop('default'),
              child: const Text('Default'),
            ),
          ],
        ),
      ),
    );
    Future<void> enter([
      LogicalKeyboardKey key = LogicalKeyboardKey.enter,
    ]) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    var result = await open(null);
    await enter();
    expect(result.single, 'default');

    result = await open(null);
    await enter(LogicalKeyboardKey.numpadEnter);
    expect(result.single, 'default');

    result = await open(null);
    await _reach(tester, 'Other');
    await enter();
    expect(result.single, 'other', reason: 'the focused action wins');

    result = await open(const CupertinoTextField());
    await tester.tap(find.byType(CupertinoTextField));
    await tester.pumpAndSettle();
    await enter();
    expect(result.single, _pending, reason: 'the field keeps the key');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  for (final scale in [1.0, 1.39, 1.41, 3.0]) {
    testWidgets('text $scale: alert actions are buttons a screen reader can '
        'use', (tester) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final (label, answer) in [('Cancel', false), ('Delete', true)]) {
        final result = await _host(
          tester,
          (context) => showConfirmDialog(
            context,
            title: 'Delete it?',
            confirmLabel: 'Delete',
            destructive: true,
          ),
        );
        final node = find.semantics.byLabel(label);
        expect(
          node,
          isSemantics(label: label, isButton: true, hasTapAction: true),
        );
        expect(spokenNodes(tester).where((n) => n == label), hasLength(1));
        tester.semantics.tap(node);
        await tester.pumpAndSettle();
        expect(result.single, answer, reason: label);
      }
      semantics.dispose();
    }, variant: bothPlatforms);
  }
}
