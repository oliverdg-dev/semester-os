import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';

import '../../support/plan_harness.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The mini session bar (UX_FLOWS §7): above the navigation while a session
/// runs or is paused, on every tab and pushed page but Today and the timer.
/// One row with one Pause or Resume button.
void main() {
  /// Today hides the bar, so most cases look at it from the Plan tab.
  Future<void> open(
    WidgetTester tester,
    PlanHarness h, {
    double width = 400,
    double height = 900,
  }) async {
    await pumpToday(tester, h, width: width, height: height);
    await goToTab(tester, 'Plan');
  }

  group('appears and disappears with the session', () {
    testWidgets('no session: the bar takes no room and shows nothing', (
      tester,
    ) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await open(tester, h);
      expect(barShown(tester), isFalse);
      expect(tester.getSize(miniBar).height, 0);
    }, variant: bothPlatforms);

    testWidgets('Start now shows it away from Today; Complete on the timer '
        'removes it', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = (await seed(
        tester,
        () => h.addSession(task, '2026-10-13', 15, 0),
      )).id;
      await pumpToday(tester, h, settle: true);
      expect(barShown(tester), isFalse);

      await tapAndSettle(tester, find.text('Start now'));
      expect(miniBar, findsNothing, reason: 'Today offers the actions itself');
      expect(await statusOf(tester, h, id), SessionStatus.active);
      await goToTab(tester, 'Plan');
      expect(barText('Essay'), findsOneWidget);
      expect(barText('Complete'), findsNothing);

      await openTimerFromBar(tester);
      await tapAndSettle(tester, find.text('Complete'));
      await tapAndSettle(tester, saveButton());
      expect(await statusOf(tester, h, id), SessionStatus.completed);
      expect(barShown(tester), isFalse);
    }, variant: bothPlatforms);

    testWidgets('running: "5 m of 1 h", counts minutes; paused: "so far", '
        'frozen; one button', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await runningSession(tester, h, task);
      await open(tester, h);
      expect(barText('5 m of 1 h'), findsOneWidget);
      expect(inBar(appButtons(AppButtonKind.text)), findsOneWidget);
      await elapse(tester, h, const Duration(minutes: 1));
      expect(barText('6 m of 1 h'), findsOneWidget);

      await tapAndSettle(tester, barText('Pause'));
      expect(await statusOf(tester, h, id), SessionStatus.paused);
      expect(barText('6 m so far'), findsOneWidget);
      expect(inBar(appButtons(AppButtonKind.text)), findsOneWidget);
      await elapse(tester, h, const Duration(minutes: 5));
      expect(barText('6 m so far'), findsOneWidget, reason: 'paused: frozen');

      await tapAndSettle(tester, barText('Resume'));
      expect(await statusOf(tester, h, id), SessionStatus.active);
      expect(barText('Pause'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a parked session past its end reads as paused, with Resume', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await parkedSession(tester, h, task);
      await open(tester, h);
      expect(barShown(tester), isTrue);
      expect(barText('10 m so far'), findsOneWidget);
      expect(barText('Resume'), findsOneWidget);
      await tapAndSettle(tester, barText('Resume'));
      expect(await statusOf(tester, h, id), SessionStatus.active);
    }, variant: bothPlatforms);

    testWidgets('a parked session that has not ended is no live session: no '
        'bar until its end passes', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await parkedSession(tester, h, task, endedMinutesAgo: -2);
      await open(tester, h);
      expect(barShown(tester), isFalse);
      await runClock(tester, h, const Duration(minutes: 2, seconds: 1));
      expect(barShown(tester), isTrue);
    });
  });

  group('every tab and pushed page', () {
    testWidgets('hidden on Today, shown on a page pushed from Today', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await pumpToday(tester, h);
      expect(miniBar, findsNothing);
      await pushRoute(tester, Routes.settings(Routes.today));
      expect(barShown(tester), isTrue);
      await systemBack(tester);
      expect(miniBar, findsNothing);
    }, variant: bothPlatforms);

    for (final tab in ['Plan', 'Tasks', 'Insights']) {
      testWidgets('on $tab', (tester) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        await runningSession(tester, h, task);
        await pumpToday(tester, h);
        await goToTab(tester, tab);
        expect(barShown(tester), isTrue, reason: tab);
        expect(barText('Pause'), findsOneWidget);
      }, variant: bothPlatforms);
    }

    testWidgets('on Settings and on a task form, pushed inside a tab', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await pumpToday(tester, h);
      await goToTab(tester, 'Tasks');
      await pushRoute(tester, Routes.settings(Routes.tasks));
      expect(find.text('Planning defaults'), findsWidgets);
      expect(barShown(tester), isTrue);
      await systemBack(tester);
      await tester.tap(find.text('Essay').first);
      await settleUi(tester);
      expect(find.text('Essay'), findsWidgets);
      expect(barShown(tester), isTrue);
    }, variant: bothPlatforms);
  });

  group('the timer', () {
    testWidgets('a tap opens it; the bar is hidden there and back after', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await pumpToday(tester, h);
      await goToTab(tester, 'Plan');
      await openTimerFromBar(tester);
      expect(find.text('Study timer'), findsOneWidget);
      expect(barShown(tester), isFalse);
      await systemBack(tester);
      expect(find.text('Study timer'), findsNothing);
      expect(barShown(tester), isTrue);
    }, variant: bothPlatforms);
  });

  group('screen readers', () {
    testWidgets('the label has whole minutes: unchanged for 59 s, new at the '
        'minute', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 5);
      await open(tester, h);
      final handle = tester.ensureSemantics();
      String label() => tester
          .getSemantics(find.bySemanticsLabel(RegExp('^Studying Essay, ')))
          .label;
      final first = label();
      expect(
        first,
        'Studying Essay, 5 minutes of 1 hour. Open the study timer',
      );
      await elapse(tester, h, const Duration(seconds: 55));
      expect(label(), first, reason: 'seconds are not announced');
      await elapse(tester, h, const Duration(seconds: 5));
      expect(
        label(),
        'Studying Essay, 6 minutes of 1 hour. Open the study timer',
      );
      handle.dispose();
    });

    testWidgets('Pause is reachable and works from the screen reader', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await runningSession(tester, h, task);
      await open(tester, h);
      final handle = tester.ensureSemantics();
      final node = tester.getSemantics(barText('Pause'));
      expect(node, isSemantics(label: 'Pause', hasTapAction: true));
      tester.semantics.tap(find.semantics.byLabel('Pause'));
      await settleUi(tester);
      expect(await statusOf(tester, h, id), SessionStatus.paused);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('tap targets, labels and contrast', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await open(tester, h);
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
  });

  group('a snackbar and the bar together', () {
    for (final (w, hh) in [(360.0, 800.0), (700.0, 900.0), (1024.0, 768.0)]) {
      testWidgets('at $w x $hh the bar stays usable under it', (tester) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        final id = await runningSession(tester, h, task);
        await open(tester, h, width: w, height: hh);
        showConfirmationSnackBar(
          tester.element(find.byType(SnackBarReflow).first),
          'Saved',
        );
        await settleUi(tester);
        final bar = tester.getRect(miniBar);
        final snack = tester.getRect(find.byType(SnackBar));
        expect(
          snack.overlaps(bar) && snack.intersect(bar).height > 1,
          isFalse,
          reason: 'bar $bar, snackbar $snack',
        );
        await tester.tap(barText('Pause'));
        await settleUi(tester);
        expect(await statusOf(tester, h, id), SessionStatus.paused);
      }, variant: bothPlatforms);
    }
  });

  group('layouts', () {
    final long =
        'Comparative analysis of cellular respiration in '
        'photosynthetic organisms under stress';
    for (final scale in [1.0, 2.0]) {
      for (final (w, hh) in [
        (360.0, 800.0),
        (700.0, 900.0),
        (1024.0, 768.0),
        (852.0, 393.0),
      ]) {
        testWidgets('long title at $w x $hh, scale $scale: no overflow, '
            'above the navigation, page above the bar', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final h = todayHarness();
          final task = await seedEssay(tester, h, title: long);
          await runningSession(tester, h, task);
          await open(tester, h, width: w, height: hh);
          expect(tester.takeException(), isNull);
          // A Plan grid block ellipsizes its title by design.
          expectNoTruncation(tester, ellipsized: {long});
          expect(inBar(appButtons(AppButtonKind.text)), findsOneWidget);
          final bar = tester.getRect(miniBar);
          expect(bar.height, greaterThan(40));
          expect(
            bar.height,
            lessThanOrEqualTo(hh * 0.36 + 1),
            reason: 'the bar leaves the page most of the window',
          );
          expect(bar.bottom, lessThanOrEqualTo(hh + 0.5));
          final nav = tester.getRect(navigation.first);
          final wide = w >= 600 && hh >= 480 && !isIos;
          if (!wide) {
            expect(
              bar.bottom,
              lessThanOrEqualTo(nav.top + 0.5),
              reason: 'the bar sits above the bottom navigation',
            );
          } else {
            expect(
              bar.left,
              greaterThanOrEqualTo(nav.right - 0.5),
              reason: 'the bar sits beside the rail or drawer',
            );
          }
          final pageBottom = tester
              .getRect(
                find
                    .descendant(
                      of: find.byType(SnackBarReflow),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              )
              .bottom;
          expect(
            pageBottom,
            lessThanOrEqualTo(bar.top + 0.5),
            reason: 'the page ends where the bar begins',
          );
        }, variant: bothPlatforms);
      }
    }
  });
}
