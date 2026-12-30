import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// A parked session's end passing while Today or the Plan is open: its
/// remaining work turns "not planned", and it still reads as paused.
void main() {
  const overdue = '1 task is overdue';
  final notPlanned = find.text(PlanCopy.notPlanned(50));

  /// "Essay" (60 min, overdue) with a parked session, 10 studied, that runs
  /// 14:01 to 15:01. The harness clock reads 15:00 in Manila.
  Future<PlanHarness> parkedEndingInAMinute(WidgetTester tester) async {
    final h = todayHarness();
    await seed(tester, () async {
      await h.addDailyWindow(16 * 60, 21 * 60);
      final task = await h.addTask('Essay', estimate: 60, date: '2026-10-12');
      await h.addSession(
        task.id,
        '2026-10-13',
        14,
        1,
        pinned: true,
        startedAt: h.instant('2026-10-13', 14, 1),
        accumulatedSeconds: 600,
      );
    });
    return h;
  }

  testWidgets('Today: the overdue banner appears at the end minute, beside '
      'the paused block, with nothing called missed', (tester) async {
    final h = await parkedEndingInAMinute(tester);
    await pumpToday(tester, h);
    expect(find.text(overdue), findsNothing);

    await elapse(
      tester,
      h,
      const Duration(seconds: 59),
      step: const Duration(seconds: 59),
    );
    expect(find.text(overdue), findsNothing);

    await elapse(tester, h, const Duration(seconds: 1));
    await settleUi(tester);
    expect(find.text(overdue), findsOneWidget);

    await elapse(tester, h, const Duration(seconds: 1));
    await settleUi(tester);
    expect(find.text('Paused: Essay'), findsOneWidget);
    expect(find.text('10 m so far'), findsOneWidget);
    expect(blockText('Resume'), findsOneWidget);
    expect(find.text(overdue), findsOneWidget);
    expect(find.textContaining('Missed'), findsNothing);
    expect(find.text(PlanCopy.attentionTitle), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('Plan: the work is listed as not planned from the end minute, '
      'and no attention banner is raised', (tester) async {
    final h = await parkedEndingInAMinute(tester);
    await pumpPlan(tester, h, height: 1600);
    expect(notPlanned, findsNothing);

    await elapse(
      tester,
      h,
      const Duration(minutes: 1),
      step: const Duration(minutes: 1),
    );
    await settleUi(tester);
    expect(notPlanned, findsOneWidget);

    await elapse(tester, h, const Duration(seconds: 1));
    await settleUi(tester);
    expect(find.text('Paused'), findsOneWidget);
    expect(notPlanned, findsOneWidget);
    expect(find.textContaining('Missed'), findsNothing);
    expect(find.text(PlanCopy.attentionTitle), findsNothing);
  }, variant: bothPlatforms);

  for (final width in [360.0, 390.0, 700.0, 1024.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('Plan after the end at $width wide, text $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = await parkedEndingInAMinute(tester);
        h.advance(const Duration(minutes: 2));
        await pumpPlan(tester, h, width: width, height: 2000);
        expect(tester.takeException(), isNull);
        expect(notPlanned, findsOneWidget);
        expect(find.textContaining('Missed'), findsNothing);
      }, variant: bothPlatforms);
    }
  }
}
