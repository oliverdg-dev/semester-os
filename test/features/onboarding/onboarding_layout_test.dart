import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_widgets.dart';

import '../../support/load_fonts.dart';
import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/ui_helpers.dart';

/// Every onboarding screen at every width, at text scale 2.0, in light and
/// dark, with the accessibility guidelines. The bundled font is loaded so text
/// widths are real.
enum Step { welcome, studyTimes, custom, rhythm, limits, todayAfterSkip }

String _name(Step s) => switch (s) {
  Step.welcome => 'Welcome',
  Step.studyTimes => 'Study times, a preset ticked',
  Step.custom => 'Study times, custom editor',
  Step.rhythm => 'Session length & breaks',
  Step.limits => 'Daily limit & theme',
  Step.todayAfterSkip => 'Today after Skip',
};

Future<void> openStep(
  WidgetTester tester,
  Step step, {
  double width = 400,
  double height = 900,
}) async {
  final h = PlanHarness(now: '2026-10-12 01:00');
  await pumpOnboarding(tester, h, width: width, height: height);
  switch (step) {
    case Step.welcome:
      break;
    case Step.todayAfterSkip:
      await tapText(tester, OnboardingCopy.skip);
    case Step.studyTimes:
      await getStarted(tester);
      await tapText(tester, 'Weekends 10–16');
    case Step.custom:
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.custom);
    case Step.rhythm:
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
    case Step.limits:
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, OnboardingCopy.continueLabel);
  }
  expect(tester.takeException(), isNull, reason: _name(step));
}

void main() {
  setUpAll(loadAppFonts);

  group('accessibility guidelines', () {
    for (final step in Step.values) {
      for (final dark in [false, true]) {
        testWidgets('${_name(step)}, ${dark ? 'dark' : 'light'}', (
          tester,
        ) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          await openStep(tester, step);
          final handle = tester.ensureSemantics();
          await expectLater(
            tester,
            meetsGuideline(
              isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
            ),
          );
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }
  });

  group('widths and text scale', () {
    for (final (w, h) in [
      (360.0, 800.0),
      (700.0, 900.0),
      (1024.0, 800.0),
      (852.0, 393.0),
    ]) {
      for (final scale in [1.0, 2.0]) {
        for (final step in Step.values) {
          testWidgets(
            '${_name(step)} at $w x $h, text x$scale: no overflow, nothing '
            'cut off',
            (tester) async {
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              addTearDown(
                tester.platformDispatcher.clearTextScaleFactorTestValue,
              );
              await openStep(tester, step, width: w, height: h);
              expect(tester.takeException(), isNull);
              expectNoTruncation(tester);
            },
            variant: bothPlatforms,
          );
        }
      }
    }
  });

  group('layout', () {
    for (final step in [Step.studyTimes, Step.rhythm, Step.limits]) {
      testWidgets('${_name(step)}: the headline, the first group and the '
          'button share their left and right edges', (tester) async {
        await openStep(tester, step, width: 360, height: 800);
        final headline = tester.getRect(
          find.descendant(
            of: find.byType(OnboardingIntro),
            matching: find.byType(Text).first,
          ),
        );
        final group = tester.getRect(
          isIos
              ? find.byType(ClipRRect).first
              : find
                    .descendant(
                      of: find.byType(Scaffold),
                      matching: find.byType(
                        step == Step.studyTimes
                            ? CheckboxListTile
                            : SegmentedButton<int>,
                      ),
                    )
                    .first,
        );
        final button = tester.getRect(
          find.descendant(
            of: find.byType(OnboardingActions),
            matching: find.byType(isIos ? CupertinoButton : FilledButton),
          ),
        );
        expect(group.left, headline.left, reason: 'group left');
        expect(button.left, headline.left, reason: 'button left');
        expect(button.right, group.right, reason: 'right');
      }, variant: bothPlatforms);
    }

    testWidgets('the buttons are at least 48 dp (Android) / 44 pt (iOS) tall, '
        'also at text scale 2.0', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openStep(tester, Step.welcome, width: 360, height: 800);
      for (final label in [OnboardingCopy.getStarted, OnboardingCopy.skip]) {
        final rect = tester.getRect(
          find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate(
              (w) => isIos ? w is CupertinoButton : w is ButtonStyleButton,
            ),
          ),
        );
        expect(
          rect.height,
          greaterThanOrEqualTo(isIos ? 44 : 48),
          reason: label,
        );
      }
    }, variant: bothPlatforms);

    testWidgets(
      'reduced motion: the steps still change (no animation needed)',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await openStep(tester, Step.rhythm);
        expect(find.text(OnboardingCopy.rhythmHeadline), findsOneWidget);
      },
      variant: bothPlatforms,
    );
  });

  group('screen reader', () {
    for (final (step, headline) in [
      (Step.welcome, OnboardingCopy.welcomeHeadline),
      (Step.studyTimes, OnboardingCopy.studyTimesHeadline),
      (Step.rhythm, OnboardingCopy.rhythmHeadline),
      (Step.limits, OnboardingCopy.limitsHeadline),
    ]) {
      testWidgets('${_name(step)}: the headline is a heading', (tester) async {
        await openStep(tester, step);
        final handle = tester.ensureSemantics();
        expect(
          tester.getSemantics(find.text(headline)).flagsCollection.isHeader,
          isTrue,
        );
        handle.dispose();
      }, variant: bothPlatforms);
    }
  });
}
