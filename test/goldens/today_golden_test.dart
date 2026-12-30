@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/zone_converter.dart';

import '../fixtures/seed_semester.dart';
import '../support/fake_zones.dart';
import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Light and dark goldens of the Today empty state with the bundled font.
/// Run on macOS only (IMPLEMENTATION_PLAN Phase 6); `tool/check.sh` excludes
/// the golden tag. Refresh with: flutter test --tags golden --update-goldens
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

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
      // Backed up, so no reminder (its goldens are below).
      await noteBackup(tester, db, SeedSemester.now);
      // Manila and the seed's own instant, so the device's zone is not read.
      await pumpApp(
        tester,
        width: 360,
        height: 900,
        database: db,
        now: SeedSemester.now,
        overrides: [zoneConverterProvider.overrideWithValue(manila())],
      );
      await expectLater(
        find.byType(SemesterOsApp),
        matchesGoldenFile('today_tasks_compact_$name.png'),
      );
    });
  }

  // The backup reminder: one task, never backed up.
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final (name, brightness) in [
      ('light', Brightness.light),
      ('dark', Brightness.dark),
    ]) {
      final os = platform == TargetPlatform.iOS ? 'ios_' : '';
      testWidgets('Today backup reminder, $os$name', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
        await pumpToday(
          tester,
          h,
          width: 360,
          height: 800,
          backedUp: false,
          settle: true,
        );
        await expectLater(
          find.byType(SemesterOsApp),
          matchesGoldenFile('today_backup_${os}compact_$name.png'),
        );
      }, variant: TargetPlatformVariant.only(platform));
    }
  }

  // The next-action states with a plan: Studying, Next and the done state,
  // compact and expanded, light and dark. Now is Tue 13 Oct 2026, 15:00.
  for (final state in ['active', 'next', 'done']) {
    for (final (name, brightness, width, height) in [
      ('compact_light', Brightness.light, 360.0, 800.0),
      ('compact_dark', Brightness.dark, 360.0, 800.0),
      ('expanded_light', Brightness.light, 1024.0, 768.0),
      ('expanded_dark', Brightness.dark, 1024.0, 768.0),
    ]) {
      testWidgets('Today $state, $name', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        await seed(tester, () async {
          switch (state) {
            case 'active':
              final started = h.now.subtract(const Duration(minutes: 25));
              await h.addSession(
                task,
                '2026-10-13',
                14,
                35,
                status: SessionStatus.active,
                startedAt: started,
                segmentStartedAt: started,
              );
              await h.addSession(task, '2026-10-13', 18, 0);
            case 'next':
              await h.addSession(task, '2026-10-13', 18, 0);
              await h.addSession(task, '2026-10-13', 19, 0);
            case 'done':
              final at = h.instant('2026-10-13', 9);
              await h.addSession(
                task,
                '2026-10-13',
                9,
                0,
                status: SessionStatus.completed,
                startedAt: at,
                endedAt: at.add(const Duration(minutes: 50)),
                actualMinutes: 50,
              );
          }
        });
        await pumpToday(tester, h, width: width, height: height);
        await expectLater(
          find.byType(SemesterOsApp),
          matchesGoldenFile('today_${state}_$name.png'),
        );
      });
    }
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
