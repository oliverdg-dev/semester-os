import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/widgets/adaptive_dialogs.dart';
import 'package:semester_os/features/tasks/presentation/quick_add_sheet.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';

import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Long runs of window widths and text sizes, one after another, over an open
/// form with unsaved text, alone or covered (RESPONSIVE_DESIGN §3). A single
/// resize does not show what the second or third one does.
const _typed = 'Unsaved title';

/// Fixed steps (the three that once broke, then both edges of the two-pane
/// widths), followed by the same pseudo-random walk on every run.
List<(double, double)> _steps(int seed) {
  const widths = [320.0, 390.0, 700.0, 839.0, 840.0, 1024.0];
  const scales = [1.0, 1.5, 3.0];
  final random = Random(seed);
  var (width, scale) = (840.0, 1.0);
  return [
    (839, 1.0),
    (840, 3.0),
    (840, 1.0),
    (1024, 3.0),
    (320, 3.0),
    (1024, 1.0),
    (390, 1.0),
    (1024, 3.0),
    (840, 1.5),
    (839, 3.0),
    (700, 1.0),
    (840, 1.0),
    for (var i = 0; i < 24; i++)
      (
        // Half the steps change one thing, as a rotation or a setting does.
        width = random.nextBool()
            ? widths[random.nextInt(widths.length)]
            : width,
        scale = random.nextBool()
            ? scales[random.nextInt(scales.length)]
            : scale,
      ),
  ];
}

typedef _Cover = ({
  Future<void> Function(WidgetTester, BuildContext) open,
  Future<void> Function(WidgetTester) close,
});

Future<void> _back(WidgetTester tester) async {
  await systemBack(tester);
  await tester.pumpAndSettle();
}

final _covers = <String, _Cover>{
  'nothing': (open: (t, c) async {}, close: (t) async {}),
  'Settings': (
    open: (t, c) async => unawaited(c.pushNamed(Routes.settingsHere(c))),
    close: _back,
  ),
  'the timer': (
    open: (t, c) async => unawaited(c.pushNamed(Routes.timerHere(c))),
    close: _back,
  ),
  'quick add': (open: (t, c) async => unawaited(showQuickAdd(c)), close: _back),
  'a confirm dialog': (
    open: (t, c) async =>
        unawaited(showConfirmDialog(c, title: 'Sure?', confirmLabel: 'Delete')),
    close: (t) => tapDialogButton(t, 'Cancel'),
  ),
  'another tab': (
    open: (t, c) => goToTab(t, 'Today'),
    close: (t) => goToTab(t, 'Tasks'),
  ),
};

Finder get _title => find
    .descendant(
      of: find.byType(TaskFormScreen, skipOffstage: false),
      matching: find.byType(EditableText, skipOffstage: false),
      skipOffstage: false,
    )
    .first;

void main() {
  for (final MapEntry(key: name, value: cover) in _covers.entries) {
    for (final (seed, start) in [(1, 840.0), (2, 390.0)]) {
      testWidgets('form open at $start, $name on top: widths and text sizes '
          'in a row', (tester) async {
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = await testDatabase(tester, seed: true);
        await pumpApp(tester, width: start, height: 900, database: db);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        await goToTab(tester, 'Tasks');
        // Scrolled to the row first: a collapsed iOS title is where moving
        // the list with the shell fails.
        await tester.ensureVisible(find.text('Memory quiz').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Memory quiz').first);
        await tester.pumpAndSettle();
        await tester.enterText(_title, _typed);
        final controller = tester.widget<EditableText>(_title).controller;
        controller.selection = const TextSelection.collapsed(offset: 4);
        await tester.pumpAndSettle();

        await cover.open(tester, tester.element(find.byType(TaskFormScreen)));
        await tester.pumpAndSettle();
        for (final (width, scale) in _steps(seed)) {
          tester.view.physicalSize = Size(width, 900);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          // The first frame still has the list where it was.
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '$width $scale, 1st');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$width $scale');
        }
        tester.view.physicalSize = const Size(1024, 900);
        tester.platformDispatcher.textScaleFactorTestValue = 1.0;
        await tester.pumpAndSettle();
        await cover.close(tester);

        expect(find.byType(TaskFormScreen), findsOneWidget);
        expect(find.byKey(const ValueKey('list pane')), findsOneWidget);
        final after = tester.widget<EditableText>(_title).controller;
        expect(after.text, _typed);
        expect(after.selection, const TextSelection.collapsed(offset: 4));
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }
  }
}
