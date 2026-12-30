import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_extras.dart';
import 'package:semester_os/features/sessions/presentation/mini_session_bar.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// Unplanned work shows below the plan wherever there is no tray beside it
/// (day strip, 3-day grid, agenda), and is reachable.
void main() {
  Future<PlanHarness> open(
    WidgetTester tester, {
    double width = 390,
    double height = 800,
    int unplanned = 1,
    bool sessionBar = false,
  }) async {
    final h = layoutHarness();
    final ids = await seedWeek(tester, h);
    await tester.runAsync(() async {
      // seedWeek leaves "Lab" unplanned; cover it for "none".
      if (unplanned == 0) {
        await h.addSession(ids.lab, '2026-10-15', 16, 0, minutes: 90);
      }
      for (var i = 1; i < unplanned; i++) {
        await h.addTask('Extra $i', estimate: 60, date: '2026-10-30');
      }
      if (sessionBar) {
        await h.addSession(
          ids.essay,
          '2026-10-12',
          9,
          0,
          status: SessionStatus.paused,
          startedAt: h.instant('2026-10-12', 8, 30),
          accumulatedSeconds: 600,
        );
      }
    });
    await pumpPlan(tester, h, width: width, height: height);
    return h;
  }

  Finder pageScroll() => find
      .descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<void> reach(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: pageScroll());
    await tester.pumpAndSettle();
  }

  Future<void> scrollToEnd(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.drag(pageScroll(), const Offset(0, -600));
      await tester.pumpAndSettle();
    }
  }

  /// The highest thing floating over the bottom of the page.
  double floor(WidgetTester tester, double height) {
    var top = height;
    for (final f in [
      find.byType(MiniSessionBar),
      find.byType(FloatingActionButton),
      find.byType(NavigationBar),
    ]) {
      for (final e in f.evaluate()) {
        final r = tester.getRect(find.byElementPredicate((x) => x == e));
        // A rail has its own button near the top.
        if (r.height > 0 && r.top > height / 2 && r.top < top) top = r.top;
      }
    }
    return top;
  }

  for (final width in [360.0, 390.0, 700.0, 1024.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      for (final count in [0, 1, 8]) {
        testWidgets('$width wide, text $scale, $count unplanned', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await open(tester, width: width, unplanned: count);
          final beside = width >= 840 && scale < 1.3;
          if (count == 0) {
            await scrollToEnd(tester);
            // Only the tray beside the 7-day grid says nothing is waiting.
            expect(
              find.byType(UnscheduledTray),
              beside ? findsOneWidget : findsNothing,
            );
            expect(
              find.text(PlanCopy.trayEmpty),
              beside ? findsOneWidget : findsNothing,
            );
          } else {
            await reach(tester, find.text(PlanCopy.addStudyTime));
            expect(find.byType(UnscheduledTray), findsOneWidget);
            expect(find.text(PlanCopy.addStudyTime).hitTestable(), findsOne);
            expect(find.text(PlanCopy.trayEmpty), findsNothing);
            final last = count == 1 ? 'Lab' : 'Extra ${count - 1}';
            await scrollToEnd(tester);
            final row = find.descendant(
              of: find.byType(UnscheduledTray),
              matching: find.text(last),
            );
            expect(row, findsOneWidget);
            if (!beside) {
              expect(
                tester.getRect(row).bottom,
                lessThanOrEqualTo(floor(tester, 800)),
              );
            }
          }
          expect(tester.takeException(), isNull);
        }, variant: bothPlatforms);
      }
    }
  }

  for (final (width, scale) in [(360.0, 1.0), (360.0, 2.0), (700.0, 1.0)]) {
    testWidgets('with the session bar, $width at $scale: nothing hides behind '
        'it', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, width: width, unplanned: 8, sessionBar: true);
      expect(
        tester.getSize(find.byType(MiniSessionBar)).height,
        greaterThan(0),
      );
      await reach(tester, find.text(PlanCopy.addStudyTime));
      expect(find.text(PlanCopy.addStudyTime).hitTestable(), findsOne);
      await scrollToEnd(tester);
      final row = find.descendant(
        of: find.byType(UnscheduledTray),
        matching: find.text('Extra 7'),
      );
      expect(tester.getRect(row).bottom, lessThanOrEqualTo(floor(tester, 800)));
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  }

  testWidgets('a snackbar leaves "Add study time" tappable, and it opens '
      'study times', (tester) async {
    await open(tester, width: 360);
    ScaffoldMessenger.of(tester.element(find.byType(Scrollable).first))
        .showSnackBar(const SnackBar(content: Text('Saved')));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    expect(find.text(PlanCopy.addStudyTime).hitTestable(), findsOne);
    await tester.tap(find.text(PlanCopy.addStudyTime));
    await tester.pumpAndSettle();
    expect(find.text('Study times'), findsWidgets);
  }, variant: bothPlatforms);

  testWidgets('the tray sits below the plan and above the missed history', (
    tester,
  ) async {
    await open(tester, height: 2400);
    final tray = tester.getTopLeft(find.byType(UnscheduledTray)).dy;
    expect(tray, greaterThan(tester.getBottomLeft(stripFinder).dy));
    expect(
      tray,
      lessThan(tester.getTopLeft(find.textContaining('Missed ·')).dy),
    );
  }, variant: bothPlatforms);

  testWidgets('after Accept a phone shows what did not fit', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await tester.runAsync(() async {
      await h.addDailyWindow(16 * 60, 17 * 60);
      await h.addTask('Thesis', estimate: 3000, date: '2026-10-16');
    });
    await pumpPlan(tester, h, width: 390, height: 2400);
    await tapPlanAction(tester, PlanCopy.generatePlan);
    await tester.tap(find.text(PlanCopy.accept));
    await tester.pumpAndSettle();
    expect(find.byType(UnscheduledTray), findsOneWidget);
    expect(find.text(PlanCopy.addStudyTime), findsOneWidget);
  }, variant: bothPlatforms);

  group('with no session at all', () {
    Future<PlanHarness> fresh(
      WidgetTester tester, {
      double width = 390,
      double scale = 1.0,
      bool times = true,
    }) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = PlanHarness(now: '2026-10-12 01:00');
      await tester.runAsync(() async {
        if (times) await h.addDailyWindow(16 * 60, 17 * 60);
        await h.addTask('Thesis', estimate: 300, date: '2026-10-30');
      });
      await pumpPlan(tester, h, width: width, height: 2400);
      return h;
    }

    for (final width in [360.0, 700.0, 1024.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$width at $scale: the work is under the empty state, one '
            'primary action', (tester) async {
          await fresh(tester, width: width, scale: scale);
          expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
          expect(find.text(PlanCopy.noPlanReadyMessage), findsOneWidget);
          expect(find.text('Thesis'), findsOneWidget);
          expect(find.text('5 h not planned'), findsOneWidget);
          expect(find.text(PlanCopy.trayHeader), findsNothing);
          expect(find.text(PlanCopy.addStudyTime), findsOneWidget);
          expect(appButtons(AppButtonKind.filled), findsOneWidget);
          expect(tester.takeException(), isNull);
        }, variant: bothPlatforms);
      }
    }

    testWidgets('without study times only "Set study times" is offered', (
      tester,
    ) async {
      await fresh(tester, times: false);
      expect(find.text(PlanCopy.noStudyTimesHeadline), findsOneWidget);
      expect(find.text('5 h not planned'), findsOneWidget);
      expect(find.text(PlanCopy.setStudyTimes), findsOneWidget);
      expect(find.text(PlanCopy.addStudyTime), findsNothing);
      expect(appButtons(AppButtonKind.filled), findsOneWidget);
    }, variant: bothPlatforms);

    for (final times in [true, false]) {
      testWidgets('a failed Generate keeps the work listed, one primary action'
          '${times ? '' : ', without study times'}', (tester) async {
        final h = PlanHarness(now: '2026-10-12 01:00');
        await tester.runAsync(() async {
          if (times) await h.addDailyWindow(16 * 60, 17 * 60);
          await h.addTask('Thesis', estimate: 300, date: '2026-10-30');
        });
        await pumpPlan(
          tester,
          h,
          width: 390,
          height: 2400,
          runner: (_) async => throw StateError('engine'),
        );
        if (!times) {
          // No Generate button here: ask the controller.
          await reviewOf(tester).generate();
        } else {
          await tapPlanAction(tester, PlanCopy.generatePlan);
        }
        await tester.pumpAndSettle();
        expect(find.textContaining('SEM-PLAN-003'), findsOneWidget);
        expect(find.text('5 h not planned'), findsOneWidget);
        expect(find.text(PlanCopy.addStudyTime), findsOneWidget);
        expect(appButtons(AppButtonKind.filled), findsOneWidget);
      }, variant: bothPlatforms);
    }

    testWidgets('a plan but no study times keeps "Add study time"', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await tester.runAsync(() async {
        final t = await h.addTask('Thesis', estimate: 300, date: '2026-10-30');
        await h.addSession(t.id, '2026-10-13', 16, 0);
      });
      await pumpPlan(tester, h, width: 390, height: 2400);
      expect(find.text(PlanCopy.setStudyTimes), findsNothing);
      expect(find.text(PlanCopy.addStudyTime), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets(
      'accepting a plan that leaves no session still shows the work',
      (tester) async {
        final h = PlanHarness(now: '2026-10-12 01:00');
        await tester.runAsync(() async {
          await h.addDailyWindow(16 * 60, 17 * 60);
          for (var i = 0; i < 70; i++) {
            final day = DateTime.utc(2026, 10, 12 + i);
            await h.availability.addBusyTime(
              BusyTimeInput(
                date: CivilDate(day.year, day.month, day.day),
                startMinute: 0,
                endMinute: 1440,
              ),
            );
          }
          final t = await h.addTask(
            'Thesis',
            estimate: 300,
            date: '2026-10-30',
          );
          await h.addSession(t.id, '2026-10-13', 16, 0);
        });
        await pumpPlan(tester, h, width: 390, height: 2400);
        await tapPlanAction(tester, PlanCopy.updatePlan);
        await tester.tap(find.text(PlanCopy.accept));
        await tester.pumpAndSettle();
        expect(await tester.runAsync(h.liveSessions), isEmpty);
        expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
        expect(find.text('5 h not planned'), findsOneWidget);
      },
      variant: bothPlatforms,
    );
  });
}
