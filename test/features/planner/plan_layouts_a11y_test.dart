import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// Tap target, label and contrast guidelines on every Plan layout, light and
/// dark, both platforms. The week has a missed session, a session across
/// midnight and a "Study now" overlap, so every block shape is measured.
void main() {
  setUpAll(loadAppFonts);

  for (final (name, width, height, scale) in [
    ('compact day strip', 360.0, 800.0, 1.0),
    // Tall enough to judge the whole page at rest, the top included.
    ('compact day strip, tall', 360.0, 900.0, 1.0),
    ('landscape phone', 852.0, 393.0, 1.0),
    ('medium 3-day grid', 700.0, 1800.0, 1.0),
    ('expanded 7-day grid and tray', 1024.0, 1800.0, 1.0),
    ('agenda at text 1.3', 400.0, 900.0, 1.3),
    ('agenda at text 2.0', 400.0, 900.0, 2.0),
  ]) {
    for (final dark in [false, true]) {
      testWidgets('$name, ${dark ? 'dark' : 'light'}', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() {
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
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
        // A short session: drawn as tall as a tap target, not as its length.
        await tester.runAsync(
          () => h.addSession(ids.reading, '2026-10-14', 10, 0, minutes: 15),
        );
        await pumpPlan(tester, h, width: width, height: height);
        expect(tester.takeException(), isNull);
        final handle = tester.ensureSemantics();
        await expectLater(
          tester,
          meetsGuideline(
            isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
          ),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        if (name == 'compact day strip') {
          // The last lines start under the FAB, whose colour the contrast
          // guideline would read as theirs. Judge them scrolled clear, where
          // they are read.
          final position = tester
              .state<ScrollableState>(
                find
                    .descendant(
                      of: find.byType(CustomScrollView),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              )
              .position;
          position.jumpTo(position.maxScrollExtent);
          await tester.pumpAndSettle();
        }
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      }, variant: bothPlatforms);
    }
  }
}
