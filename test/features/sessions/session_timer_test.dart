import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/session_timer_screen.dart';

import '../../support/a11y_ui.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The session timer (UX_FLOWS §7): large tabular time against the plan, state,
/// Pause or Resume, Complete and Skip.
void main() {
  /// A harness with Essay and a session started [minutesAgo] minutes before
  /// "now" (a 1 h plan), the timer open on top of Today.
  Future<(PlanHarness, String)> openTimer(
    WidgetTester tester, {
    int minutesAgo = 5,
    String now = '2026-10-13 07:00',
    double width = 400,
    double height = 900,
    ZoneConverter? zone,
    Clock? clock,
  }) async {
    final h = todayHarness(now: now);
    final task = await seedEssay(tester, h);
    final id = await runningSession(tester, h, task, minutesAgo: minutesAgo);
    await pumpToday(
      tester,
      h,
      width: width,
      height: height,
      zone: zone,
      clock: clock,
    );
    // Past the long-running line Today asks first, over its own buttons.
    final keep = find.text('Keep studying');
    if (keep.evaluate().isNotEmpty) await tapAndSettle(tester, keep);
    await tapAndSettle(tester, blockText('Open timer'));
    expect(find.byType(SessionTimerScreen), findsOneWidget);
    return (h, id);
  }

  String? clockText(WidgetTester tester) {
    final text = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.data != null &&
          RegExp(r'^\d+:\d\d(:\d\d)?$').hasMatch(w.data!),
    );
    return text.evaluate().isEmpty
        ? null
        : tester.widget<Text>(text.first).data;
  }

  group('what it shows', () {
    testWidgets('active: task, subject, the clock, the plan, the state and '
        'three buttons', (tester) async {
      await openTimer(tester);
      expect(find.text('Study timer'), findsOneWidget);
      expect(find.text('Essay'), findsOneWidget);
      expect(find.text('Biology'), findsOneWidget);
      expect(clockText(tester), '5:00');
      expect(find.text('1 h planned'), findsOneWidget);
      expect(find.text('Studying'), findsOneWidget);
      expect(appButton(AppButtonKind.filled, 'Pause'), findsOneWidget);
      expect(appButton(AppButtonKind.secondary, 'Complete'), findsOneWidget);
      expect(appButton(AppButtonKind.text, 'Skip'), findsOneWidget);
      expect(barShown(tester), isFalse, reason: 'hidden on the timer');
    }, variant: bothPlatforms);

    testWidgets('the clock uses tabular figures and counts each second', (
      tester,
    ) async {
      final (h, _) = await openTimer(tester);
      final style = tester
          .widget<Text>(find.text('5:00'))
          .style!
          .fontFeatures!
          .map((f) => f.feature);
      expect(style, contains('tnum'));
      await elapse(tester, h, const Duration(seconds: 7));
      expect(clockText(tester), '5:07');
    }, variant: bothPlatforms);

    testWidgets('paused: "Paused", Resume, the clock frozen', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await pausedSession(tester, h, task);
      await pumpToday(tester, h, settle: true);
      await tapAndSettle(tester, blockText('More'));
      await tapAndSettle(tester, find.text('Open timer'));
      expect(clockText(tester), '12:34');
      expect(find.text('Paused'), findsOneWidget);
      expect(appButton(AppButtonKind.filled, 'Resume'), findsOneWidget);
      await elapse(tester, h, const Duration(hours: 1));
      expect(clockText(tester), '12:34');
    }, variant: bothPlatforms);

    testWidgets('parked past its end: reads as paused; Resume continues it', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await parkedSession(tester, h, task);
      await pumpToday(tester, h, settle: true);
      await tapAndSettle(tester, blockText('More'));
      await tapAndSettle(tester, find.text('Open timer'));
      expect(clockText(tester), '10:00');
      expect(find.text('Paused'), findsOneWidget);
      await tapAndSettle(tester, find.text('Resume'));
      expect(await statusOf(tester, h, id), SessionStatus.active);
      expect(find.text('Studying'), findsOneWidget);
      expect(clockText(tester), '10:00');
    }, variant: bothPlatforms);

    testWidgets('no session: says so; reaching the route by hand is safe', (
      tester,
    ) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await pumpToday(tester, h, settle: true);
      unawaited(
        GoRouter.of(tester.element(find.byType(Scaffold).first))
            .pushNamed<void>(Routes.timer(Routes.today)),
      );
      await tester.pumpAndSettle();
      expect(find.text('No session is running'), findsOneWidget);
      expect(appButtons(AppButtonKind.filled), findsNothing);
    }, variant: bothPlatforms);

    testWidgets(
      'no session at 320 dp and text 3.0: the words scroll into view',
      (tester) async {
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = todayHarness();
        await seedEssay(tester, h);
        await pumpToday(tester, h, settle: true, width: 320, height: 568);
        unawaited(
          GoRouter.of(tester.element(find.byType(Scaffold).first))
              .pushNamed<void>(Routes.timer(Routes.today)),
        );
        await tester.pumpAndSettle();
        tester.platformDispatcher.textScaleFactorTestValue = 3;
        await tester.pumpAndSettle();
        // The iOS tab bar itself overflows at this size (LEARNING.md).
        tester.takeException();
        final message = find.text('Start one from Today or the Plan.');
        // By hand: ensureVisible would scroll a page the student cannot.
        await tester.dragFrom(const Offset(160, 400), const Offset(0, -900));
        await tester.pumpAndSettle();
        // Its last line ends where the scroll view does, not below it.
        final view = find
            .ancestor(of: message, matching: find.byType(Scrollable))
            .first;
        expect(
          tester.getRect(message).bottom,
          lessThanOrEqualTo(tester.getRect(view).bottom),
        );
        expect(
          tester.state<ScrollableState>(view).position.pixels,
          greaterThan(0),
        );
        expect(tester.takeException(), isNull);
      },
      variant: bothPlatforms,
    );
  });

  group('at and past the planned end', () {
    testWidgets('49:59, 50:00 and one minute over (a 50 minute plan)', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final started = h.now.subtract(const Duration(minutes: 49, seconds: 58));
      await seed(
        tester,
        () => h.sessions.create(
          NewStudySession(
            taskId: task,
            plannedStart: started,
            plannedEnd: started.add(const Duration(minutes: 50)),
            status: SessionStatus.active,
            startedAt: started,
            segmentStartedAt: started,
          ),
        ),
      );
      await pumpToday(tester, h);
      await tapAndSettle(tester, blockText('Open timer'));
      await elapse(tester, h, const Duration(seconds: 1));
      expect(clockText(tester), '49:59');
      expect(find.text('Studying'), findsOneWidget);
      expect(find.textContaining('over'), findsNothing);

      await elapse(tester, h, const Duration(seconds: 1));
      expect(clockText(tester), '50:00');
      expect(find.text('Planned time reached'), findsOneWidget);
      expect(find.text('50 m planned'), findsOneWidget);
      expect(find.textContaining('over'), findsNothing, reason: 'not yet over');

      await elapse(tester, h, const Duration(seconds: 59));
      expect(find.textContaining('over'), findsNothing);
      await elapse(tester, h, const Duration(seconds: 1));
      expect(clockText(tester), '51:00');
      expect(find.text('50 m planned · 1 m over'), findsOneWidget);
      expect(
        appButton(AppButtonKind.filled, 'Pause'),
        findsOneWidget,
        reason: 'nothing stops by itself',
      );
    }, variant: bothPlatforms);

    testWidgets('+59 minutes past the plan: no question; +61: asked, '
        'prefilled with the plan; Keep studying leaves it running', (
      tester,
    ) async {
      final (h, id) = await openTimer(tester, minutesAgo: 118);
      // 118 min on a 60 min plan: +58.
      await elapse(tester, h, const Duration(minutes: 1));
      expect(clockText(tester), '1:59:00');
      expect(find.text('Still studying Essay?'), findsNothing);
      await elapse(tester, h, const Duration(minutes: 1));
      await settleUi(tester);
      expect(clockText(tester), '2:00:00', reason: 'exactly +60: no question');
      expect(find.text('Still studying Essay?'), findsNothing);
      await elapse(tester, h, const Duration(minutes: 1, seconds: 1));
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsOneWidget);
      expect(fieldText(tester), '60');
      await tapAndSettle(tester, find.text('Keep studying'));
      expect(await statusOf(tester, h, id), SessionStatus.active);
      expect(find.text('Study timer'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('opening the timer 61 minutes past the plan asks at once, '
        'and Save completes and closes it', (tester) async {
      final (h, id) = await openTimer(tester, minutesAgo: 121);
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsOneWidget);
      await tapAndSettle(tester, find.text('Save'));
      expect(await statusOf(tester, h, id), SessionStatus.completed);
      expect((await stored(tester, h, id)).actualMinutes, 60);
      expect(find.text('Study timer'), findsNothing, reason: 'it closed');
    }, variant: bothPlatforms);

    testWidgets(
      'Enter on opening saves nothing; Tab to Save then Enter saves',
      (tester) async {
        final (h, id) = await openTimer(tester, minutesAgo: 121);
        await settleUi(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settleUi(tester);
        expect(find.text('Still studying Essay?'), findsOneWidget);
        expect(await statusOf(tester, h, id), SessionStatus.active);
        expect((await stored(tester, h, id)).actualMinutes, isNull);

        for (var i = 0; i < 8; i++) {
          await tab(tester);
          final node = FocusManager.instance.primaryFocus!.context!;
          final onField =
              node.findAncestorWidgetOfExactType<EditableText>() != null;
          if (!onField &&
              describeFocus(FocusManager.instance.primaryFocus!)
                  .contains('Save')) {
            break;
          }
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settleUi(tester);
        expect(await statusOf(tester, h, id), SessionStatus.completed);
        expect((await stored(tester, h, id)).actualMinutes, 60);
      },
      variant: bothPlatforms,
    );
  });

  group('actions', () {
    testWidgets('Pause then Resume: stored, 20 cycles do not drift', (
      tester,
    ) async {
      final (h, id) = await openTimer(tester, minutesAgo: 1);
      for (var i = 0; i < 20; i++) {
        await tapAndSettle(tester, find.text('Pause'));
        expect(await statusOf(tester, h, id), SessionStatus.paused);
        h.advance(const Duration(seconds: 30));
        await tapAndSettle(tester, find.text('Resume'));
        expect(await statusOf(tester, h, id), SessionStatus.active);
        h.advance(const Duration(seconds: 3));
      }
      await tapAndSettle(tester, find.text('Pause'));
      // 60 s before + 20 x (about 0.8 s of dialog time is fake) + 20 x 3 s.
      final s = await stored(tester, h, id);
      expect(s.accumulatedSeconds % 1, 0);
      expect(s.accumulatedSeconds, greaterThanOrEqualTo(60 + 20 * 3));
      expect(s.accumulatedSeconds, lessThan(60 + 20 * 3 + 40));
    }, variant: bothPlatforms);

    testWidgets('Complete: the sheet, then the timer closes and nothing is '
        'left running', (tester) async {
      final (h, id) = await openTimer(tester);
      await tapAndSettle(tester, find.text('Complete'));
      expect(fieldText(tester), '5');
      await tapAndSettle(tester, saveButton());
      expect(await statusOf(tester, h, id), SessionStatus.completed);
      expect(find.text('Study timer'), findsNothing);
      expect(barShown(tester), isFalse);
    }, variant: bothPlatforms);

    testWidgets('Skip: the sheet, the banner appears once, the timer closes', (
      tester,
    ) async {
      final (h, id) = await openTimer(tester);
      await tapAndSettle(tester, find.text('Skip'));
      await tapAndSettle(tester, find.text('Skip session'));
      expect(await statusOf(tester, h, id), SessionStatus.skipped);
      expect(find.text('Study timer'), findsNothing);
      final reasons = appContainer(tester).read(planAttentionProvider).reasons;
      expect(
        reasons.where((r) => r.kind == AttentionKind.sessionSkipped).length,
        1,
      );
    }, variant: bothPlatforms);

    testWidgets('a double tap on Pause writes once', (tester) async {
      final (h, id) = await openTimer(tester);
      await tester.tap(find.text('Pause'));
      await tester.tap(find.text('Pause'), warnIfMissed: false);
      await settleUi(tester);
      expect(await statusOf(tester, h, id), SessionStatus.paused);
      final writes = (await stored(tester, h, id)).accumulatedSeconds;
      expect(writes, 300);
    }, variant: bothPlatforms);

    testWidgets('finished elsewhere meanwhile: the timer closes by itself', (
      tester,
    ) async {
      final (h, id) = await openTimer(tester);
      await seed(tester, () => h.sessions.complete(id, actualMinutes: 5));
      await settleUi(tester);
      expect(find.text('Study timer'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('the clock', () {
    testWidgets('midnight: a session across it keeps counting', (tester) async {
      // 23:50 local in Manila is 15:50 UTC.
      final (h, _) = await openTimer(tester, now: '2026-10-13 15:50');
      await elapse(tester, h, const Duration(minutes: 30));
      expect(clockText(tester), '35:00');
      final local = h.zone.fromInstant(h.now.millisecondsSinceEpoch);
      expect(
        local.date.toString(),
        contains('10-14'),
        reason: 'after midnight',
      );
    }, variant: bothPlatforms);

    testWidgets('a daylight-saving day counts real time, not wall time', (
      tester,
    ) async {
      // New York, Sunday 1 Nov 2026: 01:30 EDT, one hour later it is 01:30
      // EST again. The wall clock moved 0 minutes, the student studied 60.
      final zone = newYork();
      final h = todayHarness(now: '2026-11-01 05:30'); // 01:30 EDT
      final task = await seedEssay(tester, h);
      final id = await runningSession(
        tester,
        h,
        task,
        minutesAgo: 0,
        minutes: 180,
      );
      await pumpToday(tester, h, zone: zone);
      await tapAndSettle(tester, blockText('Open timer'));
      await elapse(tester, h, const Duration(hours: 1));
      expect(clockText(tester), '1:00:00');
      expect(find.text('Studying'), findsOneWidget);
      expect(await statusOf(tester, h, id), SessionStatus.active);
    }, variant: bothPlatforms);

    testWidgets('a time-zone change does not touch the elapsed time', (
      tester,
    ) async {
      final (_, _) = await openTimer(
        tester,
        zone: fixedOffset(const Duration(hours: 8)),
      );
      expect(clockText(tester), '5:00');
      await tester.pumpWidget(const SizedBox());
      final (_, _) = await openTimer(
        tester,
        zone: fixedOffset(const Duration(hours: -8)),
      );
      expect(clockText(tester), '5:00');
    });

    testWidgets('the clock moved back 10 minutes: no negative time, counting '
        'resumes when it passes the start again', (tester) async {
      final (h, _) = await openTimer(tester);
      h.advance(const Duration(minutes: -10));
      await tester.pump(const Duration(seconds: 1));
      expect(clockText(tester), '0:00');
      // The session started 5 minutes before the original "now": back at that
      // instant it reads 0:00, five seconds later 0:05.
      await elapse(tester, h, const Duration(minutes: 5));
      expect(clockText(tester), '0:00');
      await elapse(tester, h, const Duration(seconds: 5));
      expect(clockText(tester), '0:05');
    }, variant: bothPlatforms);
  });

  group('the cost of the clock', () {
    Future<(PlanHarness, int Function())> counted(WidgetTester tester) async {
      var reads = 0;
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await pumpToday(
        tester,
        h,
        clock: Clock(() {
          reads++;
          return h.now;
        }),
      );
      await tapAndSettle(tester, blockText('Open timer'));
      return (h, () => reads);
    }

    Future<int> run(
      WidgetTester tester,
      PlanHarness h,
      int Function() reads,
      int seconds,
    ) async {
      final before = reads();
      for (var i = 0; i < seconds; i++) {
        h.advance(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      return reads() - before;
    }

    testWidgets('visible: a read a second (the baseline)', (tester) async {
      final (h, reads) = await counted(tester);
      expect(await run(tester, h, reads, 20), greaterThanOrEqualTo(20));
    });

    testWidgets('the app in the background: nothing ticks; resuming catches '
        'up at once', (tester) async {
      final (h, reads) = await counted(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(await run(tester, h, reads, 30), lessThan(5));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(clockText(tester), '5:30');
    });

    testWidgets('paused: no timer at all', (tester) async {
      final (h, reads) = await counted(tester);
      await tapAndSettle(tester, find.text('Pause'));
      expect(await run(tester, h, reads, 60), lessThan(5));
    });

    testWidgets('covered by another page: the timer stops (only the bar '
        'ticks)', (tester) async {
      final (h, reads) = await counted(tester);
      final id = (await tester.runAsync(h.sessions.live))!.id;
      unawaited(
        GoRouter.of(tester.element(find.byType(Scaffold).first))
            .pushNamed<void>(
              Routes.sessionDetail(Routes.today),
              pathParameters: {'id': id},
            ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      // The bar returns under the detail page; the timer under it is hidden.
      expect(barShown(tester), isTrue);
      final covered = await run(tester, h, reads, 30);
      expect(covered, inInclusiveRange(25, 40), reason: 'one ticker, not two');
    });
  });

  group('screen readers', () {
    testWidgets('the state is announced when it changes, the digits never', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final started = h.now.subtract(const Duration(minutes: 49, seconds: 50));
      await seed(
        tester,
        () => h.sessions.create(
          NewStudySession(
            taskId: task,
            plannedStart: started,
            plannedEnd: started.add(const Duration(minutes: 50)),
            status: SessionStatus.active,
            startedAt: started,
            segmentStartedAt: started,
          ),
        ),
      );
      await pumpToday(tester, h);
      await tapAndSettle(tester, blockText('Open timer'));
      final handle = tester.ensureSemantics();

      // The ticking digits are not in the tree for a screen reader.
      expect(find.bySemanticsLabel(RegExp(r'^\d+:\d\d$')), findsNothing);
      SemanticsNode state(String label) =>
          tester.getSemantics(find.text(label));
      expect(state('Studying').flagsCollection.isLiveRegion, isTrue);
      final labels = <String>{};
      for (var i = 0; i < 5; i++) {
        await elapse(tester, h, const Duration(seconds: 1));
        labels.add(state('Studying').label);
      }
      expect(labels, {
        'Studying',
      }, reason: 'five seconds, one state, nothing new to say');
      await elapse(tester, h, const Duration(seconds: 6));
      expect(find.text('Planned time reached'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Planned time reached')).label,
        'Planned time reached',
      );
      expect(
        find.bySemanticsLabel('50 minutes of 50 minutes planned'),
        findsOneWidget,
        reason: 'whole minutes only',
      );
      handle.dispose();
    });

    testWidgets('the time over is said in words, by whole minutes, and '
        'nothing about the time is announced by itself', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final started = h.now.subtract(const Duration(minutes: 51, seconds: 5));
      await seed(
        tester,
        () => h.sessions.create(
          NewStudySession(
            taskId: task,
            plannedStart: started,
            plannedEnd: started.add(const Duration(minutes: 50)),
            status: SessionStatus.active,
            startedAt: started,
            segmentStartedAt: started,
          ),
        ),
      );
      await pumpToday(tester, h);
      await tapAndSettle(tester, blockText('Open timer'));
      final handle = tester.ensureSemantics();
      SemanticsNode progress() => tester.getSemantics(
        find.bySemanticsLabel(RegExp('of 50 minutes planned')),
      );
      expect(
        progress().label,
        '51 minutes of 50 minutes planned, 1 minute over',
      );
      final labels = <String>{};
      for (var i = 0; i < 5; i++) {
        await elapse(tester, h, const Duration(seconds: 1));
        labels.add(progress().label);
        expect(progress().flagsCollection.isLiveRegion, isFalse);
      }
      expect(labels, hasLength(1), reason: 'not every second');
      await elapse(tester, h, const Duration(minutes: 1));
      expect(progress().label, endsWith(', 2 minutes over'));
      expect(progress().flagsCollection.isLiveRegion, isFalse);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('tap targets, labels and contrast', (tester) async {
      await openTimer(tester);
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
            'nothing cut off, the panel at most 560 wide', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final h = todayHarness();
          final task = await seedEssay(tester, h, title: long);
          await runningSession(tester, h, task, minutesAgo: 75);
          await pumpToday(tester, h, width: w, height: hh);
          // Two columns at medium width keep "Open timer" under More.
          final medium = w >= 600 && w < 840;
          final open = blockText(medium ? 'More' : 'Open timer');
          await tester.ensureVisible(open);
          await settleUi(tester);
          await tapAndSettle(tester, open);
          if (medium) await tapAndSettle(tester, find.text('Open timer'));
          expect(find.byType(SessionTimerScreen), findsOneWidget);
          expect(tester.takeException(), isNull);
          expectNoTruncation(tester);
          final column = tester.getRect(
            find.descendant(
              of: find.byType(SessionTimerScreen),
              matching: find.text(long),
            ),
          );
          expect(column.width, lessThanOrEqualTo(560 + 0.5));
          if (w >= 600) {
            final center = column.left + column.width / 2;
            // A centered panel: its middle is near the middle of the content.
            expect(center, greaterThan(w * 0.3));
          }
          final buttons = find.descendant(
            of: find.byType(SessionTimerScreen),
            matching: appButtons(AppButtonKind.filled),
          );
          await tester.ensureVisible(buttons);
          expect(tester.getRect(buttons).right, lessThanOrEqualTo(w + 0.5));
        }, variant: bothPlatforms);
      }
    }
  });
}
