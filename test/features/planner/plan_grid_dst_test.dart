import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_zones.dart';
import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// The 7-day grid on daylight-saving days (New York): a block is as tall as
/// the real time of its session, and starts at the wall-clock minute a clock
/// on the wall shows.
void main() {
  setUpAll(loadAppFonts);

  const pxPerMinute = 64 / 60;

  Future<PlanHarness> openWeek(
    WidgetTester tester,
    String now,
    Future<void> Function(PlanHarness h, String task) seed,
  ) async {
    final h = PlanHarness(now: now, zone: newYork());
    final ids = await seedStudent(tester, h);
    await tester.runAsync(() => seed(h, ids.essay));
    await pumpPlan(tester, h, width: 1024, height: 900);
    return h;
  }

  /// The block labelled [label]: its rectangle.
  Rect block(WidgetTester tester, String label) =>
      tester.getRect(find.bySemanticsLabel(RegExp('^$label')));

  testWidgets('spring forward (8 Mar 2026): 01:30 to 03:30 is one real hour, '
      '03:30 to 06:00 two and a half', (tester) async {
    final handle = tester.ensureSemantics();
    await openWeek(tester, '2026-03-07 15:00', (h, task) async {
      await h.addSession(task, '2026-03-08', 1, 30);
      await h.addSession(task, '2026-03-08', 3, 30, minutes: 150);
    });
    expect(find.bySemanticsLabel(RegExp('^Sun 8 Mar')), findsOneWidget);
    final across = block(tester, 'Essay, Sun 8 Mar, 01:30 to 03:30');
    final after = block(tester, 'Essay, Sun 8 Mar, 03:30 to 06:00');
    expect(across.height, closeTo(60 * pxPerMinute, 0.5));
    expect(after.height, closeTo(150 * pxPerMinute, 0.5));
    // Tops follow the wall clock: 03:30 is two wall hours below 01:30.
    expect(after.top - across.top, closeTo(120 * pxPerMinute, 0.5));
    expect(tester.takeException(), isNull);
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('fall back (1 Nov 2026): 00:30 to 03:00 is three and a half real '
      'hours', (tester) async {
    final handle = tester.ensureSemantics();
    await openWeek(tester, '2026-10-31 15:00', (h, task) async {
      await h.addSession(task, '2026-11-01', 0, 30, minutes: 210);
      await h.addSession(task, '2026-11-01', 9, 0);
    });
    expect(find.bySemanticsLabel(RegExp('^Sun 1 Nov')), findsOneWidget);
    final long = block(tester, 'Essay, Sun 1 Nov, 00:30 to 03:00');
    final nine = block(tester, 'Essay, Sun 1 Nov, 09:00 to 10:00');
    expect(long.height, closeTo(210 * pxPerMinute, 0.5));
    expect(nine.height, closeTo(60 * pxPerMinute, 0.5));
    expect(tester.takeException(), isNull);
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('a session across a DST midnight shows a part on each day', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await openWeek(tester, '2026-10-30 15:00', (h, task) async {
      // 23:00 on Sat 31 Oct to 01:00 EST on Sun 1 Nov: three real hours.
      await h.addSession(task, '2026-10-31', 23, 0, minutes: 180);
    });
    final parts = find.bySemanticsLabel(
      RegExp('^Essay, Sat 31 Oct, 23:00 to 01:00 the next day'),
    );
    expect(parts, findsNWidgets(2));
    final heights = [
      for (final e in parts.evaluate())
        tester.getRect(find.byWidget(e.widget)).height,
    ]..sort();
    // Saturday's part is the hour to midnight (drawn at least 45 minutes,
    // here 60); Sunday's the two hours after it.
    expect(heights.first, closeTo(60 * pxPerMinute, 0.5));
    expect(heights.last, closeTo(120 * pxPerMinute, 0.5));
    handle.dispose();
  }, variant: bothPlatforms);
}
