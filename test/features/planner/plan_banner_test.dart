import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/core/time/recompute_service.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/attention_banner.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/sessions/application/session_providers.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

Finder banner() => find.byType(AttentionBanner);

Finder updatePlanButton() =>
    appButton(AppButtonKind.secondary, PlanCopy.updatePlan);

/// The same button while no plan exists.
Finder generatePlanButton() =>
    appButton(AppButtonKind.secondary, PlanCopy.generatePlan);

PlanHarness mondayMorning() => PlanHarness(now: '2026-10-12 01:00');

Future<List<Map<String, Object?>>> sessionRows(
  WidgetTester tester,
  PlanHarness h,
) async => (await tester.runAsync(
  () => h.db.customSelect('SELECT * FROM study_sessions ORDER BY id').get(),
))!.map((r) => r.data).toList();

void main() {
  group('the "Your plan needs attention" banner', () {
    testWidgets('a skipped session shows it on Today, and no session changes '
        'until Accept', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      final (skipMe, keep) = (await tester.runAsync(() async {
        final a = await h.addSession(ids.essay, '2026-10-13', 18, 0);
        final b = await h.addSession(ids.essay, '2026-10-14', 18, 0);
        return (a, b);
      }))!;
      await pumpPlan(tester, h, openPlanTab: false);
      expect(banner(), findsNothing, reason: 'nothing happened yet');

      await tester.runAsync(
        () => containerOf(tester).read(sessionServiceProvider).skip(skipMe.id),
      );
      await tester.pumpAndSettle();

      expect(banner(), findsOneWidget);
      expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
      expect(updatePlanButton(), findsOneWidget);
      final before = await sessionRows(tester, h);
      final keptRow = before.singleWhere((r) => r['id'] == keep.id);
      expect(
        before.singleWhere((r) => r['id'] == skipMe.id)['status'],
        'skipped',
      );

      // Opening the review changes nothing; neither does leaving it.
      await tester.tap(updatePlanButton());
      await tester.pumpAndSettle();
      expect(find.text('Review plan'), findsOneWidget);
      expect(await sessionRows(tester, h), before);
      await systemBack(tester);
      expect(await sessionRows(tester, h), before);
      expect(banner(), findsOneWidget, reason: 'leaving does not clear it');
      expect(
        (await sessionRows(tester, h)).singleWhere((r) => r['id'] == keep.id),
        keptRow,
      );
    }, variant: bothPlatforms);

    testWidgets('Accept clears the banner everywhere', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      final skipMe = (await tester.runAsync(
        () => h.addSession(ids.essay, '2026-10-13', 18, 0),
      ))!;
      await pumpPlan(tester, h, openPlanTab: false);
      await tester.runAsync(
        () => containerOf(tester).read(sessionServiceProvider).skip(skipMe.id),
      );
      await tester.pumpAndSettle();
      expect(banner(), findsOneWidget);

      await tester.tap(generatePlanButton());
      await tester.pumpAndSettle();
      final accept = appButton(AppButtonKind.filled, PlanCopy.accept);
      await tester.ensureVisible(accept);
      await tester.pumpAndSettle();
      await tester.tap(accept);
      await tester.pumpAndSettle();

      expect(find.text(PlanCopy.planUpdated), findsOneWidget);
      expect(banner(), findsNothing, reason: 'on the Plan tab');
      expect(
        containerOf(tester).read(planAttentionProvider).needsAttention,
        isFalse,
      );
      await goToTab(tester, 'Today');
      expect(banner(), findsNothing, reason: 'and on Today');
    }, variant: bothPlatforms);

    testWidgets('Reject does not clear it', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      final skipMe = (await tester.runAsync(
        () => h.addSession(ids.essay, '2026-10-13', 18, 0),
      ))!;
      await pumpPlan(tester, h, openPlanTab: false);
      await tester.runAsync(
        () => containerOf(tester).read(sessionServiceProvider).skip(skipMe.id),
      );
      await tester.pumpAndSettle();
      await tester.tap(generatePlanButton());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(PlanCopy.reject));
      await tester.pumpAndSettle();
      await tester.tap(find.text(PlanCopy.reject));
      await tester.pumpAndSettle();
      // Skipping the only session left no plan: Plan says so in its empty
      // state, Today keeps the banner.
      expect(banner(), findsNothing);
      await goToTab(tester, 'Today');
      expect(banner(), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('several triggers still give exactly one banner, on Today and '
        'on Plan', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      final session = (await tester.runAsync(() async {
        // A second session stays ahead: a study-time change only matters to a
        // plan that exists.
        await h.addSession(ids.essay, '2026-10-14', 18, 0);
        return h.addSession(ids.essay, '2026-10-13', 18, 0);
      }))!;
      await pumpPlan(tester, h, openPlanTab: false);

      // One write at a time: the app's streams refresh in between.
      await asyncDb(
        tester,
        () => containerOf(tester).read(sessionServiceProvider).skip(session.id),
      );
      await asyncDb(tester, () => h.addTask('Lab report', estimate: 60));
      await asyncDb(tester, () => h.tasks.complete(ids.reading));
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

      final reasons = containerOf(tester).read(planAttentionProvider).reasons;
      expect(
        reasons.map((r) => r.kind).toSet(),
        containsAll([
          AttentionKind.sessionSkipped,
          AttentionKind.taskCreated,
          AttentionKind.taskCompleted,
          AttentionKind.availabilityChanged,
        ]),
      );
      expect(banner(), findsOneWidget, reason: 'Today');
      await goToTab(tester, 'Plan');
      expect(banner(), findsOneWidget, reason: 'Plan');
      expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('on Plan the banner has no button of its own: one primary '
        'action sits under it', (tester) async {
      final h = mondayMorning();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() => h.addSession(ids.essay, '2026-10-13', 18, 0));
      await pumpPlan(tester, h, openPlanTab: false);
      await tester.runAsync(() => h.addTask('Lab report', estimate: 60));
      await tester.pumpAndSettle();
      await goToTab(tester, 'Plan');
      expect(banner(), findsOneWidget);
      expect(updatePlanButton(), findsNothing);
      expect(appButton(AppButtonKind.filled, PlanCopy.updatePlan), findsOne);
      expect(
        tester.getBottomLeft(banner()).dy,
        lessThan(
          tester
              .getTopLeft(appButton(AppButtonKind.filled, PlanCopy.updatePlan))
              .dy,
        ),
        reason: 'the message comes first, its action under it',
      );
    }, variant: bothPlatforms);

    testWidgets('Today\'s banner action opens the Plan tab and its review', (
      tester,
    ) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, openPlanTab: false);
      await tester.runAsync(() => h.addTask('Lab report', estimate: 60));
      await tester.pumpAndSettle();

      await tester.tap(generatePlanButton());
      await tester.pumpAndSettle();

      expect(find.text('Review plan'), findsOneWidget);
      expect(
        find.text('Lab report'),
        findsWidgets,
        reason: 'its sessions show: a single week starts open',
      );
    }, variant: bothPlatforms);

    testWidgets('a theme or planning-default change raises nothing', (
      tester,
    ) async {
      final h = mondayMorning();
      await seedStudent(tester, h);
      await pumpPlan(tester, h, openPlanTab: false);
      await asyncDb(
        tester,
        () => h.db.customUpdate(
          "UPDATE settings SET theme_mode = 'dark'",
          updates: {h.db.settings},
        ),
      );
      final defaults = (await tester.runAsync(h.settings.planningDefaults))!;
      await asyncDb(
        tester,
        () => h.settings.savePlanningDefaults(
          defaults.copyWith(weekStartDay: DateTime.sunday),
        ),
      );
      expect(banner(), findsNothing);
      expect(containerOf(tester).read(planAttentionProvider).reasons, isEmpty);
    });
  });

  group(
    'the app root starts the attention watchers and the recompute hook',
    () {
      testWidgets('both providers are alive although no screen reads them', (
        tester,
      ) async {
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Text('bare screen')),
          ],
        );
        await pumpApp(tester, router: router);
        final container = containerOf(tester);
        expect(find.text('bare screen'), findsOneWidget);
        expect(container.exists(planAttentionProvider), isTrue);
        expect(container.exists(lifecycleRecomputeProvider), isTrue);
      });

      testWidgets('a trigger is noticed while no banner is on screen', (
        tester,
      ) async {
        final h = mondayMorning();
        await seedStudent(tester, h);
        await pumpPlan(tester, h, openPlanTab: false);
        await goToTab(tester, 'Tasks');
        await tester.runAsync(() => h.addTask('Lab report', estimate: 60));
        await tester.pumpAndSettle();
        expect(
          containerOf(tester)
              .read(planAttentionProvider)
              .has(AttentionKind.taskCreated),
          isTrue,
        );
        await goToTab(tester, 'Today');
        expect(banner(), findsOneWidget);
      });
    },
  );
}
