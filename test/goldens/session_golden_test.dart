@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/app/router.dart';

import '../support/load_fonts.dart';
import '../support/session_ui.dart';
import '../support/today_ui.dart';

/// Light and dark goldens of the session timer (active and paused, with the
/// mini bar hidden there) and of session detail, on a phone and a wide
/// window. Android look, bundled font. Refresh with:
/// flutter test --tags golden --update-goldens
void main() {
  setUpAll(loadAppFonts);

  for (final (size, width, height) in [
    ('compact', 360.0, 800.0),
    ('expanded', 1024.0, 768.0),
  ]) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final mode = brightness.name;

      Future<void> shot(WidgetTester tester, String name) async {
        await expectLater(
          find.byType(SemesterOsApp),
          matchesGoldenFile('${name}_${size}_$mode.png'),
        );
      }

      void prepare(WidgetTester tester) {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      }

      testWidgets('Session timer, active, $size $mode', (tester) async {
        prepare(tester);
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        await runningSession(tester, h, task);
        await pumpToday(tester, h, width: width, height: height);
        await tapAndSettle(tester, blockText('Open timer'));
        await shot(tester, 'session_timer_active');
      });

      testWidgets('Session timer, paused, $size $mode', (tester) async {
        prepare(tester);
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        await pausedSession(tester, h, task);
        await pumpToday(tester, h, width: width, height: height);
        await tapAndSettle(tester, blockText('More'));
        await tapAndSettle(tester, find.text('Open timer'));
        await shot(tester, 'session_timer_paused');
      });

      testWidgets('Session detail, $size $mode', (tester) async {
        prepare(tester);
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        final id = (await seed(
          tester,
          () => h.addSession(task, '2026-10-13', 18, 0),
        )).id;
        await pumpToday(tester, h, width: width, height: height);
        await pushRoute(
          tester,
          Routes.sessionDetail(Routes.today),
          params: {'id': id},
        );
        await shot(tester, 'session_detail');
      });
    }
  }
}
