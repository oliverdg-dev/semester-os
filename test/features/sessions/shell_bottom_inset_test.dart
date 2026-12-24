import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/planner/application/proposal_review.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_screen.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart' show handmadeProposal;
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// Beside the rail or drawer (Android medium and expanded) nothing is below
/// the pages: with no session bar showing they keep the bottom system inset,
/// and with one they end above it without adding the inset again.
void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  Future<(PlanHarness, String)> open(
    WidgetTester tester, {
    double width = 700,
    double height = 900,
    double inset = 48,
  }) async {
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    await pumpToday(tester, h, width: width, height: height);
    final ratio = tester.view.devicePixelRatio;
    tester.view.padding = FakeViewPadding(bottom: inset * ratio);
    tester.view.viewPadding = FakeViewPadding(bottom: inset * ratio);
    await tester.pumpAndSettle();
    return (h, task);
  }

  /// The page on screen (its own Scaffold, inside the shell's).
  Finder pageScaffold() => find
      .descendant(
        of: find.byType(SnackBarReflow),
        matching: find.byType(Scaffold),
      )
      .last;

  /// [finder] in the Tasks list: its own pane on an expanded window, where
  /// the last page on screen is the detail beside it.
  Finder inTaskList(Finder finder) {
    final pane = find.byKey(const ValueKey('list pane'));
    return pane.evaluate().isEmpty
        ? finder
        : find.descendant(of: pane, matching: finder);
  }

  /// The bottom padding that page is given, and where it ends.
  (double, double) page(WidgetTester tester) => (
    MediaQuery.paddingOf(tester.element(pageScaffold())).bottom,
    tester.getRect(pageScaffold()).bottom,
  );

  void present(WidgetTester tester, PlanHarness h) {
    ProviderScope.containerOf(tester.element(find.byType(AdaptiveShell)))
        .read(proposalReviewProvider.notifier)
        .present(
          handmadeProposal(
            zone: h.zone,
            added: [('task', h.ms('2026-10-14', 16), 60)],
          ),
          firstPlan: false,
        );
  }

  for (final width in [700.0, 1024.0]) {
    for (final inset in [0.0, 24.0, 48.0]) {
      testWidgets('no session, $width, inset $inset: every page keeps it', (
        tester,
      ) async {
        final (h, task) = await open(tester, width: width, inset: inset);
        final session = await seed(
          tester,
          () => h.addSession(task, '2026-10-13', 15, 0),
        );
        await settleUi(tester);
        for (final tab in ['Today', 'Plan', 'Tasks', 'Insights']) {
          await goToTab(tester, tab);
          expect(page(tester), (inset, 900.0), reason: tab);
        }
        await goToTab(tester, 'Plan');
        await pushRoute(
          tester,
          Routes.sessionDetail(Routes.plan),
          params: {'id': session.id},
        );
        expect(page(tester), (inset, 900.0), reason: 'session detail');
        await systemBack(tester);
        present(tester, h);
        await tester.pumpAndSettle();
        if (width < 840) {
          expect(page(tester), (inset, 900.0), reason: 'review');
        }
        for (final label in [PlanCopy.accept, PlanCopy.reject]) {
          expect(
            tester.getRect(find.text(label)).bottom,
            lessThanOrEqualTo(900 - inset),
            reason: label,
          );
        }
        expect(tester.takeException(), isNull);
      }, variant: android);

      testWidgets('$width, inset $inset: a session starting and ending on '
          'Plan keeps scroll position', (tester) async {
        final (h, task) = await open(
          tester,
          width: width,
          height: 600,
          inset: inset,
        );
        // A plan already on the page, and enough unplanned work to scroll.
        await seed(tester, () => h.addSession(task, '2026-10-14', 15, 0));
        for (var i = 0; i < 20; i++) {
          await seed(tester, () => h.addTask('Task $i', estimate: 30));
        }
        await goToTab(tester, 'Plan');
        final state = tester.state(find.byType(PlanScreen));
        // Looked up each time: a remounted page has a new one, at offset 0.
        ScrollPosition position() => tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(PlanScreen),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        position().jumpTo(40);
        await tester.pump();
        expect(page(tester), (inset, 600.0));

        final id = await runningSession(tester, h, task);
        await settleUi(tester);
        expect(barShown(tester), isTrue);
        expect(page(tester), (0.0, tester.getRect(miniBar).top));
        expect(position().pixels, 40);

        await seed(tester, () => h.sessions.complete(id));
        await settleUi(tester);
        expect(barShown(tester), isFalse);
        expect(page(tester), (inset, 600.0));
        expect(position().pixels, 40);
        expect(tester.state(find.byType(PlanScreen)), same(state));
        expect(tester.takeException(), isNull);
      }, variant: android);
    }

    testWidgets('$width: a pushed form keeps its text as a session starts and '
        'ends', (tester) async {
      final (h, task) = await open(tester, width: width);
      await goToTab(tester, 'Plan');
      await pushRoute(tester, Routes.taskNew);
      final field = find.byType(EditableText).first;
      await tester.enterText(field, 'Half typed');
      final id = await runningSession(tester, h, task);
      await settleUi(tester);
      expect(barShown(tester), isTrue);
      expect(find.text('Half typed'), findsOneWidget);
      await seed(tester, () => h.sessions.complete(id));
      await settleUi(tester);
      expect(barShown(tester), isFalse);
      expect(find.text('Half typed'), findsOneWidget);
    }, variant: android);

    testWidgets('$width: the last row scrolls above the inset', (tester) async {
      /// Room under the last task once the page is scrolled to its end.
      Future<double> below(double inset) async {
        final (h, _) = await open(
          tester,
          width: width,
          height: 500,
          inset: inset,
        );
        for (var i = 0; i < 20; i++) {
          await seed(tester, () => h.addTask('Task $i', estimate: 30));
        }
        await goToTab(tester, 'Tasks');
        ScrollPosition list() =>
            inTaskList(find.byType(Scrollable))
                .hitTestable()
                .evaluate()
                .map((e) => (e as StatefulElement).state as ScrollableState)
                .lastWhere((s) => s.position.axis == Axis.vertical)
                .position;
        // Twice: the extent of a lazy list is an estimate until it is built.
        for (var i = 0; i < 2; i++) {
          list().jumpTo(list().maxScrollExtent);
          await tester.pumpAndSettle();
        }
        expect(list().pixels, greaterThan(0));
        final rows = find.textContaining('Task ');
        final lowest = [
          for (var i = 0; i < rows.evaluate().length; i++)
            tester.getRect(rows.at(i)).bottom,
        ].reduce((a, b) => a > b ? a : b);
        return 500 - lowest;
      }

      final plain = await below(0);
      expect(await below(48), closeTo(plain + 48, 0.5));
    }, variant: android);

    testWidgets('$width, no session: a snackbar rests above the inset and the '
        'page does not add it twice', (tester) async {
      await open(tester, width: width);
      await goToTab(tester, 'Plan');
      showConfirmationSnackBar(
        tester.element(find.byType(AdaptiveShell)),
        'Saved',
      );
      await settleUi(tester);
      final snack = tester.getRect(find.byType(SnackBar));
      expect(snack.bottom, lessThanOrEqualTo(900 - 48));
      expect(page(tester).$1, 0);
      expect(page(tester).$2, lessThanOrEqualTo(snack.top + 0.5));
    }, variant: android);
  }

  for (final width in [700.0, 1024.0]) {
    for (final session in [false, true]) {
      testWidgets('$width, ${session ? 'with' : 'without'} a session: the FAB '
          'sits as close over a snackbar at any inset', (tester) async {
        Future<double> gap(double inset) async {
          final (h, task) = await open(tester, width: width, inset: inset);
          if (session) await runningSession(tester, h, task);
          await goToTab(tester, 'Tasks');
          // From 600 dp the page floats a button on Subjects only.
          await tester.tap(find.text('Subjects'));
          await settleUi(tester);
          showConfirmationSnackBar(
            tester.element(find.byType(AdaptiveShell)),
            'Saved',
          );
          await settleUi(tester);
          final fab = inTaskList(
            find.descendant(
              of: find.byType(SnackBarReflow),
              matching: find.byType(FloatingActionButton),
            ),
          );
          return tester.getRect(find.byType(SnackBar)).top -
              tester.getRect(fab).bottom;
        }

        final plain = await gap(0);
        expect(plain, greaterThanOrEqualTo(0));
        for (final inset in [24.0, 48.0]) {
          expect(await gap(inset), closeTo(plain, 0.5), reason: '$inset');
        }
      }, variant: android);
    }
  }

  for (final inset in [0.0, 24.0, 48.0]) {
    testWidgets('1024.0, inset $inset: the detail pane ends above it too', (
      tester,
    ) async {
      await open(tester, width: 1024, height: 600, inset: inset);
      await goToTab(tester, 'Tasks');
      final detail = find.byKey(const ValueKey('detail pane'));
      // Empty, then with a task open.
      for (final open in [false, true]) {
        if (open) {
          await tester.tap(inTaskList(find.text('Essay')));
          await tester.pumpAndSettle();
        }
        // The detail is the last page on screen: it is given the inset.
        expect(page(tester), (inset, 600.0), reason: 'open $open');
        final scroll = find
            .descendant(of: detail, matching: find.byType(Scrollable))
            .first;
        final position = tester.state<ScrollableState>(scroll).position;
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
        final last = open
            ? find.text('Add milestone')
            : find.text('Its details show here.');
        expect(
          tester.getRect(last).bottom,
          lessThanOrEqualTo(600 - inset),
          reason: 'open $open',
        );
        expect(tester.getRect(scroll).bottom, lessThanOrEqualTo(600.0));
      }
      // The form scrolls, and its end clears the inset.
      expect(find.text('Add milestone'), findsOneWidget);
    }, variant: android);
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('${platform.name} with a bottom bar: pages see no inset, with '
        'and without a session', (tester) async {
      final (h, task) = await open(tester, width: 400);
      await goToTab(tester, 'Plan');
      expect(page(tester).$1, 0);
      await runningSession(tester, h, task);
      await settleUi(tester);
      expect(page(tester).$1, 0);
      expect(
        tester.getRect(miniBar).bottom,
        closeTo(tester.getRect(navigation).top, 0.01),
      );
    }, variant: TargetPlatformVariant.only(platform));
  }
}
