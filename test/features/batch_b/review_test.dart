import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/proposal_review_body.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';
import 'support.dart';

/// The review's pinned Accept and Reject, its order, its words and the page
/// beside it (critique findings 6 and 14, "Remove session", "Moved from").
void main() {
  PlanHarness monday() => PlanHarness(now: '2026-10-12 01:00');

  final accept = appButton(AppButtonKind.filled, PlanCopy.accept);
  final reject = appButton(AppButtonKind.text, PlanCopy.reject);

  /// A review with [sessions] added sessions in one open week, a task that
  /// does not fit and a conflict.
  Future<PlanHarness> openReview(
    WidgetTester tester, {
    required double width,
    double height = tall,
    int sessions = 30,
  }) async {
    final h = monday();
    final ids = await seedStudent(tester, h);
    final pinned = (await tester.runAsync(
      () => h.addSession(ids.essay, '2026-10-13', 7, 0, pinned: true),
    ))!;
    await pumpPlan(tester, h, width: width, height: height);
    await presentProposal(
      tester,
      handmadeProposal(
        zone: h.zone,
        generatedAtUtcMs: h.now.millisecondsSinceEpoch,
        added: [
          for (var i = 0; i < sessions; i++)
            (ids.essay, h.ms('2026-10-13', 8 + i % 12, i ~/ 12 * 20), 15),
        ],
        unscheduled: [
          sched.UnscheduledItem(
            taskKey: ids.reading,
            minutes: 60,
            reason: sched.UnscheduledReason.notEnoughTime,
          ),
        ],
        warnings: [
          sched.PinnedConflict(
            pinned.id,
            sched.PinnedConflictKind.outsideAvailability,
          ),
        ],
      ),
    );
    return h;
  }

  for (final width in widths) {
    for (final scale in scales) {
      testWidgets('Accept is in view without scrolling past the sessions, '
          '$width at $scale', (tester) async {
        useScale(tester, scale);
        await openReview(tester, width: width);
        expect(accept.hitTestable(), findsOneWidget);
        expect(reject.hitTestable(), findsOneWidget);
        final body = tester.getRect(find.byType(ProposalReviewBody));
        final bar = body.bottom - tester.getRect(accept).top;
        expect(bar, lessThan(body.height * 0.4 + 1), reason: 'bar too tall');
        expect(tester.getRect(accept).bottom, lessThanOrEqualTo(tall));
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }
  }

  testWidgets('a short landscape window at 2.0 keeps most of the review', (
    tester,
  ) async {
    useScale(tester, 2);
    await openReview(tester, width: 852, height: 393);
    final body = tester.getRect(find.byType(ProposalReviewBody));
    final list = tester.getRect(
      find
          .descendant(
            of: find.byType(ProposalReviewBody),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
    );
    expect(list.height, greaterThanOrEqualTo(body.height * 0.6 - 1));
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets('a snackbar never covers Accept', (tester) async {
    await openReview(tester, width: 390);
    ScaffoldMessenger.of(
      tester.element(accept),
    ).showSnackBar(const SnackBar(content: Text('A message'), persist: false));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final bar = tester.getRect(find.byType(SnackBar).first);
    expect(tester.getRect(accept).bottom, lessThanOrEqualTo(bar.top + 1));
    expect(accept.hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }, variant: bothPlatforms);

  testWidgets('a screen reader meets the warnings before Accept', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await openReview(tester, width: 390, sessions: 3);
    final order = [
      for (final n in tester.semantics.simulatedAccessibilityTraversal())
        n.label,
    ];
    int at(String label) => order.indexWhere((l) => l.contains(label));
    expect(at(PlanCopy.doesntFitHeader), greaterThanOrEqualTo(0));
    expect(at(PlanCopy.conflictsHeader), greaterThan(0));
    expect(at(PlanCopy.doesntFitHeader), lessThan(at(PlanCopy.accept)));
    expect(at(PlanCopy.conflictsHeader), lessThan(at(PlanCopy.accept)));
    handle.dispose();
  }, variant: bothPlatforms);

  for (final dark in [false, true]) {
    testWidgets('guidelines, ${dark ? 'dark' : 'light'}', (tester) async {
      if (dark) useDark(tester);
      await openReview(tester, width: 390, sessions: 3);
      await expectGuidelines(tester);
    }, variant: bothPlatforms);
  }

  testWidgets('"Remove session" is danger coloured with a bin; Unpin is not', (
    tester,
  ) async {
    await openReview(tester, width: 390, sessions: 1);
    final remove = appButton(AppButtonKind.text, 'Remove session');
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    Color colorOf(String label) =>
        DefaultTextStyle.of(tester.element(find.text(label))).style.color!;
    final error = Theme.of(tester.element(remove)).colorScheme.error;
    expect(colorOf('Remove session'), error);
    expect(colorOf(PlanCopy.unpin), isNot(error));
    expect(
      find.descendant(
        of: remove,
        matching: find.byIcon(
          isIos ? CupertinoIcons.delete : Icons.delete_outline,
        ),
      ),
      findsOneWidget,
    );
  }, variant: bothPlatforms);

  for (final (name, fromHour, fromMinutes, toHour, toMinutes, words, summary)
      in [
        (
          'only longer',
          18,
          20,
          18,
          50,
          ['Length changed', 'Was 20 m'],
          '1 changed length',
        ),
        (
          'only later',
          18,
          50,
          19,
          50,
          ['Moved', 'Moved from Tue 13 Oct, 18:00'],
          '1 moved',
        ),
        (
          'later and longer',
          18,
          20,
          19,
          50,
          ['Moved', 'Moved from Tue 13 Oct, 18:00, was 20 m'],
          '1 moved',
        ),
      ]) {
    testWidgets('the review says what changed: $name', (tester) async {
      final h = monday();
      final ids = await seedStudent(tester, h);
      await pumpPlan(tester, h);
      final proposal = handmadeProposal(
        zone: h.zone,
        generatedAtUtcMs: h.now.millisecondsSinceEpoch,
        movedFromMinutes: fromMinutes,
        moved: [
          (
            ids.essay,
            h.ms('2026-10-13', fromHour),
            h.ms('2026-10-13', toHour),
            toMinutes,
          ),
        ],
      );
      await presentProposal(tester, proposal);
      for (final w in words) {
        expect(find.text(w), findsOneWidget);
      }
      expect(find.textContaining(summary), findsOneWidget);
    }, variant: bothPlatforms);
  }

  for (final (width, scale) in [(1024.0, 1.0), (1024.0, 2.0)]) {
    testWidgets('beside an open review one filled button, and no "No plan '
        'yet", at $scale', (tester) async {
      useScale(tester, scale);
      await openReview(tester, width: width, sessions: 2);
      expect(filledButtons, findsOneWidget);
      expect(accept, findsOneWidget);
    }, variant: bothPlatforms);
  }

  testWidgets('with no plan, the page beside the review does not say so', (
    tester,
  ) async {
    final h = monday();
    final ids = await seedStudent(tester, h);
    await pumpPlan(tester, h, width: 1024, height: 768);
    expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
    await presentProposal(
      tester,
      handmadeProposal(
        zone: h.zone,
        generatedAtUtcMs: h.now.millisecondsSinceEpoch,
        added: [(ids.essay, h.ms('2026-10-13', 16), 60)],
      ),
      firstPlan: true,
    );
    expect(find.text(PlanCopy.noPlanHeadline), findsNothing);
    expect(find.text(PlanCopy.reviewOpenHeadline), findsOneWidget);
    expect(filledButtons, findsOneWidget);
    expect(
      appButton(AppButtonKind.secondary, PlanCopy.generatePlan),
      findsOneWidget,
    );
  }, variant: bothPlatforms);
}
