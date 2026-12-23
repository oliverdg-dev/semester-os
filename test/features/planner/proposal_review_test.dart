import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_strip.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;
import 'package:semester_scheduler/semester_scheduler.dart' show TaskPriority;

import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// A repository that holds the Accept transaction at its first insert.
class _GatedSessions extends StudySessionRepository {
  _GatedSessions(super.db, {required super.clock, required this.gate});

  final Gate gate;

  @override
  Future<StudySession> insertInTransaction(NewStudySession input) async {
    if (!gate.reached.isCompleted) {
      gate.reached.complete();
      await gate.release.future;
    }
    return super.insertInTransaction(input);
  }
}

/// A repository whose second insert fails inside the Accept transaction.
class _FailingSessions extends StudySessionRepository {
  _FailingSessions(super.db, {required super.clock});

  int inserts = 0;

  @override
  Future<StudySession> insertInTransaction(NewStudySession input) async {
    if (++inserts == 2) throw StateError('disk on fire');
    return super.insertInTransaction(input);
  }
}

Finder acceptButton() => appButton(AppButtonKind.filled, PlanCopy.accept);

/// Scrolls Accept into view (it sits under the week groups) and taps it.
Future<void> tapAccept(WidgetTester tester) async {
  await tester.ensureVisible(acceptButton());
  await tester.pumpAndSettle();
  await tester.tap(acceptButton());
  await tester.pumpAndSettle();
}

bool acceptEnabled(WidgetTester tester) =>
    tester.widget<AppButton>(acceptButton()).onPressed != null;

/// Mon 12 Oct 2026, 09:00 Asia/Manila.
PlanHarness mondayMorning() => PlanHarness(now: '2026-10-12 01:00');

/// Pumps the Plan tab and builds the first plan.
Future<void> openFirstPlan(WidgetTester tester, PlanHarness h) async {
  await pumpPlan(tester, h);
  await tapPlanAction(tester, PlanCopy.generatePlan);
}

Future<Map<String, List<Map<String, Object?>>>> dump(
  WidgetTester tester,
  AppDatabase db,
) async => (await tester.runAsync(() => fullDump(db)))!;

Future<void> openWeek(WidgetTester tester, String header) async {
  await tester.ensureVisible(find.text(header));
  await tester.pumpAndSettle();
  await tester.tap(find.text(header));
  await tester.pumpAndSettle();
}

