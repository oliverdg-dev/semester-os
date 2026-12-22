@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';

import '../support/load_fonts.dart';
import '../support/plan_layout_ui.dart';
import '../support/plan_ui.dart';

/// Light and dark goldens of the Plan layouts: the day strip with the chosen
/// day's agenda (compact), the 3-day grid (medium) and the 7-day grid with
/// the unscheduled tray (expanded). The week has a missed session, a session
/// across midnight and a "Study now" overlap. Android look, bundled font.
/// Refresh with: flutter test --tags golden --update-goldens
void main() {
  setUpAll(loadAppFonts);

  for (final (name, width, height) in [
    ('compact', 360.0, 900.0),
    ('medium', 700.0, 1900.0),
    ('expanded', 1024.0, 1900.0),
  ]) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final mode = brightness == Brightness.dark ? 'dark' : 'light';
      testWidgets('Plan layout, $name $mode', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final h = layoutHarness();
        final ids = await seedWeek(tester, h);
        await addLateSession(tester, h, ids.essay);
        await tester.runAsync(
          () => h.addSession(
            ids.reading,
            '2026-10-13',
            16,
            30,
            adHoc: true,
            pinned: true,
          ),
        );
        await pumpPlan(tester, h, width: width, height: height);
        if (name == 'compact') {
          await tester.tap(find.bySemanticsLabel(RegExp('^Tue 13 Oct')));
          await tester.pumpAndSettle();
        }
        await expectLater(
          find.byType(SemesterOsApp),
          matchesGoldenFile('plan_layout_${name}_$mode.png'),
        );
      });
    }
  }
}
