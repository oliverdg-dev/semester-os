import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/zone_converter.dart';

import '../../support/fake_zones.dart';
import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';

import '../../support/ui_helpers.dart';

/// The Plan opens with the session that happens next in view: not a parked one
/// (drawn where it was started), and clear of the system's bottom inset.
void main() {
  setUpAll(loadAppFonts);

  const inset = 24.0;

  double offset(WidgetTester tester) => Scrollable.of(
    tester.element(gridFinder),
    axis: Axis.vertical,
  ).position.pixels;

  Finder block(String title) => find
      .ancestor(
        of: find.descendant(of: gridFinder, matching: find.text(title)),
        matching: find.byType(Material),
      )
      .first;

  Future<void> open(
    WidgetTester tester,
    PlanHarness h, {
    required double width,
    required double height,
    double scale = 1,
  }) async {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const padding = FakeViewPadding(top: inset, bottom: inset);
    tester.view.padding = padding;
    tester.view.viewPadding = padding;
    await pumpPlan(tester, h, width: width, height: height);
    // Unmounted before the database closes, or a failure hangs the run.
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  /// Today holds what [now] leaves: "Next" at [next], after a morning session
  /// that sets the first hour, a done one and, with [parked], one of
  /// tomorrow's that was started today at [parked] and switched away from.
  Future<PlanHarness> seed(
    WidgetTester tester, {
    required int now,
    (int, int)? next,
    (int, int)? parked,
    String day = '2026-10-12',
    String tomorrow = '2026-10-13',
    OffsetZoneConverter Function() zone = manila,
  }) async {
    final h = PlanHarness(zone: zone());
    h.setLocalNow(day, now ~/ 60, now % 60);
    await tester.runAsync(() async {
      final early = await h.addTask('Early', date: '2026-12-01');
      await h.addSession(
        early.id,
        day,
        6,
        0,
        status: SessionStatus.completed,
        actualMinutes: 60,
      );
      if (next case (final hour, final minute)) {
        final t = await h.addTask('Next', date: '2026-12-01');
        await h.addSession(t.id, day, hour, minute, minutes: 50);
      }
      if (parked case (final hour, final minute)) {
        final t = await h.addTask('Parked', date: '2026-12-01');
        await h.addSession(
          t.id,
          tomorrow,
          18,
          0,
          minutes: 50,
          pinned: true,
          startedAt: h.instant(day, hour, minute),
          accumulatedSeconds: 600,
        );
      }
    });
    return h;
  }

  void expectInView(WidgetTester tester) {
    final rect = tester.getRect(block('Next'));
    final viewport = tester.getRect(find.byType(CustomScrollView).last);
    final pinned = tester.getRect(
      find
          .ancestor(
            of: find.descendant(of: gridFinder, matching: find.text('12')),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(rect.top, greaterThanOrEqualTo(pinned.bottom - 1));
    expect(
      rect.bottom,
      lessThanOrEqualTo(
        (viewport.bottom < tester.view.physicalSize.height - inset
                ? viewport.bottom
                : tester.view.physicalSize.height - inset) +
            1,
      ),
    );
  }

  for (final (width, height) in [
    (1280.0, 800.0),
    (1024.0, 768.0),
    (1180.0, 820.0),
    (800.0, 1280.0),
  ]) {
    for (final (name, now, next, parked) in [
      ('early', 7 * 60, (8, 0), null),
      ('midday', 12 * 60, (13, 0), null),
      ('late', 21 * 60 + 22, (21, 45), null),
      ('late, parked earlier', 21 * 60 + 22, (21, 45), (20, 53)),
    ]) {
      testWidgets('$name, $width x $height', (tester) async {
        final h = await seed(tester, now: now, next: next, parked: parked);
        await open(tester, h, width: width, height: height);
        expectInView(tester);
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }

    testWidgets('nothing left today opens at the top, $width x $height', (
      tester,
    ) async {
      final h = await seed(tester, now: 23 * 60 + 30, next: (21, 45));
      await open(tester, h, width: width, height: height);
      expect(offset(tester), 0);
    }, variant: bothPlatforms);

    testWidgets('a parked session alone is not opened on, $width x $height', (
      tester,
    ) async {
      final h = await seed(tester, now: 21 * 60 + 22, parked: (20, 53));
      await open(tester, h, width: width, height: height);
      expect(offset(tester), 0);
    }, variant: bothPlatforms);

    // At 1.3 the Plan is the agenda: the next session is on screen unscrolled.
    testWidgets('at 1.3 the agenda shows it, $width x $height', (tester) async {
      final h = await seed(
        tester,
        now: 21 * 60 + 22,
        next: (21, 45),
        parked: (20, 53),
      );
      await open(tester, h, width: width, height: height, scale: 1.3);
      expect(gridFinder, findsNothing);
      expect(find.textContaining('21:45').hitTestable(), findsOneWidget);
    }, variant: bothPlatforms);
  }

  // Spring forward in New York: 02:00 is skipped on Sunday 8 March 2026.
  for (final (width, height) in [(1280.0, 800.0), (800.0, 1280.0)]) {
    testWidgets('a DST day, $width x $height', (tester) async {
      final h = await seed(
        tester,
        now: 21 * 60 + 22,
        next: (21, 45),
        parked: (20, 53),
        day: '2026-03-08',
        tomorrow: '2026-03-09',
        zone: newYork,
      );
      await open(tester, h, width: width, height: height);
      final rect = tester.getRect(block('Next'));
      expect(rect.bottom, lessThanOrEqualTo(height - inset + 1));
      expect(rect.top, greaterThan(inset));
      expect(block('Next').hitTestable(), findsOneWidget);
    }, variant: bothPlatforms);
  }

  // The opening scroll is used up: nothing that rebuilds the grid repeats it.
  testWidgets('a tick and a write do not scroll again', (tester) async {
    final h = await seed(tester, now: 21 * 60 + 22, next: (21, 45));
    await open(tester, h, width: 1024, height: 768);
    final position = Scrollable.of(
      tester.element(gridFinder),
      axis: Axis.vertical,
    ).position;
    expect(position.pixels, greaterThan(0));
    position.jumpTo(0);
    await tester.pumpAndSettle();

    h.advance(const Duration(minutes: 40));
    await tester.pump(const Duration(minutes: 40));
    await tester.pumpAndSettle();
    expect(offset(tester), 0, reason: 'after the next session began');

    // One transaction: two writes apart deadlock under a mounted screen.
    await tester.runAsync(
      () => h.db.transaction(() async {
        final t = await h.addTask('Later', date: '2026-12-01');
        await h.addSession(t.id, '2026-10-12', 23, 0, minutes: 30);
      }),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: gridFinder, matching: find.text('Later')),
      findsWidgets,
    );
    expect(offset(tester), 0, reason: 'after a write');
  }, variant: bothPlatforms);
}
