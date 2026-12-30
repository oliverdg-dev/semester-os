@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';

import '../support/load_fonts.dart';
import '../support/onboarding_ui.dart';
import '../support/plan_harness.dart';

/// Light and dark goldens of the first-run steps on a phone and a wide window,
/// and of Today right after Skip. Android look, bundled font. Refresh with:
/// flutter test --tags golden --update-goldens
void main() {
  setUpAll(loadAppFonts);

  const steps = <String, Future<void> Function(WidgetTester)>{
    'welcome': _welcome,
    'study_times': _studyTimes,
    'rhythm': _rhythm,
    'limits': _limits,
    'today_after_skip': _todayAfterSkip,
  };

  for (final MapEntry(key: step, value: walk) in steps.entries) {
    for (final (name, brightness, width, height) in [
      ('compact_light', Brightness.light, 360.0, 800.0),
      ('compact_dark', Brightness.dark, 360.0, 800.0),
      ('expanded_light', Brightness.light, 1024.0, 800.0),
      ('expanded_dark', Brightness.dark, 1024.0, 800.0),
    ]) {
      testWidgets('Onboarding $step, $name', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final h = PlanHarness(now: '2026-10-12 01:00');
        await pumpOnboarding(tester, h, width: width, height: height);
        await walk(tester);
        await expectLater(
          find.byType(SemesterOsApp),
          matchesGoldenFile('onboarding_${step}_$name.png'),
        );
      });
    }
  }
}

Future<void> _welcome(WidgetTester tester) async {}

Future<void> _studyTimes(WidgetTester tester) async {
  await getStarted(tester);
  await tapText(tester, 'Weekday evenings 18–21');
}

Future<void> _rhythm(WidgetTester tester) async {
  await getStarted(tester);
  await tapText(tester, OnboardingCopy.continueLabel);
}

Future<void> _limits(WidgetTester tester) async {
  await _rhythm(tester);
  await tapText(tester, OnboardingCopy.continueLabel);
}

Future<void> _todayAfterSkip(WidgetTester tester) =>
    tapText(tester, OnboardingCopy.skip);
