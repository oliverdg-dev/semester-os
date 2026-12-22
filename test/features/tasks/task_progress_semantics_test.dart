import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/features/tasks/domain/task_progress.dart';
import 'package:semester_os/features/tasks/presentation/widgets/task_progress_view.dart';

import '../../support/ui_helpers.dart';

void main() {
  for (final (tracked, percent) in [(0, 0), (30, 25), (200, 100)]) {
    testWidgets('the progress bar speaks $percent percent', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: TaskProgressView(
              progress: TaskProgress(
                trackedMinutes: tracked,
                estimatedMinutes: 120,
              ),
              alwaysShowTracked: true,
            ),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('^Studied '))),
        isSemantics(value: '$percent percent'),
      );
      handle.dispose();
    }, variant: bothPlatforms);
  }
}
