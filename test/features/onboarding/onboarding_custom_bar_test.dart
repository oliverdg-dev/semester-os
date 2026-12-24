import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';

import '../../support/load_fonts.dart';
import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/ui_helpers.dart';

/// Setup, custom study times: the pinned Continue bar keeps the page gutter and
/// the side insets, as the other steps do.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  // Compact, medium (wider gutter) and a landscape phone (compact by height);
  // text that fits and text that does not; insets that differ side to side.
  for (final (width, height) in [
    (320.0, 480.0),
    (700.0, 900.0),
    (844.0, 390.0),
  ]) {
    for (final scale in [1.0, 3.0]) {
      for (final (left, right, bottom) in [
        (0.0, 0.0, 0.0),
        (47.0, 31.0, 24.0),
      ]) {
        testWidgets(
          '$width x $height, scale $scale, insets $left/$right/$bottom',
          (tester) async {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            tester.view.padding = FakeViewPadding(
              left: left,
              right: right,
              bottom: bottom,
            );
            tester.view.viewPadding = tester.view.padding;
            addTearDown(tester.view.reset);
            final h = PlanHarness(now: '2026-10-12 01:00');
            await pumpOnboarding(tester, h, width: width, height: height);
            await tapText(tester, OnboardingCopy.getStarted);
            await tapText(tester, OnboardingCopy.custom);
            final gutter = isIos || width < 600 || height < 480
                ? Space.gutterCompact
                : Space.xl;
            void check(String when) {
              final step = tester.getRect(find.text(OnboardingCopy.step(2)));
              final button = tester.getRect(
                appButton(AppButtonKind.filled, OnboardingCopy.continueLabel),
              );
              expect(step.left, left + gutter, reason: when);
              expect(button.left, left + gutter, reason: when);
              expect(
                button.right,
                lessThanOrEqualTo(width - right - gutter),
                reason: when,
              );
              expect(
                button.bottom,
                lessThanOrEqualTo(height - bottom - Space.lg),
                reason: when,
              );
              expect(tester.takeException(), isNull, reason: when);
            }

            check('at rest');
            showConfirmationSnackBar(
              tester.element(find.text(OnboardingCopy.step(2))),
              'Saved',
            );
            await tester.pumpAndSettle();
            check('with a snackbar');
          },
          variant: bothPlatforms,
        );
      }
    }
  }
}
