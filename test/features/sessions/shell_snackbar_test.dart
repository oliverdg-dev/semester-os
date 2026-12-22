import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/planner/presentation/plan_screen.dart';

import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// One messenger per shell: a snackbar raised from any context (around the
/// shell, in the shell, in a page) lands in the same Scaffold, above the mini
/// session bar, with the page ending above it, and never over the navigation.
void main() {
  for (final session in [true, false]) {
    for (final scale in [1.0, 2.0]) {
      for (final (w, hh) in [
        (360.0, 640.0),
        (852.0, 393.0),
        (700.0, 900.0),
        (1024.0, 768.0),
      ]) {
        for (final from in ['the shell', 'a page']) {
          testWidgets('from $from at $w x $hh, scale $scale, '
              '${session ? 'with' : 'without'} a session', (tester) async {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            final h = todayHarness();
            final task = await seedEssay(tester, h);
            if (session) await runningSession(tester, h, task);
            await pumpToday(tester, h, width: w, height: hh);
            // Today hides the bar; the Plan tab carries it.
            await goToTab(tester, 'Plan');
            final page = find
                .descendant(
                  of: find.byType(SnackBarReflow),
                  matching: find.byType(Scrollable),
                )
                .first;
            final pageBottomBefore = tester.getRect(page).bottom;

            final origin = from == 'the shell'
                ? find.byType(AdaptiveShell)
                : find.byType(PlanScreen);
            showConfirmationSnackBar(tester.element(origin), 'Saved');
            await settleUi(tester);

            expect(find.byType(SnackBar), findsOneWidget);
            final snack = tester.getRect(find.byType(SnackBar));
            expect(
              tester.getRect(page).bottom,
              lessThanOrEqualTo(snack.top + 0.5),
              reason: 'the page ends above the snackbar',
            );
            expect(
              tester.getRect(page).bottom,
              lessThan(pageBottomBefore),
              reason: 'and was reflowed',
            );
            if (session) {
              expect(barText('Pause'), findsOneWidget, reason: 'one bar');
              final bar = tester.getRect(miniBar);
              expect(
                snack.bottom,
                lessThanOrEqualTo(bar.top + 0.5),
                reason: 'snackbar $snack above the bar $bar',
              );
            }
            expect(
              find.byType(SnackBar),
              findsOneWidget,
              reason: 'no second copy',
            );
            expect(tester.takeException(), isNull);
          }, variant: bothPlatforms);
        }
      }
    }
  }
}
