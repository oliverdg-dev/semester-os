import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';

import '../../support/pump_app.dart';

/// The widths and text scales every fix of this batch is checked at.
const widths = [360.0, 390.0, 700.0, 1024.0];
const scales = [1.0, 1.3, 2.0];

void useScale(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void useDark(WidgetTester tester) {
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

/// Tap target and label guidelines of the current platform, and contrast.
Future<void> expectGuidelines(WidgetTester tester) async {
  final handle = tester.ensureSemantics();
  final ios =
      Theme.of(tester.element(find.byType(Scaffold).last)).platform ==
      TargetPlatform.iOS;
  await expectLater(
    tester,
    meetsGuideline(ios ? iOSTapTargetGuideline : androidTapTargetGuideline),
  );
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  handle.dispose();
}

/// The height of a phone in the sweeps.
const tall = 844.0;

void size(WidgetTester tester, double width) =>
    setWindowSize(tester, width, tall);

/// Every filled button on screen.
Finder get filledButtons => find.byWidgetPredicate(
  (w) => w is AppButton && w.kind == AppButtonKind.filled,
);
