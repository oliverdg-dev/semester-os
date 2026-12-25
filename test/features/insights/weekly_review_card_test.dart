import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/recompute_service.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/application/session_providers.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/fake_zones.dart';
import '../../support/insights_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/review_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

const _sentence = 'You studied 45 m of 1 h planned in the last 7 days.';

Finder _card() => find.text('Open review');

class _MovableZone implements ZoneConverter {
  _MovableZone(this.current);

  ZoneConverter current;

  @override
  int toInstant(CivilDateTime civil) => current.toInstant(civil);

  @override
  CivilDateTime fromInstant(int utcMs) => current.fromInstant(utcMs);

  @override
  Duration offsetAt(int utcMs) => current.offsetAt(utcMs);
}

Future<PlanHarness> _home(
  WidgetTester tester, {
  Future<void> Function(PlanHarness h)? seeding,
  PlanHarness? harness,
  double width = 400,
}) async {
  final h = harness ?? todayHarness();
  await tester.runAsync(() => (seeding ?? seedReview)(h));
  await pumpHome(tester, h, width: width);
  return h;
}

/// Moves the clock and lets the card's timer fire.
Future<void> _wait(WidgetTester tester, PlanHarness h, Duration by) async {
  h.advance(by);
  await tester.pump(by);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the card says the figures, last on the page, with no second '
      'primary button', (tester) async {
    await _home(tester);
    expect(find.text(nb(_sentence)), findsOneWidget);
    expect(appButton(AppButtonKind.secondary, 'Open review'), findsOneWidget);
    expect(appButton(AppButtonKind.text, 'Dismiss'), findsOneWidget);
    expect(appButtons(AppButtonKind.filled), findsOneWidget);
    expect(
      tester.getTopLeft(_card()).dy,
      greaterThan(tester.getTopLeft(find.text('Next deadlines')).dy),
    );
  }, variant: bothPlatforms);

  testWidgets('a quiet week with deadlines says how many are due', (
    tester,
  ) async {
    await _home(
      tester,
      seeding: (h) async {
        await setWeekStart(h, tuesday);
        await h.addTask('Essay', date: '2026-10-16');
      },
    );
    expect(find.text('1 deadline in the next 7 days.'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('not on another day of the week', (tester) async {
    await _home(tester, seeding: (h) => seedReview(h, weekStart: 1));
    expect(_card(), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('a new install shows none', (tester) async {
    await _home(tester, seeding: (h) => setWeekStart(h, tuesday));
    expect(_card(), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('with every task finished it still closes the page', (
    tester,
  ) async {
    await _home(
      tester,
      seeding: (h) async {
        final essay = await seedReview(h);
        await h.tasks.complete(essay);
      },
    );
    expect(_card(), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('it appears at midnight and leaves at the next one', (
    tester,
  ) async {
    // Monday 12 Oct 23:59 in Manila.
    final h = todayHarness(now: '2026-10-12 15:59');
    await _home(tester, harness: h);
    expect(_card(), findsNothing);
    await _wait(tester, h, const Duration(minutes: 1));
    expect(_card(), findsOneWidget);
    await _wait(tester, h, const Duration(hours: 23, minutes: 59));
    expect(_card(), findsOneWidget);
    await _wait(tester, h, const Duration(minutes: 1));
    expect(_card(), findsNothing);
  }, variant: bothPlatforms);

  for (final (name, date, hours) in [
    ('25 hour', '2026-11-01', 25),
    ('23 hour', '2027-03-14', 23),
  ]) {
    testWidgets('a $name Sunday in New York: all day, gone at midnight', (
      tester,
    ) async {
      final h = PlanHarness(zone: newYork());
      h.setLocalNow(date, 0);
      h.advance(const Duration(minutes: -1));
      await _home(
        tester,
        harness: h,
        seeding: (h) async {
          await setWeekStart(h, DateTime.sunday);
          await h.addTask('Essay', date: '2027-04-01');
        },
      );
      expect(_card(), findsNothing);
      await _wait(tester, h, const Duration(minutes: 1));
      expect(_card(), findsOneWidget);
      await _wait(tester, h, Duration(hours: hours, minutes: -1));
      expect(_card(), findsOneWidget);
      await _wait(tester, h, const Duration(minutes: 1));
      expect(_card(), findsNothing);
    }, variant: bothPlatforms);
  }

  testWidgets('the figures move as time passes, with nothing written', (
    tester,
  ) async {
    // A kept session of a finished task counts as planned once it has begun.
    final h = todayHarness();
    await _home(
      tester,
      harness: h,
      seeding: (h) async {
        final essay = await seedReview(h);
        await h.addSession(essay, '2026-10-13', 18, 0, pinned: true);
        await h.tasks.complete(essay);
      },
    );
    expect(find.text(nb(_sentence)), findsOneWidget);
    await _wait(tester, h, const Duration(hours: 3, minutes: 1));
    expect(
      find.text(nb('You studied 45 m of 2 h planned in the last 7 days.')),
      findsOneWidget,
    );

    await tapText(tester, 'Open review');
    expect(find.text(nb('45 m studied of 2 h planned.')), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('the open review moves with time too', (tester) async {
    final h = todayHarness();
    await _home(
      tester,
      harness: h,
      seeding: (h) async {
        final essay = await seedReview(h);
        await h.addSession(essay, '2026-10-13', 18, 0, pinned: true);
        await h.tasks.complete(essay);
      },
    );
    await tapText(tester, 'Open review');
    expect(find.text(nb('45 m studied of 1 h planned.')), findsOneWidget);
    await _wait(tester, h, const Duration(hours: 3, minutes: 1));
    expect(find.text(nb('45 m studied of 2 h planned.')), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('a zone change moves it to the local day', (tester) async {
    final zone = _MovableZone(manila());
    var reading = (offset: const Duration(hours: 8), name: 'PST');
    // Tue 04:00 in Manila, Monday 16:00 in New York.
    final h = todayHarness(now: '2026-10-12 20:00');
    await tester.runAsync(() => seedReview(h));
    await pumpToday(
      tester,
      h,
      settle: true,
      height: 2000,
      zone: zone,
      overrides: [timeZoneProbeProvider.overrideWithValue((_) => reading)],
    );
    expect(_card(), findsOneWidget);
    zone.current = newYork();
    reading = (offset: const Duration(hours: -4), name: 'EDT');
    appContainer(tester).read(recomputeServiceProvider).check();
    await tester.pumpAndSettle();
    expect(_card(), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('changing "Week starts on" while it shows', (tester) async {
    final h = await _home(tester);
    await seed(tester, () => setWeekStart(h, 1));
    await tester.pumpAndSettle();
    expect(_card(), findsNothing);
    await seed(tester, () => setWeekStart(h, tuesday));
    await tester.pumpAndSettle();
    expect(_card(), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('Dismiss hides it, says so, takes focus and leaves the plan '
      'alone', (tester) async {
    final h = await _home(tester);
    await seed(
      tester,
      () => recordAttention(h.db, [
        const AttentionReason(AttentionKind.availabilityChanged),
      ]),
    );
    final version = await tester.runAsync(() => dataVersionOf(h.db));
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(_card(), findsNothing);
    const said =
        'Weekly review hidden for this week. You can open it from Plan.';
    expect(find.text(said), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'weekly review dismissed',
    );
    expect(tester.takeAnnouncements().map((a) => a.message), [if (isIos) said]);
    expect(await tester.runAsync(() => dataVersionOf(h.db)), version);
    expect(await tester.runAsync(() => readAttention(h.db)), hasLength(1));
    expect(find.text('Your plan needs attention'), findsNothing);

    // The next week it is back, and the line is gone.
    await _wait(tester, h, const Duration(days: 7));
    expect(_card(), findsOneWidget);
    expect(find.text(said), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('Dismiss leaves an open proposal usable', (tester) async {
    final h = todayHarness();
    await tester.runAsync(() => seedReview(h));
    await pumpHome(tester, h, runner: (input) async => sched.plan(input));
    await goToTab(tester, 'Plan');
    await tapPlanAction(tester, 'Update plan');
    final proposal = reviewState(tester).proposal!;
    await goToTab(tester, 'Today');
    await tapText(tester, 'Dismiss');
    await goToTab(tester, 'Plan');
    await tapText(tester, 'Accept');
    expect(reviewState(tester).refusal, isNull);
    expect(reviewState(tester).proposal, isNull);
    expect(proposal.weekPlan, isFalse);
  }, variant: bothPlatforms);

  testWidgets('a failed Dismiss keeps the card with a coded error', (
    tester,
  ) async {
    final h = await _home(tester);
    await seed(
      tester,
      () => h.db.customStatement(
        'CREATE TRIGGER boom BEFORE INSERT ON attention_reasons '
        "BEGIN SELECT RAISE(ABORT, 'no'); END",
      ),
    );
    final before = await tester.runAsync(() => fullDump(h.db));
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(_card(), findsOneWidget);
    expect(find.textContaining('SEM-DB-003'), findsOneWidget);
    expect(await tester.runAsync(() => fullDump(h.db)), before);
  }, variant: bothPlatforms);

  testWidgets('accepting "Plan this week" hides it', (tester) async {
    await _home(tester);
    await tapText(tester, 'Open review');
    await tapText(tester, 'Plan this week');
    expect(reviewState(tester).proposal!.weekPlan, isTrue);
    await goToTab(tester, 'Today');
    // Generating alone does not hide it.
    await systemBack(tester);
    expect(_card(), findsOneWidget);
    await goToTab(tester, 'Plan');
    await tapText(tester, 'Accept');
    await goToTab(tester, 'Today');
    expect(_card(), findsNothing);
    expect(find.textContaining('hidden for this week'), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('"Update plan" beside an open week review asks for the default '
      'range, and accepting it keeps the card', (tester) async {
    // A deadline far ahead, so the default range is longer than a week.
    await _home(
      tester,
      width: 1366,
      seeding: (h) async {
        await seedReview(h);
        await h.addTask('Thesis', date: '2026-11-10');
      },
    );
    await tapText(tester, 'Open review');
    await tapText(tester, 'Plan this week');
    expect(reviewState(tester).proposal!.horizonEnd.toIso(), '2026-10-19');
    await tapPlanAction(tester, 'Update plan');
    expect(reviewState(tester).proposal!.weekPlan, isFalse);
    expect(
      reviewState(tester).proposal!.horizonEnd.toIso(),
      isNot('2026-10-19'),
    );
    await tapText(tester, 'Accept');
    await goToTab(tester, 'Today');
    await systemBack(tester);
    expect(_card(), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('the line left by Dismiss stays when the window changes layout', (
    tester,
  ) async {
    await _home(tester);
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    for (final width in [1366.0, 700.0, 400.0]) {
      resizeWindow(tester, Size(width, 2000));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('hidden for this week'),
        findsOneWidget,
        reason: '$width',
      );
    }
  }, variant: bothPlatforms);

  testWidgets('the line left by Dismiss is gone after midnight', (
    tester,
  ) async {
    final h = await _home(tester);
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    final line = find.textContaining('hidden for this week');
    // 23:59 on Tuesday in Manila, then 00:00.
    await _wait(tester, h, const Duration(hours: 8, minutes: 59));
    expect(line, findsOneWidget);
    await _wait(tester, h, const Duration(minutes: 1));
    expect(line, findsNothing);
  }, variant: bothPlatforms);

  group('a rebuilt week review stays a week review', () {
    /// A deadline far ahead makes the default range longer than the week.
    /// Returns once "Plan this week" has opened its review.
    Future<PlanHarness> weekReview(
      WidgetTester tester, {
      Future<void> Function(PlanHarness h, String essay)? extra,
    }) async {
      final h = await _home(
        tester,
        seeding: (h) async {
          final essay = await seedReview(h);
          await h.addTask('Thesis', date: '2026-11-10');
          await extra?.call(h, essay);
        },
      );
      await tapText(tester, 'Open review');
      await tapText(tester, 'Plan this week');
      expect(reviewState(tester).proposal!.weekPlan, isTrue);
      return h;
    }

    void expectRebuilt(WidgetTester tester, String before) {
      final proposal = reviewState(tester).proposal!;
      expect(proposal.id, isNot(before), reason: 'a new proposal');
      expect(proposal.weekPlan, isTrue);
      expect(proposal.horizonEnd.toIso(), '2026-10-19');
    }

    /// A pinned session outside the study times: a conflict.
    Future<void> pinned(PlanHarness h, String essay) =>
        h.addSession(essay, '2026-10-14', 7, 0, pinned: true);

    testWidgets('Regenerate after a refused Accept', (tester) async {
      final h = await weekReview(tester);
      final before = reviewState(tester).proposal!.id;
      await seed(tester, () => h.addTask('Quiz', date: '2026-10-18'));
      await tapText(tester, 'Accept');
      expect(find.textContaining('SEM-PLAN-001'), findsOneWidget);
      await tapText(tester, 'Regenerate');
      expectRebuilt(tester, before);
    }, variant: bothPlatforms);

    testWidgets('Unpin', (tester) async {
      await weekReview(tester, extra: pinned);
      final before = reviewState(tester).proposal!.id;
      await tapText(tester, 'Unpin');
      expectRebuilt(tester, before);
    }, variant: bothPlatforms);

    testWidgets('Remove session', (tester) async {
      await weekReview(tester, extra: pinned);
      final before = reviewState(tester).proposal!.id;
      await tapText(tester, 'Remove session');
      await tapDialogButton(tester, 'Remove session');
      expectRebuilt(tester, before);
    }, variant: bothPlatforms);

    testWidgets('a study time added from the review', (tester) async {
      final h = await weekReview(
        tester,
        extra: (h, _) =>
            h.addTask('Too much', date: '2026-10-14', estimate: 3000),
      );
      final before = reviewState(tester).proposal!.id;
      await tapText(tester, 'Add study time');
      await seed(
        tester,
        () => h.availability.addWindow(
          const StudyWindowInput(
            dayOfWeek: DateTime.wednesday,
            startMinute: 8 * 60,
            endMinute: 9 * 60,
          ),
        ),
      );
      await systemBack(tester);
      expectRebuilt(tester, before);
    }, variant: bothPlatforms);

    testWidgets('a set-aside session finished from its detail', (tester) async {
      late String parked;
      await weekReview(
        tester,
        extra: (h, essay) async {
          parked = (await h.addSession(
            essay,
            '2026-10-14',
            7,
            0,
            pinned: true,
            startedAt: h.instant('2026-10-13', 14),
            accumulatedSeconds: 600,
          )).id;
        },
      );
      final before = reviewState(tester).proposal!.id;
      await tapText(tester, 'Details');
      await seed(
        tester,
        () =>
            appContainer(tester)
                .read(sessionServiceProvider)
                .complete(parked, actualMinutes: 10),
      );
      await tester.pumpAndSettle();
      await systemBack(tester);
      expectRebuilt(tester, before);
    }, variant: bothPlatforms);
  });

  testWidgets(
    'closing the week review or accepting an ordinary plan does not',
    (tester) async {
      await _home(tester);
      await tapText(tester, 'Open review');
      await tapText(tester, 'Plan this week');
      await tapBackButton(tester);
      expect(reviewState(tester).proposal, isNull);
      await tapPlanAction(tester, 'Update plan');
      expect(reviewState(tester).proposal!.weekPlan, isFalse);
      await tapText(tester, 'Accept');
      await goToTab(tester, 'Today');
      await systemBack(tester);
      expect(_card(), findsOneWidget);
    },
    variant: bothPlatforms,
  );

  for (final brightness in Brightness.values) {
    testWidgets('tap targets, labels and contrast, ${brightness.name}', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final semantics = tester.ensureSemantics();
      final h = todayHarness();
      await tester.runAsync(() async {
        await seedReview(h);
        await h.addTask('Late', date: '2026-10-09');
      });
      // Tall enough that scrolling to the card leaves no button half under
      // the app bar.
      await pumpHome(tester, h, width: 390, height: 1140);
      await tester.ensureVisible(find.text('Dismiss'));
      await tester.pumpAndSettle();
      final ios = debugDefaultTargetPlatformOverride == TargetPlatform.iOS;
      Future<void> check() async {
        await expectLater(
          tester,
          meetsGuideline(
            ios ? iOSTapTargetGuideline : androidTapTargetGuideline,
          ),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await check();
      for (final label in ['Open review', 'Dismiss']) {
        final node = tester.getSemantics(find.text(label));
        expect(node.label, label);
        expect(node.flagsCollection.isButton, isTrue);
      }
      await tapText(tester, 'Open review');
      await check();
      expect(tester.getSemantics(find.text('Late')).label, isNotEmpty);
      await systemBack(tester);
      await goToTab(tester, 'Plan');
      await check();
      semantics.dispose();
    }, variant: bothPlatforms);
  }
}
