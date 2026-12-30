import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_scheduler/semester_scheduler.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// The Plan page (no plan, generating, upcoming sessions, banner) and Today
/// with the banner: accessibility guidelines in light and dark, and no
/// overflow or cut-off text at text scale 2.0 on a narrow portrait phone and
/// a landscape phone. The bundled font is loaded so widths are real.
enum _State { noPlan, generating, agenda, planBanner, todayBanner }

String _name(_State s) => switch (s) {
  _State.noPlan => 'Plan, no plan',
  _State.generating => 'Plan, generating',
  _State.agenda => 'Plan, upcoming sessions with "Update plan"',
  _State.planBanner => 'Plan, with the banner',
  _State.todayBanner => 'Today, with the banner',
};

Future<void> _open(
  WidgetTester tester,
  _State state, {
  double width = 400,
  double height = 900,
}) async {
  final h = PlanHarness(now: '2026-10-12 01:00');
  await seedStudent(tester, h);
  final gate = Gate();
  addTearDown(() {
    if (!gate.release.isCompleted) gate.release.complete();
  });
  Future<ScheduleResult> runner(SchedulerInput input) async {
    if (state == _State.generating) await gate.release.future;
    return inlineRunner(input);
  }

  await pumpPlan(
    tester,
    h,
    width: width,
    height: height,
    runner: runner,
    openPlanTab: state != _State.todayBanner,
  );
  switch (state) {
    case _State.noPlan:
      break;
    case _State.generating:
      await tester.tap(appButton(AppButtonKind.filled, PlanCopy.generatePlan));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    case _State.agenda || _State.planBanner:
      await tapPlanAction(tester, PlanCopy.generatePlan);
      final accept = appButton(AppButtonKind.filled, PlanCopy.accept);
      await tester.ensureVisible(accept);
      await tester.pumpAndSettle();
      await tester.tap(accept);
      await tester.pumpAndSettle();
      await letSnackBarExpire(tester);
      if (state == _State.planBanner) {
        await asyncDb(tester, () => h.addTask('Lab report', estimate: 60));
      }
    case _State.todayBanner:
      await asyncDb(tester, () => h.addTask('Lab report', estimate: 60));
  }
  expect(tester.takeException(), isNull, reason: _name(state));
}

void main() {
  setUpAll(loadAppFonts);

  group('accessibility guidelines', () {
    for (final state in _State.values) {
      for (final dark in [false, true]) {
        testWidgets('${_name(state)}, ${dark ? 'dark' : 'light'}', (
          tester,
        ) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          await _open(tester, state);
          final handle = tester.ensureSemantics();
          await expectLater(
            tester,
            meetsGuideline(
              isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
            ),
          );
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }
  });

  group('text scale 2.0', () {
    for (final (w, h) in [(360.0, 800.0), (852.0, 393.0)]) {
      for (final state in _State.values) {
        testWidgets(
          '${_name(state)} at $w x $h: no overflow, nothing cut off',
          (tester) async {
            tester.platformDispatcher.textScaleFactorTestValue = 2.0;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await _open(tester, state, width: w, height: h);
            expect(tester.takeException(), isNull);
            expectNoTruncation(tester);
          },
          variant: bothPlatforms,
        );
      }
    }
  });
}
