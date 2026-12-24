import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/planner/presentation/plan_strip.dart';
import 'package:semester_os/features/tasks/presentation/master_detail.dart';

import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/review_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// Small visual findings of the Phase 6 pass: things that must not rest on a
/// color, or vanish into the surface under them.
void main() {
  for (final dark in [false, true]) {
    testWidgets('the selected row keeps its progress track, '
        '${dark ? 'dark' : 'light'}', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final h = layoutHarness();
      final ids = await seedWeek(tester, h);
      await tester.runAsync(
        () => h.addSession(
          ids.essay,
          '2026-10-10',
          9,
          0,
          status: SessionStatus.completed,
          startedAt: h.instant('2026-10-10', 9),
          endedAt: h.instant('2026-10-10', 10),
          actualMinutes: 30,
        ),
      );
      await pumpPlan(tester, h, width: 1024, height: 900, openPlanTab: false);
      await goToTab(tester, 'Tasks');
      Color track() {
        final bar = find.descendant(
          of: find.ancestor(
            of: find.text('Essay').first,
            matching: find.byType(SelectableRow),
          ),
          matching: find.byType(LinearProgressIndicator),
        );
        return tester.widget<LinearProgressIndicator>(bar).backgroundColor!;
      }

      final plain = track();
      await tester.tap(find.text('Essay').first);
      await tester.pumpAndSettle();
      final fill = Theme.of(tester.element(find.byType(SelectableRow).first))
          .colorScheme
          .surfaceContainerHighest;
      expect(plain, fill, reason: 'the track elsewhere');
      expect(track(), isNot(fill), reason: 'on the selected row');
    }, variant: bothPlatforms);
  }

  testWidgets('an over-limit day breaks its load bar, a full one does not', (
    tester,
  ) async {
    final h = layoutHarness();
    final ids = await seedStudent(tester, h);
    await tester.runAsync(() async {
      // Exactly the 240 minute limit, then one over.
      await h.addSession(ids.essay, '2026-10-13', 8, 0, minutes: 240);
      await h.addSession(ids.essay, '2026-10-14', 8, 0, minutes: 241);
    });
    await pumpPlan(tester, h, width: 360, height: 800);
    Finder breaks(String day) => find.descendant(
      of: find.ancestor(of: find.text(day), matching: find.byType(InkWell)),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.foregroundPainter != null,
      ),
    );
    expect(find.byType(DayStrip), findsOneWidget);
    expect(breaks('13'), findsNothing);
    expect(breaks('14'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('the weekly review\'s pinned action has an edge above it', (
    tester,
  ) async {
    final h = todayHarness();
    await tester.runAsync(() => seedReview(h));
    await pumpHome(tester, h, width: 390, height: 844);
    final open = find.text('Open review');
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    final button = find.text('Plan this week');
    final edge = find.ancestor(
      of: button,
      matching: find.byWidgetPredicate((w) {
        if (w is! DecoratedBox || w.decoration is! BoxDecoration) return false;
        final border = (w.decoration as BoxDecoration).border;
        return border is Border && border.top.width > 0;
      }),
    );
    expect(edge, findsOneWidget);
    // Room between the edge and the first line of the bar.
    final top = tester.getTopLeft(edge).dy;
    final first = tester.getTopLeft(find.textContaining('Plans ')).dy;
    expect(first - top, greaterThanOrEqualTo(8));
  }, variant: bothPlatforms);
}
