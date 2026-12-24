import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/attention_banner.dart';
import 'package:semester_os/features/dashboard/presentation/widgets/next_action_block.dart';
import 'package:semester_os/features/dashboard/presentation/widgets/today_sessions.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';

import '../../support/plan_harness.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The rest of Today around the next-action block: banner, today's sessions,
/// progress, deadlines, layouts, accessibility and the cost of the clock.
final _bar = find.descendant(
  of: find.byType(TodayProgressView),
  matching: find.byType(LinearProgressIndicator),
);

void main() {
  group('one banner', () {
    testWidgets('the plan banner and the overdue notice are both true: one '
        'banner and one card', (tester) async {
      final h = todayHarness(now: '2026-10-20 07:00'); // Essay is overdue
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-20', 18, 0));
      await pumpToday(tester, h, settle: true);
      appContainer(tester)
          .read(planAttentionProvider.notifier)
          .raise(AttentionKind.taskCreated);
      await tester.pump();
      await tester.pump();
      expect(find.byType(AttentionBanner), findsOneWidget);
      expect(find.text('Your plan needs attention'), findsOneWidget);
      expect(find.text('1 task is overdue'), findsNothing);
      expect(find.byType(NextActionBlock), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('only the overdue notice: it is the banner, with Plan it now', (
      tester,
    ) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-20', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.byType(AttentionBanner), findsOneWidget);
      expect(find.text('1 task is overdue'), findsOneWidget);
      expect(find.text('Plan it now'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('nothing to say: no banner', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.byType(AttentionBanner), findsNothing);
    }, variant: bothPlatforms);
  });

  group('missed sessions', () {
    for (final (count, headline) in [
      (1, 'A session slipped by'),
      (2, 'A few sessions slipped by'),
      (3, 'A few sessions slipped by'),
    ]) {
      testWidgets('$count missed: "$headline", one summary, every session '
          'still listed', (tester) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        await seed(tester, () async {
          for (var i = 0; i < count; i++) {
            await h.addSession(task, '2026-10-13', 8 + i, 0, minutes: 30);
          }
        });
        await pumpToday(tester, h, settle: true);
        expect(find.text(headline), findsOneWidget);
        expect(find.text('Missed'), findsNWidgets(count));
        expect(appButtons(AppButtonKind.filled), findsOneWidget);
      }, variant: bothPlatforms);
    }
  });

  group('progress today', () {
    testWidgets('nothing planned today: no "0 of 0", no bar', (tester) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await pumpToday(tester, h, settle: true);
      expect(find.textContaining(RegExp(r'of 0')), findsNothing);
      expect(find.textContaining('studied today'), findsNothing);
      expect(_bar, findsNothing);
    }, variant: bothPlatforms);

    testWidgets('1 h 40 m of 3 h, with a bar a little over half full', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final at = h.instant('2026-10-13', 9);
      await seed(tester, () async {
        await h.addSession(
          task,
          '2026-10-13',
          9,
          0,
          status: SessionStatus.completed,
          startedAt: at,
          endedAt: at.add(const Duration(minutes: 100)),
          actualMinutes: 100,
        );
        await h.addSession(task, '2026-10-13', 18, 0);
        await h.addSession(task, '2026-10-13', 19, 0);
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('1 h 40 m of 3 h studied today'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(_bar);
      expect(bar.value, closeTo(100 / 180, 0.001));
    }, variant: bothPlatforms);

    testWidgets('more studied than planned: the bar is full, the words are '
        'true', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final at = h.instant('2026-10-13', 9);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          9,
          0,
          status: SessionStatus.completed,
          startedAt: at,
          endedAt: at.add(const Duration(minutes: 90)),
          actualMinutes: 90,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('1 h 30 m of 1 h studied today'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(_bar).value, 1.0);
    }, variant: bothPlatforms);

    testWidgets('only ad-hoc study: the minutes count, there is no goal', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final at = h.instant('2026-10-13', 9);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          9,
          0,
          adHoc: true,
          status: SessionStatus.completed,
          startedAt: at,
          endedAt: at.add(const Duration(minutes: 25)),
          actualMinutes: 25,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('25 m studied today'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r' of .* studied today')),
        findsNothing,
      );
      expect(_bar, findsNothing);
    }, variant: bothPlatforms);
  });

  group('deadlines', () {
    testWidgets('the next five open tasks, soonest first', (tester) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await seed(tester, () async {
        for (var i = 1; i <= 6; i++) {
          await h.addTask('Task $i', estimate: 30, date: '2026-10-2$i');
        }
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next deadlines'), findsOneWidget);
      // Essay (16 Oct) plus Task 1..4; Task 5 and 6 are beyond five.
      for (final t in ['Essay', 'Task 1', 'Task 2', 'Task 3', 'Task 4']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      expect(find.text('Task 5'), findsNothing);
      expect(find.text('Task 6'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('layouts', () {
    for (final scale in [1.0, 2.0]) {
      for (final (w, hh) in [
        (360.0, 800.0),
        (700.0, 900.0),
        (1024.0, 768.0),
        (852.0, 393.0),
      ]) {
        testWidgets('active session with a long title, a banner and a plan '
            'at $w x $hh, scale $scale: no overflow, nothing cut off', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final h = todayHarness(now: '2026-10-20 07:00');
          final task = await seedEssay(
            tester,
            h,
            title:
                'Comparative analysis of cellular respiration in '
                'photosynthetic organisms under stress',
          );
          await runningSession(tester, h, task, minutesAgo: 5);
          await seed(tester, () => h.addSession(task, '2026-10-20', 19, 0));
          await pumpToday(tester, h, width: w, height: hh);
          expect(tester.takeException(), isNull);
          expectNoTruncation(tester);
          expect(appButtons(AppButtonKind.filled), findsOneWidget);
        }, variant: bothPlatforms);
      }
    }
  });

  group('accessibility', () {
    for (final dark in [false, true]) {
      testWidgets('active state with banner, ${dark ? 'dark' : 'light'}: tap '
          'targets, labels and contrast', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final h = todayHarness(now: '2026-10-20 07:00');
        final task = await seedEssay(tester, h);
        await runningSession(tester, h, task, minutesAgo: 5);
        await seed(tester, () => h.addSession(task, '2026-10-20', 19, 0));
        await pumpToday(tester, h);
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

      testWidgets('next-session state, ${dark ? 'dark' : 'light'}: tap '
          'targets, labels and contrast', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
        await pumpToday(tester, h, settle: true);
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
    }

    testWidgets('the running timer is announced by whole minutes, not every '
        'second', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 5);
      await pumpToday(tester, h);
      final handle = tester.ensureSemantics();
      final label = find.bySemanticsLabel('5 minutes of 1 hour · Biology');
      expect(label, findsOneWidget);
      // Ten seconds later the spoken label is unchanged and not a live region.
      for (var i = 0; i < 10; i++) {
        await elapse(tester, h, const Duration(seconds: 1));
      }
      expect(label, findsOneWidget);
      expect(tester.getSemantics(label).flagsCollection.isLiveRegion, isFalse);
      // The minute turns: the label moves on once.
      await elapse(tester, h, const Duration(seconds: 50));
      expect(
        find.bySemanticsLabel('6 minutes of 1 hour · Biology'),
        findsOneWidget,
      );
      handle.dispose();
    }, variant: bothPlatforms);
  });

  group('the clock costs nothing when nothing moves', () {
    Future<(PlanHarness, Future<int> Function(Duration))> counted(
      WidgetTester tester,
      Future<void> Function(PlanHarness, String) seedIt,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seedIt(h, task);
      var reads = 0;
      await pumpToday(
        tester,
        h,
        clock: Clock(() {
          reads++;
          return h.now;
        }),
      );
      Future<int> run(Duration by) async {
        final before = reads;
        for (var i = 0; i < by.inSeconds; i++) {
          h.advance(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
        }
        return reads - before;
      }

      return (h, run);
    }

    testWidgets('a running session ticks (the baseline)', (tester) async {
      final (_, run) = await counted(
        tester,
        (h, task) async => runningSession(tester, h, task),
      );
      expect(await run(const Duration(seconds: 20)), greaterThanOrEqualTo(20));
    });

    testWidgets('a paused session reads the clock rarely', (tester) async {
      final (_, run) = await counted(
        tester,
        (h, task) async => seed(
          tester,
          () => h.addSession(
            task,
            '2026-10-13',
            14,
            30,
            status: SessionStatus.paused,
            startedAt: h.now,
            accumulatedSeconds: 60,
          ),
        ),
      );
      expect(await run(const Duration(seconds: 60)), lessThan(5));
    });

    testWidgets('an idle Today reads the clock rarely', (tester) async {
      final (_, run) = await counted(
        tester,
        (h, task) async =>
            seed(tester, () => h.addSession(task, '2026-10-13', 18, 0)),
      );
      expect(await run(const Duration(seconds: 60)), lessThan(5));
    });

    testWidgets('another tab hides Today: the timer stops, and catches up on '
        'return', (tester) async {
      final (h, run) = await counted(
        tester,
        (h, task) async => runningSession(tester, h, task),
      );
      await goToTab(tester, 'Plan');
      // The mini session bar is visible on every tab and keeps its time (one
      // read a second); Today, hidden, would add as many again.
      expect(await run(const Duration(seconds: 30)), inInclusiveRange(25, 40));
      await goToTab(tester, 'Today');
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('5 m of 1 h · Biology'), findsOneWidget, reason: '$h');
    });

    testWidgets('app in the background: the timer stops, and catches up on '
        'resume', (tester) async {
      final (h, run) = await counted(
        tester,
        (h, task) async => runningSession(tester, h, task),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(await run(const Duration(seconds: 30)), lessThan(5));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('5 m of 1 h · Biology'), findsOneWidget, reason: '$h');
    });
  });
}
