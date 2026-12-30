import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/attention_banner.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/dashboard/domain/today_summary.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/presentation/plan_agenda.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_extras.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';

import '../support/fake_zones.dart';
import '../support/onboarding_ui.dart';
import '../support/plan_harness.dart';
import '../support/plan_layout_ui.dart';
import '../support/plan_ui.dart';
import '../support/session_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// The fixes from the Phase 4 design critique: honest Today wording and totals,
/// one set of controls, quiet destructive actions, visible capacity and
/// accessible rows.
void main() {
  /// The task's id with no sessions, and Today on screen.
  Future<(PlanHarness, String)> today(WidgetTester tester) async {
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    await pumpToday(tester, h);
    await settleUi(tester);
    return (h, task);
  }

  Future<void> raise(WidgetTester tester) async {
    appContainer(tester)
        .read(planAttentionProvider.notifier)
        .raise(AttentionKind.taskCreated, 'x');
    await settleUi(tester);
  }

  Future<void> expectGuidelines(WidgetTester tester) async {
    final handle = tester.ensureSemantics();
    await expectLater(
      tester,
      meetsGuideline(isIos ? iOSTapTargetGuideline : androidTapTargetGuideline),
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  }

  group('a plan exists', () {
    final h = todayHarness;
    StudySession session(
      SessionStatus status, {
      int endsIn = 60,
      int accumulated = 0,
      bool pinned = false,
    }) {
      final end = h().now.add(Duration(minutes: endsIn));
      return StudySession(
        id: 's',
        taskId: 't',
        plannedStart: end.subtract(const Duration(hours: 1)),
        plannedEnd: end,
        status: status,
        isPinned: pinned,
        isAdHoc: false,
        accumulatedSeconds: accumulated,
        startedAt: accumulated > 0 ? end : null,
        endedAt: null,
        segmentStartedAt: null,
        actualMinutes: null,
        createdAt: end,
        updatedAt: end,
      );
    }

    test('running, paused, parked or ahead; not missed or finished', () {
      final now = h().now.millisecondsSinceEpoch;
      bool exists(StudySession s) => planExists([s], now);
      expect(planExists(const [], now), isFalse);
      expect(exists(session(SessionStatus.planned)), isTrue);
      expect(exists(session(SessionStatus.planned, endsIn: -1)), isFalse);
      expect(exists(session(SessionStatus.planned, endsIn: 0)), isFalse);
      expect(exists(session(SessionStatus.active, endsIn: -90)), isTrue);
      expect(exists(session(SessionStatus.paused, endsIn: -90)), isTrue);
      expect(
        exists(
          session(
            SessionStatus.planned,
            endsIn: -90,
            accumulated: 600,
            pinned: true,
          ),
        ),
        isTrue,
        reason: 'parked',
      );
      expect(exists(session(SessionStatus.completed)), isFalse);
      expect(exists(session(SessionStatus.skipped)), isFalse);
    });
  });

  group('the banner', () {
    testWidgets('with no sessions it asks for a first plan', (tester) async {
      await today(tester);
      await raise(tester);
      expect(find.text('Not planned yet'), findsOneWidget);
      expect(
        find.text('Make a plan to fit your work into your study times.'),
        findsOneWidget,
      );
      expect(find.text(PlanCopy.attentionTitle), findsNothing);
      expect(find.textContaining('stay where they are'), findsNothing);
      expect(
        appButton(AppButtonKind.secondary, 'Generate plan'),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('only a missed session is no plan either', (tester) async {
      final (h, task) = await today(tester);
      await seed(tester, () => h.addSession(task, '2026-10-13', 9, 0));
      await raise(tester);
      expect(find.text(PlanCopy.firstPlanTitle), findsOneWidget);
    });

    testWidgets('with a session ahead it keeps the plan wording', (
      tester,
    ) async {
      final (h, task) = await today(tester);
      await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
      await raise(tester);
      expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
      expect(find.text(PlanCopy.attentionMessage), findsOneWidget);
      expect(find.text(PlanCopy.firstPlanTitle), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('with no plan and no open task it stays out', (tester) async {
      final h = todayHarness();
      await seed(tester, () => h.addDailyWindow(16 * 60, 21 * 60));
      await pumpToday(tester, h);
      await raise(tester);
      expect(find.text(PlanCopy.firstPlanTitle), findsNothing);
      expect(find.text(PlanCopy.attentionTitle), findsNothing);
    });
  });

  group('the banner and finished work', () {
    testWidgets('only a completed task: no first-plan banner', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.tasks.complete(task));
      await pumpToday(tester, h);
      await raise(tester);
      expect(find.text(PlanCopy.firstPlanTitle), findsNothing);
      expect(find.text(PlanCopy.attentionTitle), findsNothing);
    });
  });

  group('a working or parked session past its end is still the plan', () {
    for (final kind in ['paused', 'parked']) {
      testWidgets('$kind: Plan lists it and Today keeps the plan wording', (
        tester,
      ) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        if (kind == 'paused') {
          await pausedSession(tester, h, task, minutes: 5);
        } else {
          await parkedSession(tester, h, task);
        }
        await pumpToday(tester, h, settle: true);
        await raise(tester);
        expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
        expect(find.text(PlanCopy.firstPlanTitle), findsNothing);
        await goToTab(tester, 'Plan');
        expect(find.text(PlanCopy.noPlanHeadline), findsNothing);
        expect(find.text(PlanCopy.generatePlan), findsNothing);
        expect(find.text(PlanCopy.updatePlan), findsOneWidget);
        expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
      }, variant: bothPlatforms);

      testWidgets('$kind: at large text the upcoming list shows it', (
        tester,
      ) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        if (kind == 'paused') {
          await pausedSession(tester, h, task, minutes: 5);
        } else {
          await parkedSession(tester, h, task);
        }
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpPlan(tester, h, height: 1600);
        expect(find.text(PlanCopy.upcomingHeader), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(PlanAgendaDay),
            matching: find.text('Essay'),
          ),
          findsOneWidget,
        );
      }, variant: bothPlatforms);

      testWidgets('$kind: a study-time change raises the banner', (
        tester,
      ) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        if (kind == 'paused') {
          await pausedSession(tester, h, task, minutes: 5);
        } else {
          await parkedSession(tester, h, task);
        }
        await pumpToday(tester, h, settle: true);
        await asyncDb(
          tester,
          () => h.availability.addWindow(
            const StudyWindowInput(
              dayOfWeek: 6,
              startMinute: 600,
              endMinute: 720,
            ),
          ),
        );
        await settleUi(tester);
        expect(
          appContainer(tester)
              .read(planAttentionProvider)
              .has(AttentionKind.availabilityChanged),
          isTrue,
        );
      });
    }
  });

  group('the banner follows the end of the plan', () {
    /// 15:00, one session 15:30 to 15:45 and the banner raised.
    Future<(PlanHarness, String)> ahead(WidgetTester tester) async {
      final (h, task) = await today(tester);
      await seed(
        tester,
        () => h.addSession(task, '2026-10-13', 15, 30, minutes: 15),
      );
      await raise(tester);
      return (h, task);
    }

    Future<void> to(WidgetTester tester, PlanHarness h, Duration d) =>
        elapse(tester, h, d, step: d);

    testWidgets('Today: before, at and after the end', (tester) async {
      final (h, _) = await ahead(tester);
      await to(tester, h, const Duration(minutes: 44));
      expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
      await to(tester, h, const Duration(minutes: 1));
      expect(find.text(PlanCopy.attentionTitle), findsNothing);
      expect(find.text(PlanCopy.firstPlanTitle), findsOneWidget);
      await to(tester, h, const Duration(minutes: 15));
      expect(find.text(PlanCopy.firstPlanTitle), findsOneWidget);
      expect(find.text(PlanCopy.attentionTitle), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('Plan: before, at and after the end', (tester) async {
      final (h, _) = await ahead(tester);
      await goToTab(tester, 'Plan');
      await to(tester, h, const Duration(minutes: 44));
      expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
      expect(find.text(PlanCopy.noPlanHeadline), findsNothing);
      for (final step in [1, 15]) {
        await to(tester, h, Duration(minutes: step));
        expect(find.text(PlanCopy.attentionTitle), findsNothing);
        // No banner; the unplanned list below the plan has the same title.
        expect(
          find.widgetWithText(AttentionBanner, PlanCopy.firstPlanTitle),
          findsNothing,
        );
        expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
      }
    }, variant: bothPlatforms);

    for (final status in ['active', 'paused']) {
      testWidgets('$status past its end keeps "needs attention"', (
        tester,
      ) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        if (status == 'active') {
          await runningSession(tester, h, task, minutesAgo: 5);
        } else {
          await pausedSession(tester, h, task, minutes: 45);
        }
        await pumpToday(tester, h);
        await raise(tester);
        await to(tester, h, const Duration(minutes: 70));
        expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
        await goToTab(tester, 'Plan');
        expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
      }, variant: bothPlatforms);
    }
  });

  group('the banner with no study times', () {
    testWidgets('Plan asks for study times only; Today keeps the banner', (
      tester,
    ) async {
      final h = todayHarness();
      await seedEssay(tester, h, studyTimes: false);
      await pumpToday(tester, h);
      await raise(tester);
      expect(find.text(PlanCopy.firstPlanTitle), findsOneWidget);
      await goToTab(tester, 'Plan');
      expect(find.text(PlanCopy.noStudyTimesHeadline), findsOneWidget);
      expect(find.text(PlanCopy.firstPlanTitle), findsNothing);
    }, variant: bothPlatforms);
  });

  group('a late first session across a clock change', () {
    Finder inGrid(Finder f) => find.descendant(of: gridFinder, matching: f);

    Future<void> expectBlock(
      WidgetTester tester,
      PlanHarness h, {
      required String date,
      required int hour,
      int minute = 0,
    }) async {
      final ids = await seedStudent(tester, h);
      // Half an hour: nothing crosses midnight and opens the grid at 00:00.
      await seed(
        tester,
        () => h.addSession(ids.essay, date, hour, minute, minutes: 30),
      );
      await pumpPlan(tester, h, width: 1024, height: 900);
      final block = inGrid(find.bySemanticsLabel(RegExp('^Essay,'))).first;
      expect(tester.getSize(block).height, greaterThanOrEqualTo(48));
      expect(
        tester.getRect(inGrid(find.text('Essay')).first).bottom,
        lessThanOrEqualTo(tester.getRect(block).bottom),
      );
    }

    // New York: clocks go forward on 8 March and back on 1 November 2026.
    for (final (name, now, date) in [
      ('spring forward', '2026-03-02 14:00', '2026-03-08'),
      ('fall back', '2026-10-26 13:00', '2026-11-01'),
    ]) {
      testWidgets('$name week: a 23:30 block is whole', (tester) async {
        final handle = tester.ensureSemantics();
        await expectBlock(
          tester,
          PlanHarness(now: now, zone: newYork()),
          date: date,
          hour: 23,
          minute: 30,
        );
        expect(inGrid(find.text('22:00')), findsOneWidget);
        expect(inGrid(find.text('23:00')), findsWidgets);
        handle.dispose();
      }, variant: bothPlatforms);
    }
  });

  group('the banner on Plan', () {
    testWidgets('"No plan yet" says it once; Today keeps the banner', (
      tester,
    ) async {
      await today(tester);
      await raise(tester);
      await goToTab(tester, 'Plan');
      expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
      expect(find.text(PlanCopy.firstPlanTitle), findsNothing);
      await goToTab(tester, 'Today');
      expect(find.text(PlanCopy.firstPlanTitle), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('with a plan it keeps the attention wording', (tester) async {
      final (h, task) = await today(tester);
      await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
      await raise(tester);
      await goToTab(tester, 'Plan');
      expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('studied today', () {
    testWidgets('a running session counts its whole minutes and moves on', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 11);
      await pumpToday(tester, h);
      expect(find.text('11 m of 1 h studied today'), findsOneWidget);
      // One minute of fake time too: the page wakes on the whole minute.
      await elapse(
        tester,
        h,
        const Duration(minutes: 1),
        step: const Duration(minutes: 1),
      );
      expect(find.text('12 m of 1 h studied today'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a paused one counts too, and the bar speaks its value', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await pausedSession(tester, h, task, seconds: 15 * 60 + 59);
      await pumpToday(tester, h, settle: true);
      expect(find.text('15 m of 1 h studied today'), findsOneWidget);
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('15 minutes of 1 hour studied today'),
        ),
        isSemantics(value: '25 percent'),
      );
      handle.dispose();
    }, variant: bothPlatforms);

    test('completed plus running, parked, and a session over midnight', () {
      final h = todayHarness();
      final zone = h.zone;
      final now = h.now.millisecondsSinceEpoch;
      final today = zone.fromInstant(now).date;
      StudySession s(
        String id,
        SessionStatus status, {
        required String date,
        int hour = 12,
        int seconds = 0,
        int? actual,
        bool running = false,
      }) {
        final start = h.instant(date, hour);
        return StudySession(
          id: id,
          taskId: 't',
          plannedStart: start,
          plannedEnd: start.add(const Duration(hours: 1)),
          status: status,
          isPinned: false,
          isAdHoc: false,
          accumulatedSeconds: seconds,
          actualMinutes: actual,
          startedAt: start,
          endedAt: null,
          segmentStartedAt: running
              ? h.now.subtract(const Duration(minutes: 3))
              : null,
          createdAt: start,
          updatedAt: start,
        );
      }

      int studied(List<StudySession> sessions, {int back = 0}) => todayProgress(
        sessions,
        today: today.addDays(-back),
        zone: zone,
        nowUtcMs: now,
      ).studiedMinutes;

      final done = s(
        'd',
        SessionStatus.completed,
        date: '2026-10-13',
        hour: 9,
        actual: 30,
      );
      final live = s(
        'a',
        SessionStatus.active,
        date: '2026-10-13',
        hour: 14,
        seconds: 120,
        running: true,
      );
      final parked = s(
        'p',
        SessionStatus.planned,
        date: '2026-10-13',
        hour: 10,
        seconds: 600,
      );
      expect(studied([done, live]), 35);
      expect(studied([done, parked]), 40);
      // Begun yesterday at 23:00 and still running: yesterday's, as it will be
      // once completed.
      final overnight = s(
        'n',
        SessionStatus.paused,
        date: '2026-10-12',
        hour: 23,
        seconds: 300,
      );
      expect(studied([overnight]), 0);
      expect(studied([overnight], back: 1), 5);
    });
  });

  group('Skip is one step away', () {
    /// A paused session, with its timer or detail open.
    Future<(PlanHarness, String)> paused(
      WidgetTester tester,
      String where,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await pausedSession(tester, h, task);
      await pumpToday(tester, h, settle: true);
      if (where == 'timer') {
        await tapAndSettle(tester, blockText('More'));
        await tapAndSettle(tester, find.text('Open timer'));
      } else if (where == 'detail') {
        await pushRoute(
          tester,
          Routes.sessionDetail(Routes.today),
          params: {'id': id},
        );
      }
      return (h, id);
    }

    for (final where in ['today', 'timer', 'detail']) {
      testWidgets('on $where: one filled button; Skip asks first; a double tap '
          'writes once', (tester) async {
        final (h, id) = await paused(tester, where);
        expect(appButtons(AppButtonKind.filled), findsOneWidget);
        // Today's More holds two actions, so it stays a menu. Elsewhere Skip
        // was the only one, so the button says it.
        if (where == 'today') {
          expect(find.text('Skip'), findsNothing);
          final more = find.text('More').last;
          // Two quick taps open one list.
          await tester.tap(more);
          await tester.tap(more, warnIfMissed: false);
          await settleUi(tester);
          if (isIos) {
            expect(find.byType(CupertinoActionSheet), findsOneWidget);
            expect(
              tester
                  .widget<CupertinoActionSheetAction>(
                    find.widgetWithText(CupertinoActionSheetAction, 'Skip'),
                  )
                  .isDestructiveAction,
              isFalse,
            );
          } else {
            final text = tester.widget<Text>(find.text('Skip'));
            expect(
              text.style?.color,
              isNot(
                Theme.of(tester.element(find.text('Skip'))).colorScheme.error,
              ),
            );
          }
          await tapAndSettle(tester, find.text('Skip'));
        } else {
          expect(find.text('More'), findsNothing);
          final skip = find.text('Skip').last;
          await tester.ensureVisible(skip);
          await tester.tap(skip);
          await tester.tap(skip, warnIfMissed: false);
          await settleUi(tester);
        }

        // Skip asks first: nothing is written by choosing it.
        expect(find.text('Skip this session?'), findsOneWidget);
        expect(await statusOf(tester, h, id), SessionStatus.paused);
        await tester.tap(saveButton('Skip session'));
        await tester.tap(saveButton('Skip session'), warnIfMissed: false);
        await settleUi(tester);
        expect(await statusOf(tester, h, id), SessionStatus.skipped);
        expect(
          appContainer(tester)
              .read(planAttentionProvider)
              .reasons
              .where((r) => r.kind == AttentionKind.sessionSkipped),
          hasLength(1),
        );
      }, variant: bothPlatforms);
    }

    testWidgets('two presses before the list is up open one', (tester) async {
      await paused(tester, 'today');
      // Keyboard and screen-reader presses skip the pointer block a new route
      // puts up, so call the button itself.
      final button = tester.widget<AppButton>(
        find.ancestor(of: blockText('More'), matching: find.byType(AppButton)),
      );
      button.onPressed!();
      button.onPressed!();
      await settleUi(tester);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('This session'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('closing the list writes nothing', (tester) async {
      final (h, id) = await paused(tester, 'today');
      await tapAndSettle(tester, blockText('More'));
      if (isIos) {
        await tapAndSettle(tester, find.text('Cancel'));
      } else {
        await tester.tapAt(const Offset(10, 10));
        await settleUi(tester);
      }
      expect(await statusOf(tester, h, id), SessionStatus.paused);
      expect(find.text('Skip this session?'), findsNothing);
    }, variant: bothPlatforms);

    for (final dark in [false, true]) {
      testWidgets('guidelines on Today, timer and list, '
          '${dark ? 'dark' : 'light'}', (tester) async {
        if (dark) {
          tester.platformDispatcher.platformBrightnessTestValue =
              Brightness.dark;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
        }
        await paused(tester, 'today');
        await expectGuidelines(tester);
        await tapAndSettle(tester, blockText('More'));
        await expectGuidelines(tester);
        await tapAndSettle(tester, find.text('Open timer'));
        await expectGuidelines(tester);
        await tapAndSettle(tester, find.text('Skip'));
        await expectGuidelines(tester);
      }, variant: bothPlatforms);
    }
  });

  group('the timer names its unit', () {
    for (final (ago, clock, unit) in [
      (5, '5:00', 'Minutes and seconds studied'),
      (59, '59:00', 'Minutes and seconds studied'),
      (60, '1:00:00', 'Hours, minutes and seconds studied'),
    ]) {
      testWidgets('after $ago minutes: $clock', (tester) async {
        final h = todayHarness();
        final task = await seedEssay(tester, h);
        await runningSession(tester, h, task, minutesAgo: ago);
        await pumpToday(tester, h);
        await tapAndSettle(tester, blockText('Open timer'));
        expect(find.text(clock), findsOneWidget);
        expect(find.text(unit), findsOneWidget);
      }, variant: bothPlatforms);
    }
  });

  group('session detail layout', () {
    for (final scale in [1.0, 2.0]) {
      for (final (w, hh) in [
        (360.0, 800.0),
        (700.0, 900.0),
        (1024.0, 768.0),
        (852.0, 393.0),
      ]) {
        testWidgets('${w}x$hh at text $scale: Remove is last, apart, and '
            'clears the mini bar', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final h = todayHarness();
          final task = await seedEssay(tester, h);
          final id = (await seed(
            tester,
            () => h.addSession(task, '2026-10-13', 18, 0),
          )).id;
          // Another task runs, so the mini bar sits under this page.
          await runningSession(tester, h, task);
          await pumpToday(tester, h, width: w, height: hh);
          await pushRoute(
            tester,
            Routes.sessionDetail(Routes.today),
            params: {'id': id},
          );
          expect(tester.takeException(), isNull);
          expectNoTruncation(tester);
          // Before scrolling, on the tall windows where nothing is half under
          // the app bar or the mini bar.
          if (scale == 1.0 && hh >= 700) await expectGuidelines(tester);
          Finder detail(Finder f) => find.descendant(
            of: find.byType(SessionDetailScreen),
            matching: f,
          );
          expect(detail(appButtons(AppButtonKind.filled)), findsOneWidget);
          expect(detail(find.text('Skip')), findsOneWidget);
          final remove = detail(find.text('Remove session'));
          await tester.ensureVisible(remove);
          await settleUi(tester);
          final removeRect = tester.getRect(remove);
          expect(
            removeRect.top,
            greaterThan(tester.getRect(detail(find.text('Edit time'))).bottom),
          );
          expect(
            removeRect.bottom,
            lessThanOrEqualTo(tester.getRect(miniBar).top),
          );
        }, variant: bothPlatforms);
      }
    }
  });

  group('capacity is visible', () {
    testWidgets('the chosen day says its planned time', (tester) async {
      final h = layoutHarness();
      await seedWeek(tester, h);
      await pumpPlan(tester, h, width: 400);
      expect(find.text('45 m of study'), findsOneWidget);
      await tapAndSettle(tester, find.text('13'));
      expect(find.text('1 h 45 m of study'), findsOneWidget);
      // An empty day has no number to say.
      await tapAndSettle(tester, find.text('17'));
      expect(find.textContaining(RegExp(r'[hm] planned$')), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a grid title uses the lines its block has, then an ellipsis', (
      tester,
    ) async {
      final h = layoutHarness();
      final ids = await seedStudent(tester, h);
      const long = 'Electroencephalography';
      await seed(tester, () async {
        final t = await h.addTask(long, date: '2026-10-30');
        await h.addSession(t.id, '2026-10-13', 16, 0);
        await h.addSession(ids.essay, '2026-10-14', 16, 0);
      });
      await pumpPlan(tester, h, width: 1024);
      // The first: the tray beside the hours names it too.
      final text = tester.widget<Text>(
        find.descendant(of: gridFinder, matching: find.text(long)).first,
      );
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.maxLines, greaterThan(1));
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    for (final (width, height) in [
      (700.0, 900.0),
      (1024.0, 768.0),
      (1180.0, 820.0),
    ]) {
      for (final (hour, minute) in [
        (8, 0),
        (18, 0),
        (19, 0),
        (23, 0),
        (23, 30),
      ]) {
        testWidgets('$width x $height, first session at $hour:$minute: it '
            'shows under the header without scrolling', (tester) async {
          final handle = tester.ensureSemantics();
          final h = layoutHarness();
          final ids = await seedStudent(tester, h);
          // At 23:30 half an hour: an hour would cross midnight and open the
          // grid at 00:00.
          await seed(
            tester,
            () => h.addSession(
              ids.essay,
              '2026-10-13',
              hour,
              minute,
              minutes: 60 - minute,
            ),
          );
          await pumpPlan(tester, h, width: width, height: height);
          await raise(tester);
          Finder inGrid(Finder f) =>
              find.descendant(of: gridFinder, matching: f);
          // The first: the tray beside the hours names it too.
          final title = inGrid(find.text('Essay')).first;
          final block = inGrid(find.bySemanticsLabel(RegExp('^Essay,'))).first;
          expect(title.hitTestable(), findsOneWidget);
          expect(inGrid(find.text('13')).hitTestable(), findsOneWidget);
          expect(find.text(PlanCopy.updatePlan).hitTestable(), findsOneWidget);
          expect(find.byType(AttentionBanner).hitTestable(), findsOneWidget);
          expect(tester.getSize(block).height, greaterThanOrEqualTo(48));
          expect(
            tester.getRect(title).bottom,
            lessThanOrEqualTo(tester.getRect(block).bottom),
          );
          if (hour == 23) {
            // Two hours at least, and the block at its true start.
            final label = inGrid(find.text('23:00')).first;
            expect(inGrid(find.text('22:00')), findsOneWidget);
            expect(inGrid(find.text('21:00')), findsNothing);
            expect(
              tester.getRect(block).top - tester.getRect(label).top,
              closeTo(64 * minute / 60, 1),
            );
          }
          final page = tester.state<ScrollableState>(
            find
                .ancestor(of: gridFinder, matching: find.byType(Scrollable))
                .first,
          );
          expect(page.position.pixels, 0);
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }

    testWidgets('the tray reads "Not planned yet" and offers study times', (
      tester,
    ) async {
      final h = layoutHarness();
      await seedWeek(tester, h);
      await pumpPlan(tester, h, width: 1024);
      Finder tray(Finder f) =>
          find.descendant(of: find.byType(UnscheduledTray), matching: f);
      expect(tray(find.text('Not planned yet')), findsOneWidget);
      expect(tray(find.text("Doesn't fit")), findsNothing);
      await tester.tap(tray(find.text('Add study time')));
      await tester.pumpAndSettle();
      expect(find.text('Every week'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('accessibility', () {
    testWidgets('a preset is one enabled checkbox with its state', (
      tester,
    ) async {
      final h = todayHarness();
      await pumpOnboarding(tester, h);
      await getStarted(tester);
      final handle = tester.ensureSemantics();
      final row = find.bySemanticsLabel(RegExp('^Weekday evenings'));
      expect(row, findsOneWidget);
      expect(
        tester.getSemantics(row),
        isSemantics(
          hasEnabledState: true,
          isEnabled: true,
          hasCheckedState: true,
          isChecked: false,
          hasTapAction: true,
        ),
      );
      await tapText(tester, 'Weekday evenings 18–21');
      expect(
        tester.getSemantics(row),
        isSemantics(isEnabled: true, isChecked: true),
      );
      expect(find.text(OnboardingCopy.continueLabel), findsOneWidget);
      handle.dispose();
    }, variant: bothPlatforms);
  });
}