void main() {
  group('the review of a first plan', () {
    testWidgets('generating opens a full-screen review: summary, an expanded '
        'single week, Accept and "Not now"', (tester) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await openFirstPlan(tester, h);

      expect(find.text('Review plan'), findsOneWidget);
      final proposal = reviewState(tester).proposal!;
      final n = proposal.sessions.length;
      expect(n, greaterThan(0));
      expect(find.text('$n sessions over 1 week'), findsOneWidget);
      expect(find.text('This week · $n sessions'), findsOneWidget);
      expect(
        find.text('Essay'),
        findsWidgets,
        reason: 'one week: its sessions are shown without a tap',
      );
      expect(acceptButton(), findsOneWidget);
      expect(acceptEnabled(tester), isTrue);
      expect(find.text(PlanCopy.notNow), findsOneWidget);
      expect(find.text(PlanCopy.reject), findsNothing);
      expect(
        find.text('Doesn\'t fit'),
        findsNothing,
        reason: 'everything fits, so no empty section',
      );
      expect(find.text('Conflicts'), findsNothing);
      // The review is a pushed page inside the Plan tab (tab bar stays).
      expect(
        find.byType(isIos ? CupertinoTabBar : NavigationBar),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('a week group expands to its sessions with "Why here?", and '
        'collapses again', (tester) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await openFirstPlan(tester, h);
      final n = reviewState(tester).proposal!.sessions.length;

      // The only week starts open; close it, then open it again.
      expect(find.text('Essay'), findsWidgets);
      await openWeek(tester, 'This week · $n sessions');
      expect(find.text('Essay'), findsNothing);
      await openWeek(tester, 'This week · $n sessions');
      expect(find.text('Essay'), findsWidgets);
      expect(find.text(PlanCopy.whyHere), findsNWidgets(n));
      expect(find.text('Added'), findsNothing, reason: 'a first plan');

      // "Why here?" reveals the engine's first two reasons.
      final first = reviewState(tester).proposal!.sessions.first;
      final why = PlanCopy.why(first.reasons);
      expect(find.text(why), findsNothing);
      await tester.tap(find.text(PlanCopy.whyHere).first);
      await tester.pumpAndSettle();
      expect(find.text(why), findsOneWidget);
      await tester.tap(find.text(PlanCopy.whyHere).first);
      await tester.pumpAndSettle();
      expect(find.text(why), findsNothing);

      await openWeek(tester, 'This week · $n sessions');
      expect(find.text('Essay'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('"Not now" leaves the database row-identical and returns to '
        'the plan', (tester) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await tester.runAsync(() => clearAttention(h.db));
      final before = await dump(tester, h.db);
      await openFirstPlan(tester, h);

      await tester.ensureVisible(find.text(PlanCopy.notNow));

      await tester.pumpAndSettle();

      await tester.tap(find.text(PlanCopy.notNow));
      await tester.pumpAndSettle();

      expect(find.text('Review plan'), findsNothing);
      expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
      expect(reviewState(tester).proposal, isNull);
      expect(await dump(tester, h.db), before);
    }, variant: bothPlatforms);

    testWidgets('Back (the system button or the bar) leaves the database '
        'row-identical', (tester) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await tester.runAsync(() => clearAttention(h.db));
      final before = await dump(tester, h.db);

      await openFirstPlan(tester, h);
      await systemBack(tester);
      expect(find.text('Review plan'), findsNothing);
      expect(reviewState(tester).proposal, isNull);
      expect(await dump(tester, h.db), before);

      await tapPlanAction(tester, PlanCopy.generatePlan);
      expect(find.text('Review plan'), findsOneWidget);
      await tapBackButton(tester);
      expect(find.text('Review plan'), findsNothing);
      expect(reviewState(tester).proposal, isNull);
      expect(await dump(tester, h.db), before);
    }, variant: bothPlatforms);
  });

  group('Accept', () {
    testWidgets('writes the plan, says "Plan updated" and the Plan tab shows '
        'that a plan exists', (tester) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await openFirstPlan(tester, h);
      final proposal = reviewState(tester).proposal!;

      await tapAccept(tester);

      expect(find.text(PlanCopy.planUpdated), findsOneWidget);
      expect(find.text('Review plan'), findsNothing);
      final rows = await tester.runAsync(h.sessions.listAll);
      expect(rows, hasLength(proposal.sessions.length));
      expect(rows!.every((s) => s.status == SessionStatus.planned), isTrue);
      // The tab now offers "Update plan" and lists the sessions ahead.
      expect(appButton(AppButtonKind.filled, PlanCopy.updatePlan), findsOne);
      expect(find.text(PlanCopy.noPlanHeadline), findsNothing);
      expect(find.byType(DayStrip), findsOneWidget);
      expect(find.text('Essay'), findsWidgets);
      expect(find.text('Reading'), findsWidgets);
    }, variant: bothPlatforms);

    testWidgets('a double tap commits once', (tester) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await openFirstPlan(tester, h);
      final n = reviewState(tester).proposal!.sessions.length;

      await tester.ensureVisible(acceptButton());

      await tester.pumpAndSettle();

      await tester.tap(acceptButton());
      await tester.tap(acceptButton(), warnIfMissed: false);
      await tester.pumpAndSettle();

      final rows = await tester.runAsync(h.sessions.listAll);
      expect(rows, hasLength(n));
      expect(find.text(PlanCopy.planUpdated), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Accept is disabled while the plan is being committed', (
      tester,
    ) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      final gate = Gate();
      await pumpPlan(
        tester,
        h,
        overrides: [
          studySessionRepositoryProvider.overrideWith(
            (ref) => _GatedSessions(
              ref.watch(appDatabaseProvider),
              clock: ref.watch(clockProvider),
              gate: gate,
            ),
          ),
        ],
      );
      await tapPlanAction(tester, PlanCopy.generatePlan);
      expect(acceptEnabled(tester), isTrue);

      await tester.ensureVisible(acceptButton());

      await tester.pumpAndSettle();

      await tester.tap(acceptButton());
      await tester.pump();
      await tester.pump();
      expect(gate.reached.isCompleted, isTrue, reason: 'the commit is running');
      expect(acceptEnabled(tester), isFalse);
      // Reject is not blocked, but a second Accept cannot start.
      await tester.tap(acceptButton(), warnIfMissed: false);
      await tester.pump();

      gate.release.complete();
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.planUpdated), findsOneWidget);
      final rows = await tester.runAsync(h.sessions.listAll);
      expect(rows, isNotEmpty);
    }, variant: bothPlatforms);

    testWidgets('a failure in the middle of Accept leaves the previous '
        'sessions, shows an error and keeps the proposal', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      final old = (await tester.runAsync(
        () => h.addSession(ids.essay, '2026-10-20', 18, 0),
      ))!;
      await pumpPlan(
        tester,
        h,
        overrides: [
          studySessionRepositoryProvider.overrideWith(
            (ref) => _FailingSessions(
              ref.watch(appDatabaseProvider),
              clock: ref.watch(clockProvider),
            ),
          ),
        ],
      );
      await tapPlanAction(tester, PlanCopy.updatePlan);
      expect(find.text('Review plan'), findsOneWidget);
      final before = await dump(tester, h.db);

      await tester.ensureVisible(acceptButton());

      await tester.pumpAndSettle();

      await tester.tap(acceptButton());
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('(SEM-'), findsOneWidget);
      expect(await dump(tester, h.db), before, reason: 'rolled back');
      final live = await tester.runAsync(h.sessions.listAll);
      expect(live!.map((s) => s.id), [old.id]);
      expect(find.text('Review plan'), findsOneWidget);
      expect(acceptEnabled(tester), isTrue, reason: 'Accept works again');
    }, variant: bothPlatforms);
  });

  group('refusals (SEM-PLAN-001 and SEM-PLAN-002) offer to regenerate', () {
    testWidgets('SEM-PLAN-001: something changed since the plan was built', (
      tester,
    ) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await openFirstPlan(tester, h);
      // A new task arrives while the review is open.
      await tester.runAsync(() => h.addTask('Lab report', estimate: 60));
      await tester.pumpAndSettle();
      final before = await dump(tester, h.db);

      await tester.ensureVisible(acceptButton());

      await tester.pumpAndSettle();

      await tester.tap(acceptButton());
      await tester.pumpAndSettle();

      expect(find.text('Your plan changed. Regenerate?'), findsOneWidget);
      expect(find.text('Error code SEM-PLAN-001'), findsOneWidget);
      expect(acceptEnabled(tester), isFalse);
      expect(
        await dump(tester, h.db),
        before,
        reason: 'a refusal writes nothing',
      );
      expect(find.text('Review plan'), findsOneWidget);

      await tester.tap(find.text(PlanCopy.regenerate));
      await tester.pumpAndSettle();
      expect(find.text('Your plan changed. Regenerate?'), findsNothing);
      expect(acceptEnabled(tester), isTrue);
      await tester.ensureVisible(acceptButton());
      await tester.pumpAndSettle();
      await tester.tap(acceptButton());
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.planUpdated), findsOneWidget);
      final rows = await tester.runAsync(h.sessions.listAll);
      expect(rows, isNotEmpty);
    }, variant: bothPlatforms);

    Future<PlanHarness> tuesdayThreePm(WidgetTester tester) async {
      final h = PlanHarness(); // Tue 13 Oct 15:00 Manila
      await tester.runAsync(() async {
        await h.addDailyWindow(16 * 60, 20 * 60);
        final essay = await h.addTask('Essay', date: '2026-10-16');
        await h.addSession(essay.id, '2026-10-13', 15, 10, minutes: 50);
      });
      return h;
    }

    testWidgets(
      'SEM-PLAN-002: the start of the plan passed (accept at 15:12)',
      (tester) async {
        final h = await tuesdayThreePm(tester);
        await pumpPlan(tester, h);
        await tapPlanAction(tester, PlanCopy.updatePlan);
        expect(find.text('Review plan'), findsOneWidget);
        final before = await dump(tester, h.db);

        h.setLocalNow('2026-10-13', 15, 12);
        await tester.ensureVisible(acceptButton());
        await tester.pumpAndSettle();
        await tester.tap(acceptButton());
        await tester.pumpAndSettle();

        expect(find.text('Your plan changed. Regenerate?'), findsOneWidget);
        expect(find.text('Error code SEM-PLAN-002'), findsOneWidget);
        expect(await dump(tester, h.db), before);
        expect(acceptEnabled(tester), isFalse);
        await tester.tap(find.text(PlanCopy.regenerate));
        await tester.pumpAndSettle();
        expect(find.text('Error code SEM-PLAN-002'), findsNothing);
        expect(acceptEnabled(tester), isTrue);
      },
      variant: bothPlatforms,
    );

    testWidgets('accepting at 15:01 is fine', (tester) async {
      final h = await tuesdayThreePm(tester);
      await pumpPlan(tester, h);
      await tapPlanAction(tester, PlanCopy.updatePlan);

      h.setLocalNow('2026-10-13', 15, 1);
      await tester.ensureVisible(acceptButton());
      await tester.pumpAndSettle();
      await tester.tap(acceptButton());
      await tester.pumpAndSettle();

      expect(find.text(PlanCopy.planUpdated), findsOneWidget);
      expect(find.text('Your plan changed. Regenerate?'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the boundary: exactly at the old session start passes, one '
        'millisecond later is refused', (tester) async {
      for (final (extra, refused) in [(0, false), (1, true)]) {
        final h = await tuesdayThreePm(tester);
        await pumpPlan(tester, h);
        await tapPlanAction(tester, PlanCopy.updatePlan);
        h.setLocalNow('2026-10-13', 15, 10);
        h.advance(Duration(milliseconds: extra));
        await tester.ensureVisible(acceptButton());
        await tester.pumpAndSettle();
        await tester.tap(acceptButton());
        await tester.pumpAndSettle();
        expect(
          find.text('Error code SEM-PLAN-002'),
          refused ? findsOneWidget : findsNothing,
          reason: '+$extra ms',
        );
        // A fresh app for the next round.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    });
  });

  group('SEM-PLAN-003: generation failed', () {
    Future<Never> boom(sched.SchedulerInput _) async =>
        throw StateError('engine bug');

    testWidgets('says so, changes nothing, and Retry builds the plan', (
      tester,
    ) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await tester.runAsync(() => clearAttention(h.db));
      final before = await dump(tester, h.db);
      var broken = true;
      await pumpPlan(
        tester,
        h,
        runner: (input) => broken ? boom(input) : inlineRunner(input),
      );

      await tapPlanAction(tester, PlanCopy.generatePlan);

      expect(
        find.text("Couldn't build a plan. Nothing was changed."),
        findsOneWidget,
      );
      expect(find.text('Error code SEM-PLAN-003'), findsOneWidget);
      expect(find.text('Review plan'), findsNothing);
      expect(await dump(tester, h.db), before);

      broken = false;
      await tester.tap(find.text(PlanCopy.retry));
      await tester.pumpAndSettle();
      expect(find.text('Review plan'), findsOneWidget);
      expect(
        find.text("Couldn't build a plan. Nothing was changed."),
        findsNothing,
      );
    }, variant: bothPlatforms);

    testWidgets('"Go to Today" leaves the failure behind', (tester) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, runner: boom);
      await tapPlanAction(tester, PlanCopy.generatePlan);
      await tester.tap(find.text('Go to Today'));
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsWidgets);
      await goToTab(tester, 'Plan');
      expect(find.text('Error code SEM-PLAN-003'), findsNothing);
      expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('what does not fit and what conflicts sit above Accept', () {
    Future<void> addHugeTask(WidgetTester tester, PlanHarness h) =>
        tester.runAsync(
          () => h.addTask(
            'Thesis chapter',
            estimate: 2000,
            date: '2026-10-14',
            priority: TaskPriority.high,
          ),
        );

    testWidgets('a task that does not fit: counted, explained, above Accept', (
      tester,
    ) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await addHugeTask(tester, h);
      await openFirstPlan(tester, h);

      expect(
        find.textContaining("1 task doesn't fit"),
        findsOneWidget,
        reason: 'the summary says so',
      );
      expect(find.text("Doesn't fit"), findsOneWidget);
      expect(find.text("Doesn't fit before its deadline"), findsOneWidget);
      // The warning row, and its sessions (the single week starts open).
      expect(find.text('Thesis chapter'), findsWidgets);
      expect(find.textContaining('short before Wed 14 Oct'), findsOneWidget);
      expect(find.textContaining('1 deadline at risk'), findsOneWidget);

      final section = tester.getTopLeft(find.text("Doesn't fit")).dy;
      final accept = tester.getTopLeft(acceptButton()).dy;
      expect(section, lessThan(accept), reason: 'warnings come before Accept');
      // Accept is below every group, too.
      final group = tester.getTopLeft(find.textContaining('This week')).dy;
      expect(group, lessThan(accept));
      expect(section, lessThan(group));
    }, variant: bothPlatforms);

    testWidgets('capacity warnings: neutral words, indigo icon, never red', (
      tester,
    ) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await addHugeTask(tester, h);
      await openFirstPlan(tester, h);
      final context = tester.element(
        find.text("Doesn't fit before its deadline"),
      );
      final style = tester
          .widget<Text>(find.text("Doesn't fit before its deadline"))
          .style!;
      // Tinted words read as a link; the icon carries the level.
      expect(style.color, Theme.of(context).textTheme.bodyMedium!.color);
      expect(
        tester.widgetList<Icon>(find.byType(Icon)).map((i) => i.color),
        contains(context.semantic.capacity),
      );
    }, variant: bothPlatforms);

    testWidgets('a pinned session outside the study times is a conflict '
        'with Unpin; Unpin rebuilds the plan without it', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      final pinned = (await tester.runAsync(
        () => h.addSession(ids.essay, '2026-10-13', 7, 0, pinned: true),
      ))!;
      await pumpPlan(tester, h);
      await tapPlanAction(tester, PlanCopy.updatePlan);

      expect(find.text('Conflicts'), findsOneWidget);
      expect(find.text('Outside your study times'), findsOneWidget);
      expect(find.text(PlanCopy.unpin), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Conflicts')).dy,
        lessThan(tester.getTopLeft(acceptButton()).dy),
      );

      await tester.tap(find.text(PlanCopy.unpin));
      await tester.pumpAndSettle();

      final row = await tester.runAsync(() => h.sessions.find(pinned.id));
      expect(row!.isPinned, isFalse);
      expect(find.text('Conflicts'), findsNothing);
      expect(find.text('Review plan'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a completed task with a planned session is a conflict '
        'without an action that cannot work', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() async {
        await h.addSession(ids.reading, '2026-10-14', 17, 0);
        await h.tasks.complete(ids.reading);
      });
      await pumpPlan(tester, h);
      await tapPlanAction(tester, PlanCopy.updatePlan);
      expect(find.text('Task already complete'), findsOneWidget);
      expect(find.text(PlanCopy.unpin), findsNothing);
    }, variant: bothPlatforms);
  });

  group('empty, no study times, everything fits, first plan or update', () {
    testWidgets('nothing to schedule: no Accept, and Close writes nothing but '
        'the acknowledgement', (tester) async {
      final h = mondayMorning();
      await tester.runAsync(() => h.addDailyWindow(16 * 60, 20 * 60));
      final before = await dump(tester, h.db);
      await pumpPlan(tester, h);
      await tapPlanAction(tester, PlanCopy.generatePlan);

      expect(find.text(PlanCopy.nothingToSchedule), findsOneWidget);
      expect(find.text(PlanCopy.nothingToScheduleMessage), findsOneWidget);
      expect(acceptButton(), findsNothing);
      expect(find.text(PlanCopy.close), findsOneWidget);
      await tester.tap(find.text(PlanCopy.close));
      await tester.pumpAndSettle();
      expect(find.text('Review plan'), findsNothing);
      // Only the time of the acknowledgement (ARCHITECTURE §9).
      final after = await dump(tester, h.db);
      expect(after.remove('attention_reasons'), hasLength(1));
      expect(before.remove('attention_reasons'), isEmpty);
      expect(after, before);
    }, variant: bothPlatforms);

    testWidgets('no study times: the Plan tab asks "When can you study?" and '
        'offers "Set study times"', (tester) async {
      final h = mondayMorning();
      await tester.runAsync(() => h.addTask('Essay'));
      await pumpPlan(tester, h);
      expect(find.text(PlanCopy.noStudyTimesHeadline), findsOneWidget);
      expect(find.text(PlanCopy.noStudyTimesMessage), findsOneWidget);
      expect(appButtons(AppButtonKind.filled), findsOneWidget);
      expect(
        appButton(AppButtonKind.filled, PlanCopy.setStudyTimes),
        findsOneWidget,
        reason: 'the only button, and it opens the editor',
      );
      expect(find.text(PlanCopy.generatePlan), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a proposal built with no study times says which work has no '
        'time, and has nothing to accept', (tester) async {
      final h = mondayMorning();
      await tester.runAsync(() => h.addTask('Essay', estimate: 90));
      await pumpPlan(tester, h, openPlanTab: false);
      await goToTab(tester, 'Plan');
      // A window existed when the student opened Plan; it is gone by now.
      await reviewOf(tester).generate();
      await tester.pumpAndSettle();

      expect(find.text('No study times set'), findsOneWidget);
      expect(
        find.text(
          "Nothing to schedule · 1 task doesn't fit · 1 deadline at risk",
        ),
        findsOneWidget,
      );
      expect(find.textContaining(PlanCopy.noStudyTimesWork), findsOneWidget);
      expect(acceptButton(), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('after Accept the next plan is an update: "Reject", and '
        'unchanged sessions are counted', (tester) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await openFirstPlan(tester, h);
      final n = reviewState(tester).proposal!.sessions.length;
      await tester.ensureVisible(acceptButton());
      await tester.pumpAndSettle();
      await tester.tap(acceptButton());
      await tester.pumpAndSettle();

      await tapPlanAction(tester, PlanCopy.updatePlan);
      expect(find.text(PlanCopy.reject), findsOneWidget);
      expect(find.text(PlanCopy.notNow), findsNothing);
      expect(find.text('$n unchanged'), findsOneWidget);
      expect(reviewState(tester).firstPlan, isFalse);
      // Rejecting an update writes nothing, either.
      final before = await dump(tester, h.db);
      await tester.ensureVisible(find.text(PlanCopy.reject));
      await tester.pumpAndSettle();
      await tester.tap(find.text(PlanCopy.reject));
      await tester.pumpAndSettle();
      expect(await dump(tester, h.db), before);
    }, variant: bothPlatforms);

    testWidgets('only removals: "Nothing to schedule", the sessions shown as '
        'Removed, and Accept removes them', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      await openFirstPlan(tester, h);
      await tester.ensureVisible(acceptButton());
      await tester.pumpAndSettle();
      await tester.tap(acceptButton());
      await tester.pumpAndSettle();
      await letSnackBarExpire(tester); // "Plan updated" would cover Accept
      final planned = (await tester.runAsync(h.sessions.listAll))!.length;
      // One write at a time: the app's streams refresh in between.
      await asyncDb(tester, () => h.tasks.complete(ids.essay));
      await asyncDb(tester, () => h.tasks.complete(ids.reading));

      await tapPlanAction(tester, PlanCopy.updatePlan);
      expect(find.text(PlanCopy.nothingToSchedule), findsOneWidget);
      expect(find.text('$planned removed'), findsWidgets);
      // The single week is open already.
      expect(find.text('Removed'), findsNWidgets(planned));
      expect(acceptButton(), findsOneWidget);

      await tapAccept(tester);
      expect(await tester.runAsync(h.sessions.listAll), isEmpty);
      expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('week groups of a large and an unusual proposal', () {
    testWidgets('50 sessions: collapsed groups, expanding works', (
      tester,
    ) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      await pumpPlan(tester, h);
      // 50 one-hour sessions, Monday to Friday 18:00, over 10 weeks.
      final starts = <int>[];
      for (var week = 0; week < 10; week++) {
        for (var day = 0; day < 5; day++) {
          final date = DateTime.utc(2026, 10, 12 + week * 7 + day);
          starts.add(
            h.ms(
              '${date.year}-${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}',
              18,
            ),
          );
        }
      }
      expect(starts, hasLength(50));
      final proposal = handmadeProposal(
        zone: h.zone,
        generatedAtUtcMs: h.now.millisecondsSinceEpoch,
        added: [for (final s in starts) (ids.essay, s, 60)],
      );
      await presentProposal(tester, proposal, firstPlan: true);

      expect(find.text('50 sessions over 10 weeks'), findsOneWidget);
      // Ten week groups, all collapsed: no session row has been built.
      expect(find.textContaining(' sessions'), findsWidgets);
      expect(find.text('This week · 5 sessions'), findsOneWidget);
      expect(find.text('Next week · 5 sessions'), findsOneWidget);
      expect(find.text('Mon 19 Oct to Sun 25 Oct'), findsNothing);
      expect(find.text(PlanCopy.whyHere), findsNothing);
      expect(find.text('Essay'), findsNothing);

      await openWeek(tester, 'This week · 5 sessions');
      expect(find.text('Essay'), findsNWidgets(5));
      expect(find.text(PlanCopy.whyHere), findsNWidgets(5));
      await openWeek(tester, 'Next week · 5 sessions');
      expect(find.text('Essay'), findsNWidgets(10));
    }, variant: bothPlatforms);

    testWidgets('a week across the New York fall-back day shows 18:00 on both '
        'sides, and a week across New Year shows both years', (tester) async {
      final ny = newYork();
      final h = PlanHarness(now: '2026-10-26 14:00', zone: ny);
      final ids = await seedStudent(tester, h);
      await pumpPlan(tester, h);
      final proposal = handmadeProposal(
        zone: ny,
        generatedAtUtcMs: h.now.millisecondsSinceEpoch,
        added: [
          (ids.essay, h.ms('2026-10-30', 18), 60),
          (ids.essay, h.ms('2026-11-01', 18), 60),
          (ids.essay, h.ms('2026-12-31', 23, 30), 60),
          (ids.essay, h.ms('2027-01-01', 9), 60),
        ],
      );
      await presentProposal(tester, proposal, firstPlan: true);

      expect(find.text('This week · 2 sessions'), findsOneWidget);
      await openWeek(tester, 'This week · 2 sessions');
      expect(
        find.text('Fri 30 Oct, 18:00\u2060–\u206019:00 · 1 h'),
        findsOneWidget,
      );
      expect(
        find.text('Sun 1 Nov, 18:00\u2060–\u206019:00 · 1 h'),
        findsOneWidget,
      );

      const newYear = 'Mon 28 Dec 2026 to Sun 3 Jan 2027 · 2 sessions';
      await scrollTo(tester, find.text(newYear));
      await openWeek(tester, newYear);
      await scrollTo(
        tester,
        find.text('Fri 1 Jan, 09:00\u2060–\u206010:00 · 1 h'),
      );
      expect(
        find.text('Thu 31 Dec, 23:30\u2060–\u206000:30 · 1 h'),
        findsOneWidget,
      );
      expect(
        find.text('Fri 1 Jan, 09:00\u2060–\u206010:00 · 1 h'),
        findsOneWidget,
      );
    }, variant: bothPlatforms);

    testWidgets('a moved session says where it was, as words', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      await pumpPlan(tester, h);
      final proposal = handmadeProposal(
        zone: h.zone,
        generatedAtUtcMs: h.now.millisecondsSinceEpoch,
        moved: [
          (ids.essay, h.ms('2026-10-13', 18), h.ms('2026-10-14', 19), 60),
        ],
        added: [(ids.reading, h.ms('2026-10-13', 17), 60)],
        removed: [(ids.reading, h.ms('2026-10-15', 17), 60)],
      );
      await presentProposal(tester, proposal);
      expect(find.text('1 added · 1 moved · 1 removed'), findsOneWidget);
      // One week, so it is open already.
      expect(find.text('Added'), findsOneWidget);
      expect(find.text('Moved'), findsOneWidget);
      expect(find.text('Removed'), findsOneWidget);
      expect(find.text('Moved from Tue 13 Oct, 18:00'), findsOneWidget);
      expect(find.text(PlanCopy.reject), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
