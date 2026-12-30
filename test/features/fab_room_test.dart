import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';

import '../support/load_fonts.dart';
import '../support/plan_harness.dart';
import '../support/session_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Android: at the end of a page's scroll nothing to read or tap is under a
/// FAB, the page's own or the shell's.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  /// Six open tasks, no weekly card, and a missed session for Plan's history.
  Future<String> seedBusy(WidgetTester tester, PlanHarness h) async =>
      (await tester.runAsync(() async {
        await h.addDailyWindow(16 * 60, 21 * 60);
        final ids = [
          for (var i = 1; i <= 6; i++)
            (await h.addTask('Task number $i', date: '2026-10-2$i')).id,
        ];
        await h.addSession(ids.first, '2026-10-13', 8, 0);
        await h.addSession(ids.first, '2026-10-13', 18, 0);
        await h.addSession(ids[1], '2026-10-14', 18, 0);
        return ids.first;
      }))!;

  Finder page() => find.byType(CustomScrollView).hitTestable();

  ScrollPosition position(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: page(), matching: find.byType(Scrollable)).first,
      )
      .position;

  Future<void> toEnd(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      final at = position(tester);
      at.jumpTo(at.maxScrollExtent);
      await tester.pumpAndSettle();
    }
  }

  /// Every text, icon, bar and tap target of the page against every FAB.
  void expectClear(WidgetTester tester, String when) {
    final fabs = find.byType(FloatingActionButton).hitTestable();
    final content = find.descendant(
      of: page(),
      matching: find.byWidgetPredicate(
        (w) =>
            w is RichText ||
            w is InkWell ||
            w is ButtonStyleButton ||
            w is LinearProgressIndicator,
      ),
    );
    expect(content, findsWidgets, reason: when);
    for (var f = 0; f < fabs.evaluate().length; f++) {
      final fab = tester.getRect(fabs.at(f));
      for (var i = 0; i < content.evaluate().length; i++) {
        final overlap = tester.getRect(content.at(i)).intersect(fab);
        expect(
          overlap.width > 0.5 && overlap.height > 0.5,
          isFalse,
          reason:
              '$when: ${content.at(i).evaluate().single.widget} at '
              '${tester.getRect(content.at(i))} under the button at $fab',
        );
      }
    }
  }

  /// The room the page leaves under its last row.
  double room(WidgetTester tester) => tester
      .widgetList<SliverPadding>(
        find.descendant(of: page(), matching: find.byType(SliverPadding)),
      )
      .map((w) => w.padding.resolve(TextDirection.ltr))
      // The page's own padding, not the safe area's: it has the gutter.
      .firstWhere((p) => p.left > 0)
      .bottom;

  for (final (width, height) in [
    (360.0, 640.0),
    (320.0, 568.0),
    (360.0, 800.0),
    (411.0, 700.0),
    (599.0, 900.0),
    (600.0, 900.0),
    (900.0, 479.0),
    (900.0, 480.0),
  ]) {
    final compact = width < 600 || height < 480;
    for (final scale in [1.0, 1.3, 2.0]) {
      for (final live in [false, true]) {
        testWidgets(
          '$width x $height, scale $scale${live ? ', session bar' : ''}',
          (tester) async {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            final h = todayHarness();
            final task = await seedBusy(tester, h);
            await pumpToday(
              tester,
              h,
              width: width,
              height: height,
              settle: true,
            );
            if (live) {
              await pausedSession(tester, h, task);
              await tester.pumpAndSettle();
            }
            for (final tab in [
              'Today',
              'Plan',
              'Tasks',
              'Subjects',
              'Insights',
            ]) {
              if (tab == 'Subjects') {
                // The segments scrolled away with the task list.
                position(tester).jumpTo(0);
                await tester.pumpAndSettle();
                await tester.tap(find.text('Subjects'));
                await tester.pumpAndSettle();
              } else {
                await goToTab(tester, tab);
              }
              // Not vacuous: these compact pages do have a button over them.
              if (compact && tab != 'Insights') {
                expect(
                  find.byType(FloatingActionButton).hitTestable(),
                  findsOneWidget,
                  reason: tab,
                );
              }
              if (tab == 'Today' || tab == 'Plan') {
                expect(
                  room(tester),
                  compact ? Space.xxxl * 2 : Space.xxl,
                  reason: tab,
                );
              }
              await toEnd(tester);
              expectClear(tester, tab);
              showConfirmationSnackBar(
                tester.element(find.byType(AdaptiveShell)),
                'Saved',
              );
              await tester.pumpAndSettle();
              await toEnd(tester);
              expectClear(tester, '$tab with a snackbar');
              ScaffoldMessenger.of(tester.element(find.byType(AdaptiveShell)))
                  .removeCurrentSnackBar();
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: tab);
            }
          },
        );
      }
    }
  }

  for (final width in [360.0, 700.0, 1024.0]) {
    testWidgets('iOS has no FAB and no extra room, $width', (tester) async {
      final h = todayHarness();
      await seedBusy(tester, h);
      await pumpToday(tester, h, width: width, height: 800, settle: true);
      for (final tab in ['Today', 'Plan', 'Tasks']) {
        await goToTab(tester, tab);
        expect(find.byType(FloatingActionButton), findsNothing, reason: tab);
        expect(room(tester), Space.xxl, reason: tab);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }
}
