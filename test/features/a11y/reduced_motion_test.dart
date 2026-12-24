import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// The system's reduced-motion setting: Android "Remove animations"
/// (`disableAnimations`) and iOS Reduce Motion (`reduceMotion`, which no
/// Flutter controller follows by itself).
Future<bool> _stillMoving(WidgetTester tester, {required bool reduced}) async {
  if (reduced) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(
          disableAnimations: !isIos,
          reduceMotion: isIos,
        );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  await pumpApp(tester, width: 390, height: 844);
  await tester.tap(
    isIos
        ? find.bySemanticsLabel('Settings').first
        : find.byTooltip('Settings'),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 40));
  // The page is where it ends up, or still on its way there.
  final early = tester.getRect(find.text('Planning defaults'));
  await tester.pumpAndSettle();
  return tester.getRect(find.text('Planning defaults')) != early;
}

void main() {
  testWidgets('a pushed page does not slide with reduced motion', (
    tester,
  ) async {
    expect(await _stillMoving(tester, reduced: true), isFalse);
  }, variant: bothPlatforms);

  testWidgets('and does without it', (tester) async {
    expect(await _stillMoving(tester, reduced: false), isTrue);
  }, variant: bothPlatforms);

  for (final reduced in [false, true]) {
    testWidgets('the back swipe works with reduced motion '
        '${reduced ? 'on' : 'off'}', (tester) async {
      await _stillMoving(tester, reduced: reduced);
      final page = find.text('Planning defaults');
      final at = tester.getRect(page);

      // A short drag from the edge lets go and stays.
      await tester.dragFrom(const Offset(5, 400), const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(page), at);

      // Under the finger the page follows it.
      final finger = await tester.startGesture(const Offset(5, 400));
      await finger.moveBy(const Offset(30, 0));
      await finger.moveBy(const Offset(270, 0));
      await tester.pump();
      expect(tester.getRect(page).left, greaterThan(at.left + 200));
      await finger.up();
      await tester.pumpAndSettle();
      expect(page, findsNothing);
      expect(tester.takeException(), isNull);
      // The page under it takes taps again.
      await tester.tap(find.bySemanticsLabel('Settings').first);
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }
}
