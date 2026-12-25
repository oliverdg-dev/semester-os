import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/widgets/attention_banner.dart';
import 'package:semester_os/features/planner/presentation/plan_agenda.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_extras.dart';
import 'package:semester_os/features/planner/presentation/plan_strip.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// The time grids use the whole window; only reading layouts are capped at
/// [Space.maxContentWidth] (RESPONSIVE_DESIGN §1, §2).
void main() {
  setUpAll(loadAppFonts);

  final columns = find.byWidgetPredicate(
    (w) => w.runtimeType.toString() == '_DayColumn',
  );

  Future<PlanHarness> open(
    WidgetTester tester, {
    required double width,
    double height = 2400,
    double scale = 1.0,
  }) async {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = layoutHarness();
    await seedWeek(tester, h);
    await pumpPlan(tester, h, width: width, height: height);
    return h;
  }

  /// Left and right edge of the Plan page's content: its pane (beside the
  /// rail or drawer on Android) less the gutter.
  (double, double) edges(WidgetTester tester, double width) {
    final pane = tester.getRect(find.byType(CustomScrollView));
    expect(pane.right, width);
    final gutter = isIos || width < 600 ? Space.gutterCompact : Space.xl;
    return (pane.left + gutter, pane.right - gutter);
  }

  void expectSpans(WidgetTester tester, Finder f, (double, double) e) {
    final r = tester.getRect(f);
    expect(r.left, closeTo(e.$1, 0.01), reason: '$f left');
    expect(r.right, closeTo(e.$2, 0.01), reason: '$f right');
  }

  /// Day columns: [days] of them, equally wide, from the hour axis to the
  /// right edge (short of the tray on expanded windows).
  void expectGrid(WidgetTester tester, double width, {required int days}) {
    final (left, right) = edges(tester, width);
    expect(columns, findsNWidgets(days));
    final rects = [
      for (var i = 0; i < days; i++) tester.getRect(columns.at(i)),
    ];
    final tray = days == 7 ? 200 + Space.lg : 0;
    expect(rects.first.left, closeTo(left + 48, 0.01));
    // A week narrower than seven 48 dp lanes (the Android drawer at 840)
    // scrolls sideways by design, so its last column ends past the tray.
    final room = right - tray - left - 48;
    expect(
      rects.last.right,
      closeTo(left + 48 + math.max(room, days * Space.minTarget), 0.01),
    );
    for (final r in rects) {
      expect(r.width, closeTo(rects.first.width, 0.01));
    }
  }

  for (final width in [700.0, 820.0, 839.0, 840.0, 1024.0]) {
    final days = width < 840 ? 3 : 7;
    testWidgets('at $width the grid reaches the right gutter and its siblings '
        'line up', (tester) async {
      final h = await open(tester, width: width);
      // A change after the last accepted plan raises the banner.
      await tester.runAsync(() => h.addTask('Quiz', estimate: 30));
      await tester.pumpAndSettle();

      expectGrid(tester, width, days: days);
      final e = edges(tester, width);
      expectSpans(tester, find.byType(AttentionBanner), e);
      expectSpans(tester, find.byType(PlanRangeBar), e);
      expectSpans(tester, find.byType(MissedHistoryGroup), e);
      final tray = tester.getRect(find.byType(UnscheduledTray));
      expect(tray.right, closeTo(e.$2, 0.01));
      if (days == 3) expect(tray.left, closeTo(e.$1, 0.01));
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  }

  testWidgets('a short medium window: the unpinned range bar spans too', (
    tester,
  ) async {
    await open(tester, width: 820, height: 500);
    // The grid opens on today's session, which scrolls the bar away.
    expectSpans(
      tester,
      find.byType(PlanRangeBar, skipOffstage: false),
      edges(tester, 820),
    );
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  for (final width in [700.0, 820.0, 839.0, 840.0, 1024.0]) {
    testWidgets('at $width text 1.29 keeps the full grid, exactly 1.3 the '
        'capped agenda', (tester) async {
      await open(tester, width: width, scale: 1.29);
      expectGrid(tester, width, days: width < 840 ? 3 : 7);
      expect(tester.takeException(), isNull);

      await open(tester, width: width, scale: 1.3);
      expect(columns, findsNothing);
      final (left, right) = edges(tester, width);
      final day = tester.getRect(find.byType(PlanAgendaDay).first);
      expect(day.left, closeTo(left, 0.01));
      expect(
        day.width,
        closeTo((right - left).clamp(0, Space.maxContentWidth), 0.01),
      );
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  }

  testWidgets('no plan ahead: the empty state starts on the grid\'s edge', (
    tester,
  ) async {
    final h = layoutHarness();
    final ids = await seedStudent(tester, h);
    await tester.runAsync(() => h.addSession(ids.essay, '2026-10-12', 6, 0));
    await pumpPlan(tester, h, width: 820, height: 1180);
    final e = edges(tester, 820);
    expect(
      tester.getRect(find.text(PlanCopy.noPlanHeadline)).left,
      closeTo(e.$1, 0.01),
    );
    expectSpans(tester, find.byType(PlanRangeBar), e);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets('a failed generation above the grid does not overflow', (
    tester,
  ) async {
    final h = layoutHarness();
    await seedWeek(tester, h);
    await pumpPlan(
      tester,
      h,
      width: 820,
      height: 1180,
      runner: (_) async => throw StateError('planted'),
    );
    await tapPlanAction(tester, PlanCopy.updatePlan);
    expect(find.textContaining('Error code'), findsOneWidget);
    expect(columns, findsNWidgets(3));
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets('the review panel keeps the page compact and clean', (
    tester,
  ) async {
    final h = await open(tester, width: 1024, height: 900);
    await presentProposal(tester, handmadeProposal(zone: h.zone));
    expect(columns, findsNothing);
    expect(stripFinder, findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets('1024 to 820 to 1024 keeps the focus day and fills each width', (
    tester,
  ) async {
    await open(tester, width: 1024, height: 1180);
    await tester.tap(find.byTooltip('Next week'));
    await tester.pumpAndSettle();
    for (final (width, days, title) in [
      (820.0, 3, 'Mon 19 Oct to Wed 21 Oct'),
      (1024.0, 7, 'Mon 19 Oct to Sun 25 Oct'),
    ]) {
      resizeWindow(tester, Size(width, 1180));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expectGrid(tester, width, days: days);
      expect(tester.takeException(), isNull);
    }
  }, variant: bothPlatforms);
}
