@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';

import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// Light and dark goldens of the Today empty state with the bundled font.
/// Run on macOS only (IMPLEMENTATION_PLAN Phase 6); `tool/check.sh` excludes
/// the golden tag. Refresh with: flutter test --tags golden --update-goldens
void main() {
  setUpAll(loadAppFonts);

  for (final (name, brightness, width) in [
    ('compact_light', Brightness.light, 360.0),
    ('compact_dark', Brightness.dark, 360.0),
    ('expanded_light', Brightness.light, 1024.0),
  ]) {
    testWidgets('Today empty state, $name', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await pumpApp(tester, width: width);
      await expectLater(
        find.byType(SemesterOsApp),
        matchesGoldenFile('today_empty_$name.png'),
      );
    });
  }

  // Today with open tasks (the seed semester): the two-line next deadline and
  // the "Next deadlines" list.
  for (final (name, brightness) in [
    ('light', Brightness.light),
    ('dark', Brightness.dark),
  ]) {
    testWidgets('Today with tasks, $name', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, width: 360, height: 900, database: db);
      await expectLater(
        find.byType(SemesterOsApp),
        matchesGoldenFile('today_tasks_compact_$name.png'),
      );
    });
  }

  // The Android planning defaults: labels with units after the value, headers
  // with the unit once.
  testWidgets('Planning defaults, Android light', (tester) async {
    final db = await testDatabase(tester);
    await pumpApp(tester, width: 360, height: 1500, database: db);
    await openPlanningDefaults(tester);
    await expectLater(
      find.byType(SemesterOsApp),
      matchesGoldenFile('planning_defaults_android_light.png'),
    );
  });
}
