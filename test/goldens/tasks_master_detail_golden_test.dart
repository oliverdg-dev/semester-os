@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';

import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// Goldens of the expanded Tasks layout: empty detail and an open task.
/// Refresh with: flutter test --tags golden --update-goldens
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  for (final (name, platform, brightness) in [
    ('android_light', TargetPlatform.android, Brightness.light),
    ('android_dark', TargetPlatform.android, Brightness.dark),
    ('ios_light', TargetPlatform.iOS, Brightness.light),
    ('ios_dark', TargetPlatform.iOS, Brightness.dark),
  ]) {
    for (final state in [
      if (name != 'ios_dark') ...['empty', 'selected'],
      if (name == 'android_light' || name == 'ios_dark') 'subject',
    ]) {
      testWidgets('tasks $state, $name', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final db = await testDatabase(tester, seed: true);
        await pumpApp(tester, width: 1194, height: 834, database: db);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        await goToTab(tester, 'Tasks');
        if (state == 'selected') {
          await tester.tap(find.text('Memory quiz'));
          await tester.pumpAndSettle();
        }
        if (state == 'subject') {
          await tapSegment(tester, 'Subjects');
          await tester.tap(find.text('Calculus II'));
          await tester.pumpAndSettle();
        }
        await expectLater(
          find.byType(SemesterOsApp),
          matchesGoldenFile('tasks_${state}_$name.png'),
        );
      }, variant: TargetPlatformVariant.only(platform));
    }
  }
}
