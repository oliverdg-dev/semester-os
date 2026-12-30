@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../support/load_fonts.dart';
import '../support/plan_harness.dart';
import '../support/plan_ui.dart';

/// Light and dark goldens of the plan review: full screen on a phone, side
/// panel on a wide window, with a proposal that has added, moved and removed
/// sessions, a task that does not fit and two capacity warnings. Android look,
/// bundled font. Refresh with: flutter test --tags golden --update-goldens
void main() {
  setUpAll(loadAppFonts);

  for (final (name, brightness, width, height) in [
    ('compact_light', Brightness.light, 360.0, 900.0),
    ('compact_dark', Brightness.dark, 360.0, 900.0),
    ('expanded_light', Brightness.light, 1024.0, 800.0),
    ('expanded_dark', Brightness.dark, 1024.0, 800.0),
  ]) {
    testWidgets('Proposal review, $name', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final h = PlanHarness(now: '2026-10-12 01:00');
      final ids = await seedStudent(tester, h);
      await pumpPlan(tester, h, width: width, height: height);
      await presentRichReview(tester, h, ids);
      // Open the first week so a session row is in the picture.
      final header = find.textContaining('This week').first;
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      await expectLater(
        find.byType(SemesterOsApp),
        matchesGoldenFile('proposal_review_$name.png'),
      );
    });
  }
}
