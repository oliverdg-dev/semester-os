@Tags(['golden'])
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';

import '../support/insights_ui.dart';
import '../support/load_fonts.dart';
import '../support/plan_harness.dart';
import '../support/review_ui.dart';
import '../support/today_ui.dart';

/// Light and dark goldens of the weekly review (data, empty) and of its card
/// on Today. Refresh with: flutter test --tags golden --update-goldens
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  Future<void> data(PlanHarness h) async {
    await seedReview(h);
    await h.addTask('Problem set 5', date: '2026-10-19');
    await h.addTask('Renew library card', date: '2026-10-09');
  }

  for (final state in ['review_data', 'review_empty', 'today_card']) {
    for (final (name, brightness, width, height) in [
      ('compact_light', Brightness.light, 360.0, 800.0),
      ('compact_dark', Brightness.dark, 360.0, 800.0),
      ('expanded_light', Brightness.light, 1366.0, 900.0),
      ('expanded_dark', Brightness.dark, 1366.0, 900.0),
    ]) {
      testWidgets('weekly $state, $name', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final h = todayHarness();
        if (state != 'review_empty') {
          await tester.runAsync(() => data(h));
        }
        if (state == 'review_empty') {
          await pumpInsights(tester, h, width: width, height: height);
          await openFromPlan(tester);
        } else {
          await pumpHome(
            tester,
            h,
            width: width,
            // The whole of Today on a phone: the card is last.
            height: state == 'today_card' && width < 600 ? 1250 : height,
          );
          if (state == 'review_data') await openFromPlan(tester);
        }
        await expectLater(
          find.byType(SemesterOsApp),
          matchesGoldenFile('weekly_${state}_$name.png'),
        );
      });
    }
  }

  for (final (name, brightness) in [
    ('compact_light', Brightness.light),
    ('compact_dark', Brightness.dark),
  ]) {
    testWidgets('weekly review_data, iOS $name', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final h = todayHarness();
      await tester.runAsync(() => data(h));
      await pumpHome(tester, h, width: 390, height: 844);
      await openFromPlan(tester);
      await expectLater(
        find.byType(SemesterOsApp),
        matchesGoldenFile('weekly_review_data_ios_$name.png'),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  testWidgets('weekly review behind, compact_light', (tester) async {
    final h = todayHarness();
    await tester.runAsync(() => seedBehind(h));
    await pumpHome(tester, h, width: 360, height: 800);
    await openFromPlan(tester);
    await expectLater(
      find.byType(SemesterOsApp),
      matchesGoldenFile('weekly_review_behind_compact_light.png'),
    );
  });
}
