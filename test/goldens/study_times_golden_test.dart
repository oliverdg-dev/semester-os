@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/availability/domain/availability.dart';

import '../support/load_fonts.dart';
import '../support/plan_harness.dart';
import '../support/study_times_ui.dart';

/// Light and dark goldens of the study-times editor: a week with times on
/// most days and two busy times, on a phone and on a wide window. Android look,
/// bundled font. Refresh with: flutter test --tags golden --update-goldens
void main() {
  setUpAll(loadAppFonts);

  for (final (name, brightness, width, height) in [
    ('compact_light', Brightness.light, 360.0, 1000.0),
    ('compact_dark', Brightness.dark, 360.0, 1000.0),
    ('expanded_light', Brightness.light, 1024.0, 1000.0),
    ('expanded_dark', Brightness.dark, 1024.0, 1000.0),
  ]) {
    testWidgets('Study times, $name', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final h = PlanHarness(now: '2026-10-12 01:00');
      await tester.runAsync(() async {
        for (final (day, start, end) in [
          (1, 9 * 60, 12 * 60),
          (1, 18 * 60, 21 * 60),
          (2, 18 * 60, 21 * 60),
          (3, 18 * 60, 21 * 60),
          (4, 18 * 60, 21 * 60),
          (5, 18 * 60, 21 * 60),
          (6, 10 * 60, 16 * 60),
        ]) {
          await h.availability.addWindow(
            StudyWindowInput(
              dayOfWeek: day,
              startMinute: start,
              endMinute: end,
            ),
          );
        }
        await h.availability.addBusyTime(
          BusyTimeInput(
            date: CivilDate.parse('2026-10-14'),
            startMinute: 14 * 60,
            endMinute: 15 * 60 + 30,
            note: 'Dentist',
          ),
        );
        await h.availability.addBusyTime(
          BusyTimeInput(
            date: CivilDate.parse('2026-10-20'),
            startMinute: 18 * 60,
            endMinute: 21 * 60,
            note: 'Study group at the library',
          ),
        );
      });
      await openEditor(tester, h, width: width, height: height);
      await expectLater(
        find.byType(SemesterOsApp),
        matchesGoldenFile('study_times_$name.png'),
      );
    });
  }
}
