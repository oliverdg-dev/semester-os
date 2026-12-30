import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semester_os/core/widgets/adaptive_segmented.dart';
import 'package:semester_os/features/subjects/presentation/subject_form_screen.dart';

import '../../support/a11y_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// One add action per thing on Tasks: from 600 dp (and 480 tall) Android adds
/// a task from the rail or drawer only, while "Add subject" keeps its button.
/// iOS keeps the "+" at every size.
void main() {
  Future<void> open(
    WidgetTester tester, {
    required double width,
    double height = 900,
  }) async {
    final h = PlanHarness();
    await pumpApp(tester, width: width, height: height, database: h.db);
    // Unmounted before the database closes, or a failure hangs the run.
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await goToTab(tester, 'Tasks');
  }

  const sizes = [
    (599.0, 900.0, true),
    (600.0, 900.0, false),
    (839.0, 900.0, false),
    (840.0, 900.0, false),
    (1280.0, 800.0, false),
    (900.0, 479.0, true),
    (900.0, 480.0, false),
  ];

  Finder add(String label) =>
      isIos ? find.bySemanticsLabel(label) : find.byTooltip(label);

  double bottomPadding(WidgetTester tester) => tester
      .widget<SliverPadding>(
        find.byWidgetPredicate(
          (w) =>
              w is SliverPadding &&
              w.padding.resolve(TextDirection.ltr).left > 0,
        ),
      )
      .padding
      .resolve(TextDirection.ltr)
      .bottom;

  /// The add actions of the window of now, on the segment of now.
  void expectAdd(
    WidgetTester tester, {
    required bool compact,
    required bool subjects,
  }) {
    final label = subjects ? 'Add subject' : 'Add task';
    final fab = !isIos && (compact || subjects);
    expect(add(label), isIos || fab ? findsWidgets : findsNothing);
    expect(add(subjects ? 'Add task' : 'Add subject'), findsNothing);
    if (isIos) {
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(bottomPadding(tester), 32);
      return;
    }
    // Compact: the page's alone. Wider: the shell's "Quick add", and the
    // page's on Subjects.
    expect(
      find.byType(FloatingActionButton),
      findsNWidgets((compact ? 0 : 1) + (fab ? 1 : 0)),
    );
    expect(bottomPadding(tester), fab ? 96 : 32);
  }

  Future<void> resize(WidgetTester tester, double width, double height) async {
    setWindowSize(tester, width, height);
    await tester.pumpAndSettle();
  }

  for (final (width, height, compact) in sizes) {
    testWidgets('both segments at $width x $height', (tester) async {
      await open(tester, width: width, height: height);
      expectAdd(tester, compact: compact, subjects: false);
      await tester.tap(find.text('Subjects'));
      await tester.pumpAndSettle();
      expectAdd(tester, compact: compact, subjects: true);
      await tester.tap(find.text('Tasks').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  }

  testWidgets('the button comes and goes with the window and the segment', (
    tester,
  ) async {
    await open(tester, width: 599);
    for (final (width, height, compact) in [
      (600.0, 900.0, false),
      (599.0, 900.0, true),
      (1280.0, 800.0, false),
      (390.0, 844.0, true),
      (900.0, 480.0, false),
      (900.0, 479.0, true),
    ]) {
      await resize(tester, width, height);
      expectAdd(tester, compact: compact, subjects: false);
      await tester.tap(find.text('Subjects'));
      await tester.pumpAndSettle();
      expectAdd(tester, compact: compact, subjects: true);
      await tester.tap(
        find.descendant(
          of: find.byWidgetPredicate((w) => w is AdaptiveSegmentedControl),
          matching: find.text('Tasks'),
        ),
      );
      await tester.pumpAndSettle();
    }
  }, variant: bothPlatforms);

  for (final (width, height) in [
    (599.0, 900.0),
    (600.0, 900.0),
    (1280.0, 800.0),
  ]) {
    testWidgets('a task is added by screen reader at $width', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, width: width, height: height);
      final name = width < 600 ? 'Add task' : 'Quick add';
      // The empty state's own "Quick add" button is a different node.
      tester.semantics.tap(
        find.semantics
            .byPredicate(
              (n) => n.tooltip == name || (width >= 840 && n.label == name),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Title'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a task is added by keyboard at $width', (tester) async {
      await open(tester, width: width, height: height);
      var on = false;
      for (var i = 0; i < 80 && !on; i++) {
        await tab(tester);
        final at = FocusManager.instance.primaryFocus?.context;
        on = at?.findAncestorWidgetOfExactType<FloatingActionButton>() != null;
      }
      expect(on, isTrue, reason: 'the add button takes focus');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Title'), findsOneWidget);
    });
  }

  testWidgets('"Add subject" opens the form on medium', (tester) async {
    await open(tester, width: 700);
    await tester.tap(find.text('Subjects'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add subject'));
    await tester.pumpAndSettle();
    expect(find.text(SubjectFormCopy.newTitle), findsWidgets);
  });
}
