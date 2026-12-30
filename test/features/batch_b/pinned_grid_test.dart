import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/onboarding_ui.dart' show tapText;
import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';
import 'support.dart';

/// Where the grid opens, what never moves it, and the pinned days.
void main() {
  double offset(WidgetTester tester) => Scrollable.of(
    tester.element(gridFinder),
    axis: Axis.vertical,
  ).position.pixels;

  Finder inGrid(Finder f) => find.descendant(of: gridFinder, matching: f);

  /// The pinned part of the grid: the day headers (and the bar above them).
  Rect pinned(WidgetTester tester) => tester.getRect(
    find
        .ancestor(
          of: inGrid(find.text('13')),
          matching: find.byType(ColoredBox),
        )
        .first,
  );

  Finder block(String title) => find
      .ancestor(of: inGrid(find.text(title)), matching: find.byType(Material))
      .first;

  /// An early session sets the first hour; "Essay" at 20:00 today.
  Future<PlanHarness> open(
    WidgetTester tester, {
    double width = 1024,
    double height = 768,
    String? late,
    int hour = 20,
    int minutes = 60,
  }) async {
    final h = layoutHarness();
    if (late != null) h.setLocalNow(late, 23, 59);
    await tester.runAsync(() async {
      final t = await h.addTask('Early');
      final e = await h.addTask('Essay');
      await h.addSession(t.id, '2026-10-13', 6, 0);
      await h.addSession(e.id, '2026-10-12', hour, 0, minutes: minutes);
    });
    await pumpPlan(tester, h, width: width, height: height);
    return h;
  }

  Future<void> scrollTo(WidgetTester tester, double to) async {
    Scrollable.of(
      tester.element(gridFinder),
      axis: Axis.vertical,
    ).position.jumpTo(to);
    await tester.pumpAndSettle();
  }

  for (final (width, height) in [
    (700.0, 900.0),
    (1024.0, 768.0),
    (1024.0, 500.0),
    (700.0, 500.0),
  ]) {
    for (final scale in [1.0, 1.29]) {
      testWidgets('opens on it just below the days, $width x $height at '
          '$scale', (tester) async {
        useScale(tester, scale);
        await open(tester, width: width, height: height);
        final rect = tester.getRect(block('Essay'));
        final head = pinned(tester);
        expect(offset(tester), greaterThan(0));
        expect(rect.top, greaterThanOrEqualTo(head.bottom - 1));
        // Least scroll: it sits on the bottom edge of the page.
        final viewport = tester.getRect(find.byType(CustomScrollView).last);
        expect(rect.bottom, closeTo(viewport.bottom, 40));
        expect(inGrid(find.text('13')).hitTestable(), findsOneWidget);
        // The bar stays with the days only where there is height for it.
        final next = find.byTooltip(width < 840 ? 'Next 3 days' : 'Next week');
        expect(
          next.hitTestable(),
          height >= 600 ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);

      testWidgets('the days stay put and nothing goes under them for good, '
          '$width x $height at $scale', (tester) async {
        useScale(tester, scale);
        await open(tester, width: width, height: height);
        final before = pinned(tester);
        await scrollTo(tester, offset(tester) + 150);
        final after = pinned(tester);
        expect(after.height, before.height);
        expect(inGrid(find.text('13')).hitTestable(), findsOneWidget);
        // Asked to show a block it went past (a screen reader, or keyboard
        // focus), the page brings it out below the days.
        tester.renderObject(block('Early')).showOnScreen();
        await tester.pumpAndSettle();
        expect(
          tester.getRect(block('Early')).top,
          greaterThanOrEqualTo(pinned(tester).bottom - 1),
        );
      }, variant: bothPlatforms);
    }
  }

  testWidgets('a block too tall for the page shows its start', (tester) async {
    await open(tester, height: 500, hour: 13, minutes: 480);
    double gap() => tester.getRect(block('Essay')).top - pinned(tester).bottom;
    expect(gap(), inInclusiveRange(-1, 16));
    // From the middle of it, with its title above the days (keyboard focus
    // leaves the page there), asking to see it goes back to its start.
    await scrollTo(tester, offset(tester) + 120);
    expect(gap(), lessThan(-60));
    tester.renderObject(block('Essay')).showOnScreen();
    await tester.pumpAndSettle();
    expect(gap(), inInclusiveRange(-1, 16));
  }, variant: bothPlatforms);

  testWidgets('keyboard focus brings a block out from under the days', (
    tester,
  ) async {
    await open(tester);
    await scrollTo(tester, offset(tester) + 100);
    final ink = find
        .descendant(of: block('Early'), matching: find.byType(InkWell))
        .first;
    Focus.of(
      tester.element(
        find.descendant(of: ink, matching: find.byType(Padding)).first,
      ),
    ).requestFocus();
    await tester.pumpAndSettle();
    expect(
      tester.getRect(block('Early')).top,
      greaterThanOrEqualTo(pinned(tester).bottom - 1),
    );
  }, variant: bothPlatforms);

  testWidgets('the days are read before the sessions', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    // From the top: once scrolled, what went past is above the pinned days.
    await scrollTo(tester, 0);
    final labels = tester.semantics
        .simulatedAccessibilityTraversal()
        .map((n) => n.label)
        .toList();
    final day = labels.indexWhere((l) => l.startsWith('Tue 13 Oct'));
    final session = labels.indexWhere((l) => l.startsWith('Early'));
    expect(day, greaterThanOrEqualTo(0));
    expect(session, greaterThan(day));
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('over the limit is still said once scrolled', (tester) async {
    final h = layoutHarness();
    await tester.runAsync(() async {
      final e = await h.addTask('Essay');
      await h.addSession(e.id, '2026-10-13', 8, 0, minutes: 300);
    });
    await pumpPlan(tester, h, width: 1024, height: 768);
    await scrollTo(tester, 250);
    expect(inGrid(find.text(PlanCopy.overLimitShort)).hitTestable(), findsOne);
  }, variant: bothPlatforms);

  group('nothing but a chosen range moves the grid', () {
    testWidgets('data, the clock, midnight and a review', (tester) async {
      final h = await open(tester, late: '2026-10-12', hour: 23);
      await scrollTo(tester, 40);
      final s = (await tester.runAsync(() => h.addTask('Late')))!;
      await tester.runAsync(() => h.addSession(s.id, '2026-10-13', 22, 0));
      await tester.pumpAndSettle();
      expect(offset(tester), 40);
      h.setLocalNow('2026-10-13', 0, 1);
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(offset(tester), 40);
      await scrollTo(tester, 0);
      await tapPlanAction(tester, PlanCopy.updatePlan);
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      // Closing the panel rebuilds the grid from nothing.
      await tapText(tester, PlanCopy.reject);
      expect(find.text(PlanCopy.reviewTitle), findsNothing);
      expect(offset(tester), 0);
    }, variant: bothPlatforms);

    testWidgets('a new session today after the first look', (tester) async {
      final h = await open(tester, hour: 7);
      final s = (await tester.runAsync(() => h.addTask('Late')))!;
      await tester.runAsync(() => h.addSession(s.id, '2026-10-12', 22, 0));
      await tester.pumpAndSettle();
      expect(offset(tester), 0);
    }, variant: bothPlatforms);

    testWidgets('rotation and a layout change', (tester) async {
      await open(tester, width: 1024, height: 768);
      await scrollTo(tester, 0);
      for (final size in [
        const Size(700, 900),
        const Size(390, 800),
        const Size(1024, 768),
      ]) {
        resizeWindow(tester, size);
        await tester.pumpAndSettle();
        if (gridFinder.evaluate().isNotEmpty) expect(offset(tester), 0);
      }
    }, variant: bothPlatforms);

    testWidgets('the student\'s own Next and Today do', (tester) async {
      await open(tester);
      await scrollTo(tester, 0);
      await tester.tap(find.byTooltip('Next week'));
      await tester.pumpAndSettle();
      expect(offset(tester), 0);
      await tester.tap(appButton(AppButtonKind.text, PlanCopy.todayButton));
      await tester.pumpAndSettle();
      expect(tester.getRect(block('Essay')).bottom, lessThanOrEqualTo(768));
      expect(offset(tester), greaterThan(0));
    }, variant: bothPlatforms);

    testWidgets('a finished one does not', (tester) async {
      final h = layoutHarness();
      await tester.runAsync(() async {
        final e = await h.addTask('Essay');
        final t = await h.addTask('Early');
        await h.addSession(t.id, '2026-10-13', 6, 0);
        await h.addSession(
          e.id,
          '2026-10-12',
          20,
          0,
          status: SessionStatus.completed,
          actualMinutes: 0,
        );
      });
      await pumpPlan(tester, h, width: 1024, height: 768);
      expect(offset(tester), 0);
    }, variant: bothPlatforms);
  });
}
