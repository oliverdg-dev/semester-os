@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../support/insights_ui.dart';
import '../support/load_fonts.dart';
import '../support/plan_harness.dart';

/// Light and dark goldens of Insights: empty, with data, and with an estimate
/// suggestion. Refresh with: flutter test --tags golden --update-goldens
void main() {
  setUpAll(loadAppFonts);

  Future<void> data(PlanHarness h, {required bool suggestion}) async {
    await seedBasic(h);
    final maths = await h.subjects.create(
      const SubjectInput(name: 'Calculus II', colorIndex: 4),
    );
    final set = await h.addTask(
      'Problem set 5',
      estimate: 300,
      date: '2026-10-21',
      subjectId: maths.id,
    );
    await h.addSession(set.id, '2026-10-15', 16, 0, minutes: 120);
    await studiedSession(
      h,
      set.id,
      '2026-10-09',
      hour: 16,
      planned: 90,
      studied: 150,
    );
    await studiedSession(
      h,
      set.id,
      '2026-10-10',
      hour: 10,
      planned: 120,
      studied: 60,
    );
    await h.addTask('Renew library card', estimate: 15, date: '2026-10-12');
    await finishedTasks(
      h,
      suggestion ? 3 : 1,
      studied: 165,
      date: '2026-10-11',
    );
    await finishedTasks(
      h,
      1,
      type: TaskType.reading,
      estimate: 60,
      studied: 50,
      date: '2026-10-08',
    );
  }

  for (final state in ['empty', 'data', 'suggestion']) {
    for (final (name, brightness, width, height) in [
      ('compact_light', Brightness.light, 360.0, 800.0),
      ('compact_dark', Brightness.dark, 360.0, 800.0),
      ('expanded_light', Brightness.light, 1024.0, 768.0),
      ('expanded_dark', Brightness.dark, 1024.0, 768.0),
    ]) {
      testWidgets('Insights $state, $name', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final h = PlanHarness();
        if (state != 'empty') {
          await tester.runAsync(
            () => data(h, suggestion: state == 'suggestion'),
          );
        }
        // The whole page for data: tall enough that nothing is below the fold.
        await pumpInsights(
          tester,
          h,
          width: width,
          height: state != 'data'
              ? height
              : width < 600
              ? 1500
              : 900,
        );
        await expectLater(
          find.byType(SemesterOsApp),
          matchesGoldenFile('insights_${state}_$name.png'),
        );
      });
    }
  }
}
