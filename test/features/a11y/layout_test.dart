import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// Text 1.0 to 3.0 from a 320 dp phone to a wide window, and side insets
/// (a notch or 3-button navigation in landscape).
const _sizes = [
  Size(320, 640),
  Size(390, 844),
  Size(700, 900),
  Size(840, 900),
  Size(1024, 900),
  Size(852, 393),
];

Future<void> _settings(WidgetTester tester) async {
  await tester.tap(
    isIos
        ? find.bySemanticsLabel('Settings').first
        : find.byTooltip('Settings'),
  );
  await tester.pumpAndSettle();
}

Future<void> _pump(WidgetTester tester, Size size) async {
  final h = layoutHarness();
  final ids = await seedWeek(tester, h);
  await pumpPlan(
    tester,
    h,
    width: size.width,
    height: size.height,
    openPlanTab: false,
  );
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  _review = () =>
      presentRichReview(tester, h, (essay: ids.essay, reading: ids.reading));
}

late Future<void> Function() _review;

void _sideInsets(WidgetTester tester, double inset) {
  final padding = FakeViewPadding(left: inset, right: inset);
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
}

/// [finder] is inside the window's side insets.
void _clear(WidgetTester tester, Finder finder, double width, String what) {
  expect(finder, findsWidgets, reason: what);
  for (var i = 0; i < finder.evaluate().length; i++) {
    final rect = tester.getRect(finder.at(i));
    expect(rect.left, greaterThanOrEqualTo(48), reason: '$what $rect');
    expect(rect.right, lessThanOrEqualTo(width - 48), reason: '$what $rect');
  }
}

void main() {
  for (final scale in [1.0, 1.5, 2.0, 3.0]) {
    for (final size in _sizes) {
      testWidgets('nothing overflows at ${size.width} x ${size.height}, text '
          '$scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pump(tester, size);
        expect(tester.takeException(), isNull, reason: 'Today');
        for (final tab in ['Plan', 'Tasks', 'Insights']) {
          await goToTab(tester, tab);
          expect(tester.takeException(), isNull, reason: tab);
        }
        await _settings(tester);
        expect(tester.takeException(), isNull, reason: 'Settings');
        await systemBack(tester);
        await goToTab(tester, 'Plan');
        await _review();
        expect(tester.takeException(), isNull, reason: 'review');
      }, variant: bothPlatforms);
    }
  }

  for (final size in const [Size(390, 844), Size(852, 393)]) {
    testWidgets('48 dp side insets at ${size.width}: Settings, the plan review '
        'and the tab bar stay clear', (tester) async {
      _sideInsets(tester, 48);
      await _pump(tester, size);
      if (isIos) {
        final bar = find.byType(CupertinoTabBar);
        for (final label in ['Today', 'Insights']) {
          _clear(
            tester,
            find.descendant(of: bar, matching: find.text(label)),
            size.width,
            'tab $label',
          );
        }
      }
      await _settings(tester);
      // Every word of the page, not only the rows that guard themselves.
      _clear(
        tester,
        find.descendant(
          of: find.ancestor(
            of: find.text('Planning defaults'),
            matching: find.byType(ListView),
          ),
          matching: find.byType(RichText),
        ),
        size.width,
        'Settings',
      );
      await systemBack(tester);
      await goToTab(tester, 'Plan');
      await _review();
      expect(tester.takeException(), isNull);
      // The compact review is the full-screen page.
      if (size.height > 480) {
        for (final label in [PlanCopy.accept, PlanCopy.reject]) {
          _clear(tester, find.text(label), size.width, label);
        }
      }
      _clear(tester, find.textContaining('Review plan'), size.width, 'title');
    }, variant: bothPlatforms);
  }

  for (final (size, keyboard) in const [
    (Size(320, 640), 0.0),
    (Size(320, 640), 300.0),
    (Size(390, 844), 0.0),
    (Size(852, 393), 0.0),
  ]) {
    for (final scale in [2.0, 3.0]) {
      testWidgets('quick add at ${size.width} x ${size.height}, text $scale, '
          'keyboard $keyboard: nothing overflows and Save works', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pump(tester, size);
        await goToTab(tester, 'Tasks');
        await openQuickAdd(tester);
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Save').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(
          find.text('Enter a title.', skipOffstage: false),
          findsOneWidget,
        );
      }, variant: bothPlatforms);
    }
  }

  testWidgets('Settings stops at the reading width on a wide window', (
    tester,
  ) async {
    await _pump(tester, const Size(1366, 1024));
    await _settings(tester);
    final row = isIos
        ? find.byType(CupertinoListSection)
        : find.widgetWithText(ListTile, 'Planning defaults');
    final list = find.ancestor(
      of: find.text('Planning defaults'),
      matching: find.byType(ListView),
    );
    expect(tester.getSize(list).width, Space.maxContentWidth);
    expect(row, isIos ? findsNothing : findsOneWidget);
  }, variant: bothPlatforms);
}
