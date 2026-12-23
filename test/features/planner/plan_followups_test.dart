import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/planner/presentation/plan_agenda.dart';
import 'package:semester_os/features/planner/presentation/plan_extras.dart';
import 'package:semester_os/features/planner/presentation/plan_grid.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

double _luminance(Color c) => c.computeLuminance();

double _contrast(Color a, Color b) {
  final hi = math.max(_luminance(a), _luminance(b));
  final lo = math.min(_luminance(a), _luminance(b));
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  setUpAll(loadAppFonts);

  group('day strip load bars', () {
    /// The rendered fill of the chip labelled [chip]: its size and colours.
    ({Size fill, Color fillColor, Color trackColor}) bar(
      WidgetTester tester,
      String chip,
    ) {
      final box = find.descendant(
        of: find.bySemanticsLabel(RegExp('^$chip')),
        matching: find.byType(FractionallySizedBox),
      );
      DecoratedBox deco(Finder f) => tester.widget<DecoratedBox>(f.first);
      Color colorOf(DecoratedBox d) => (d.decoration as BoxDecoration).color!;
      final fill = find.descendant(
        of: box,
        matching: find.byType(DecoratedBox),
      );
      final track = find.ancestor(of: box, matching: find.byType(DecoratedBox));
      return (
        fill: tester.getSize(fill.first),
        fillColor: colorOf(deco(fill)),
        trackColor: colorOf(deco(track)),
      );
    }

    // The rule (UX_FLOWS §6): a day's load is the planned minutes of its
    // sessions that are not ad-hoc, skipped or missed (the "planned" of
    // Today's progress line): planned, paused, active, parked and completed
    // sessions count their planned length.
    testWidgets('paused, parked, planned, completed and "Study now" count; '
        'skipped and missed do not', (tester) async {
      final handle = tester.ensureSemantics();
      final h = layoutHarness();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() async {
        // Tue: a paused 18:00-18:50 and a planned 19:00-19:50: 100 minutes.
        await h.addSession(
          ids.essay,
          '2026-10-13',
          18,
          0,
          minutes: 50,
          status: SessionStatus.paused,
          startedAt: h.instant('2026-10-13', 18, 0),
          accumulatedSeconds: 300,
        );
        await h.addSession(ids.essay, '2026-10-13', 19, 0, minutes: 50);
        // Wed: one planned 20 minutes.
        await h.addSession(ids.reading, '2026-10-14', 20, 0, minutes: 20);
        // Mon (today, 09:00): completed (25 studied) + parked 30 + "Study
        // now" 90; skipped and missed do not. The paused one stays on Tue,
        // where its block is.
        await h.addSession(
          ids.essay,
          '2026-10-12',
          7,
          0,
          minutes: 30,
          status: SessionStatus.completed,
          startedAt: h.instant('2026-10-12', 7, 0),
          actualMinutes: 25,
        );
        await h.addSession(
          ids.essay,
          '2026-10-12',
          10,
          0,
          minutes: 30,
          startedAt: h.instant('2026-10-12', 8, 0),
          accumulatedSeconds: 300,
        );
        await h.addSession(
          ids.essay,
          '2026-10-12',
          7,
          30,
          minutes: 60,
          status: SessionStatus.skipped,
          startedAt: h.instant('2026-10-12', 7, 30),
          actualMinutes: 0,
        );
        await h.addSession(ids.essay, '2026-10-12', 5, 0, minutes: 45);
        await h.addSession(
          ids.essay,
          '2026-10-12',
          15,
          0,
          minutes: 90,
          adHoc: true,
        );
      });
      await pumpPlan(tester, h, width: 360, height: 800);
      // The daily limit is 240 minutes and the bar is 24 x 8 dp.
      for (final (chip, minutes) in [
        ('Tue 13 Oct', 100),
        ('Wed 14 Oct', 20),
        ('Mon 12 Oct', 145),
        ('Thu 15 Oct', 0),
      ]) {
        final b = bar(tester, chip);
        expect(b.fill.height, 8, reason: '$chip has a visible fill');
        expect(b.fill.width, closeTo(24 * minutes / 240, 0.01), reason: chip);
      }
      handle.dispose();
    }, variant: bothPlatforms);

    for (final dark in [false, true]) {
      testWidgets(
        'the fill stands out from the track, ${dark ? 'dark' : 'light'}',
        (tester) async {
          final handle = tester.ensureSemantics();
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final h = layoutHarness();
          final ids = await seedStudent(tester, h);
          await tester.runAsync(() async {
            await h.addSession(ids.essay, '2026-10-13', 18, 0, minutes: 100);
            // Over the 240 minute limit: the indigo fill.
            await h.addSession(ids.essay, '2026-10-14', 8, 0, minutes: 200);
            await h.addSession(ids.essay, '2026-10-14', 12, 0, minutes: 100);
          });
          await pumpPlan(tester, h, width: 360, height: 800);
          for (final chip in ['Tue 13 Oct', 'Wed 14 Oct']) {
            final b = bar(tester, chip);
            expect(
              _contrast(b.fillColor, b.trackColor),
              greaterThanOrEqualTo(3),
              reason: chip,
            );
          }
          handle.dispose();
        },
        variant: bothPlatforms,
      );
    }
  });

  group('overlapping lanes keep 48 dp', () {
    /// [k] sessions that overlap each other on every day of the week.
    Future<PlanHarness> openOverlaps(
      WidgetTester tester,
      int k,
      double w,
      double hh,
    ) async {
      final h = layoutHarness();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() async {
        for (var d = 12; d <= 18; d++) {
          for (var i = 0; i < k; i++) {
            await h.addSession(ids.essay, '2026-10-$d', 16, i * 10);
          }
        }
      });
      await pumpPlan(tester, h, width: w, height: hh);
      return h;
    }

    for (final k in [2, 3, 4]) {
      for (final (w, hh) in [(1024.0, 768.0), (700.0, 900.0)]) {
        testWidgets('$k lanes at ${w}x$hh: every block is at least 48 dp wide, '
            'nothing overflows', (tester) async {
          final handle = tester.ensureSemantics();
          await openOverlaps(tester, k, w, hh);
          expect(tester.takeException(), isNull);
          final blocks = find.bySemanticsLabel(RegExp('^Essay, '));
          expect(blocks, findsWidgets);
          for (final e in blocks.evaluate()) {
            final r = tester.getRect(find.byWidget(e.widget));
            expect(r.width, greaterThanOrEqualTo(Space.minTarget - 0.01));
            expect(r.height, greaterThanOrEqualTo(Space.minTarget - 0.01));
          }
          handle.dispose();
        }, variant: bothPlatforms);

        testWidgets('$k lanes at ${w}x$hh: tap target guidelines', (
          tester,
        ) async {
          final handle = tester.ensureSemantics();
          await openOverlaps(tester, k, w, 1800);
          await expectLater(
            tester,
            meetsGuideline(
              isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
            ),
          );
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }

    testWidgets('a week that fits does not scroll sideways', (tester) async {
      await openOverlaps(tester, 1, 1024, 768);
      expect(
        find.descendant(
          of: find.byType(PlanTimeGrid),
          matching: find.byType(SingleChildScrollView),
        ),
        findsNothing,
      );
    }, variant: bothPlatforms);

    testWidgets('a week that does not fit scrolls sideways and the last block '
        'can be reached', (tester) async {
      await openOverlaps(tester, 4, 1024, 768);
      final scroll = find.descendant(
        of: find.byType(PlanTimeGrid),
        matching: find.byType(SingleChildScrollView),
      );
      // The pinned days and the hours under them.
      expect(scroll, findsNWidgets(2));
      final last = find.bySemanticsLabel(RegExp('^Essay, Sun 18 Oct, 16:30'));
      final handle = tester.ensureSemantics();
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      // The days followed the hours sideways: Sunday sits over its column.
      final sunday = tester.getRect(
        find.descendant(
          of: find.byType(PlanTimeGrid),
          matching: find.text('18'),
        ),
      );
      final block = tester.getRect(last);
      final positions = [
        for (final view in tester.widgetList<SingleChildScrollView>(scroll))
          view.controller!.offset,
      ];
      expect(positions.first, positions.last);
      expect(positions.first, greaterThan(0));
      expect((sunday.center.dx - block.center.dx).abs(), lessThan(200));
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.byType(SessionDetailScreen), findsOneWidget);
      handle.dispose();
    }, variant: bothPlatforms);
  });

  group('missed history leaves out finished tasks', () {
    testWidgets('a missed session of a completed task is not listed', (
      tester,
    ) async {
      final h = layoutHarness();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() async {
        await h.addSession(ids.essay, '2026-10-12', 6, 0); // missed
        await h.addSession(ids.reading, '2026-10-13', 16, 0);
        await h.tasks.complete(ids.essay);
      });
      await pumpPlan(tester, h, width: 360, height: 800);
      expect(find.byType(MissedHistoryGroup), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('while one of an open task is', (tester) async {
      final h = layoutHarness();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() async {
        await h.addSession(ids.essay, '2026-10-12', 6, 0);
        await h.addSession(ids.reading, '2026-10-12', 6, 0);
        await h.tasks.complete(ids.essay);
      });
      // Tall: the unplanned work sits above the missed history.
      await pumpPlan(tester, h, width: 360, height: 1400);
      expect(find.text('Missed · 1 session'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('one day rule for the agenda and the grid', () {
    /// Planned Tue 13 16:00-17:00, but studied from Wed 14 10:05 (parked).
    Future<PlanHarness> openMoved(WidgetTester tester, double w) async {
      final h = layoutHarness();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(
        () => h.addSession(
          ids.essay,
          '2026-10-13',
          16,
          0,
          startedAt: h.instant('2026-10-14', 10, 5),
          accumulatedSeconds: 300,
        ),
      );
      await pumpPlan(tester, h, width: w, height: 900);
      return h;
    }

    testWidgets('the agenda files it under the day it began', (tester) async {
      final handle = tester.ensureSemantics();
      await openMoved(tester, 360);
      // The unplanned list below the plan names the task too.
      final rows = find.descendant(
        of: find.byType(PlanAgendaDay),
        matching: find.text('Essay'),
      );
      await tester.tap(find.bySemanticsLabel(RegExp('^Tue 13 Oct')));
      await tester.pumpAndSettle();
      expect(rows, findsNothing);
      await tester.tap(find.bySemanticsLabel(RegExp('^Wed 14 Oct')));
      await tester.pumpAndSettle();
      expect(rows, findsOneWidget);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('the grid draws it in the same column', (tester) async {
      final handle = tester.ensureSemantics();
      await openMoved(tester, 1024);
      final block = tester.getRect(
        find.bySemanticsLabel(RegExp('^Essay, Wed 14 Oct, 10:05')),
      );
      // A header may also say its load.
      final wed = tester.getRect(find.bySemanticsLabel(RegExp('^Wed 14 Oct')));
      final tue = tester.getRect(find.bySemanticsLabel(RegExp('^Tue 13 Oct')));
      expect(block.center.dx, inInclusiveRange(wed.left, wed.right));
      expect(block.center.dx, greaterThan(tue.right));
      handle.dispose();
    }, variant: bothPlatforms);
  });

  group('mini bar and snackbar over the 7-day grid', () {
    testWidgets('no block is under the bar or the snackbar and the last one '
        'still opens', (tester) async {
      final handle = tester.ensureSemantics();
      final h = layoutHarness();
      final ids = await seedWeek(tester, h);
      await addLateSession(tester, h, ids.essay);
      await runningSession(tester, h, ids.essay);
      await pumpPlan(tester, h, width: 1024, height: 768);
      expect(barShown(tester), isTrue);
      showConfirmationSnackBar(
        tester.element(find.byType(AdaptiveShell)),
        'Saved',
      );
      await settleUi(tester);
      final snack = tester.getRect(find.byType(SnackBar));
      final bar = tester.getRect(miniBar);
      // The last block of the week: Tuesday 23:00.
      final last = find
          .bySemanticsLabel(RegExp('^Essay, Tue 13 Oct, 23:00'))
          .first;
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      final r = tester.getRect(last);
      expect(r.bottom, lessThanOrEqualTo(snack.top + 0.5));
      expect(r.bottom, lessThanOrEqualTo(bar.top + 0.5));
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.byType(SessionDetailScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      handle.dispose();
    }, variant: bothPlatforms);
  });
}
