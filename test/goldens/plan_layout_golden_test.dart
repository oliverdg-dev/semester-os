@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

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
        // Subjects, so a block shows its colour and, with room, its name.
        await tester.runAsync(() async {
          for (final (name, color, task) in [
            ('Biology', 0, ids.essay),
            ('Economic history', 4, ids.reading),
          ]) {
            final subject = await h.subjects.create(
              SubjectInput(name: name, colorIndex: color),
            );
            await h.db.customStatement(
              'UPDATE tasks SET subject_id = ? WHERE id = ?',
              [subject.id, task],
            );
          }
        });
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

  for (final (name, width, height) in [
    ('compact', 360.0, 800.0),
    ('medium', 700.0, 900.0),
  ]) {
    testWidgets('Plan over the daily limit, $name light', (tester) async {
      final h = layoutHarness();
      final ids = await seedWeek(tester, h);
      // Tuesday: 1 h 45 m seeded plus 3 h is 4 h 45 m against 4 h.
      await tester.runAsync(
        () => h.addSession(ids.essay, '2026-10-13', 10, 0, minutes: 180),
      );
      await pumpPlan(tester, h, width: width, height: height);
      if (name == 'compact') {
        await tester.tap(find.bySemanticsLabel(RegExp('^Tue 13 Oct')));
        await tester.pumpAndSettle();
      }
      await expectLater(
        find.byType(SemesterOsApp),
        matchesGoldenFile('plan_over_limit_${name}_light.png'),
      );
    });
  }

  testWidgets('Settings with the theme choice, compact light', (tester) async {
    await pumpPlan(tester, layoutHarness(), width: 360, height: 640);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(SemesterOsApp),
      matchesGoldenFile('settings_compact_light.png'),
    );
  });

  testWidgets('Plan with work and no session, compact light', (tester) async {
    final h = layoutHarness();
    await seedStudent(tester, h);
    await pumpPlan(tester, h, width: 360, height: 640);
    await expectLater(
      find.byType(SemesterOsApp),
      matchesGoldenFile('plan_no_sessions_compact_light.png'),
    );
  });
}
