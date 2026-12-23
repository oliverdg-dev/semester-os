import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/proposal_review_body.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Review polish seen on the simulator: a single week starts open (and stays
/// where the student leaves it), a first plan carries no "Added" marker, and
/// "Why here?" lines up with the text above it.
PlanHarness newHarness() => PlanHarness(now: '2026-10-12 01:00');

Finder header(String start) => find.textContaining(start);

Future<String> showWeeks(
  WidgetTester tester,
  PlanHarness h, {
  required List<String> days,
  bool firstPlan = true,
  double width = 400,
}) async {
  final ids = await seedStudent(tester, h);
  await pumpPlan(tester, h, width: width, height: 1200);
  await presentProposal(
    tester,
    handmadeProposal(
      zone: h.zone,
      generatedAtUtcMs: h.now.millisecondsSinceEpoch,
      added: [for (final d in days) (ids.essay, h.ms(d, 16), 60)],
    ),
    firstPlan: firstPlan,
  );
  return ids.essay;
}

void main() {
  group('a single week starts expanded', () {
    testWidgets('one week: its sessions are visible without a tap', (
      tester,
    ) async {
      await showWeeks(tester, newHarness(), days: ['2026-10-13', '2026-10-14']);
      expect(find.text('Essay'), findsNWidgets(2));
      expect(find.text(PlanCopy.whyHere), findsNWidgets(2));
    }, variant: bothPlatforms);

    testWidgets('two weeks: both start collapsed', (tester) async {
      await showWeeks(tester, newHarness(), days: ['2026-10-13', '2026-10-20']);
      expect(find.text('Essay'), findsNothing);
      expect(header('This week'), findsOneWidget);
      expect(header('Next week'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('collapsing it by hand sticks across a rebuild and a resize', (
      tester,
    ) async {
      await showWeeks(tester, newHarness(), days: ['2026-10-13']);
      // The page beside the panel lists unplanned work by the same title.
      final rows = find.descendant(
        of: find.byType(ProposalReviewBody),
        matching: find.text('Essay'),
      );
      expect(rows, findsOneWidget);
      await tester.tap(header('This week'));
      await tester.pumpAndSettle();
      expect(rows, findsNothing);
      // Compact route to the expanded side panel and back.
      setWindowSize(tester, 1100, 1200);
      await tester.pumpAndSettle();
      expect(rows, findsNothing, reason: 'still collapsed');
      setWindowSize(tester, 400, 1200);
      await tester.pumpAndSettle();
      expect(rows, findsNothing, reason: 'still collapsed');
    }, variant: bothPlatforms);

    testWidgets('a week opened by hand among several stays open on resize', (
      tester,
    ) async {
      await showWeeks(tester, newHarness(), days: ['2026-10-13', '2026-10-20']);
      // The page beside the panel lists unplanned work by the same title.
      final rows = find.descendant(
        of: find.byType(ProposalReviewBody),
        matching: find.text('Essay'),
      );
      await tester.tap(header('This week'));
      await tester.pumpAndSettle();
      expect(rows, findsOneWidget);
      setWindowSize(tester, 1100, 1200);
      await tester.pumpAndSettle();
      expect(rows, findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a regenerated proposal starts from the default again', (
      tester,
    ) async {
      final h = newHarness();
      final essay = await showWeeks(tester, h, days: ['2026-10-13']);
      await tester.tap(header('This week'));
      await tester.pumpAndSettle();
      expect(find.text('Essay'), findsNothing);
      await presentProposal(
        tester,
        handmadeProposal(
          id: 'again',
          zone: h.zone,
          generatedAtUtcMs: h.now.millisecondsSinceEpoch,
          added: [(essay, h.ms('2026-10-13', 16), 60)],
        ),
        firstPlan: true,
      );
      expect(find.text('Essay'), findsOneWidget, reason: 'open again');
    }, variant: bothPlatforms);
  });

  group('the first plan leaves "Added" out', () {
    testWidgets('no marker on any row, visible or in semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await showWeeks(tester, newHarness(), days: ['2026-10-13', '2026-10-14']);
      expect(find.text('Essay'), findsNWidgets(2));
      expect(find.text('Added'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Added')), findsNothing);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('a later plan still says Added', (tester) async {
      await showWeeks(
        tester,
        newHarness(),
        days: ['2026-10-13', '2026-10-14'],
        firstPlan: false,
      );
      expect(find.text('Added'), findsNWidgets(2));
    }, variant: bothPlatforms);
  });

  group('"Why here?" lines up with the text above it', () {
    testWidgets(
      'its text starts where the title starts; the target stays big',
      (tester) async {
        await showWeeks(tester, newHarness(), days: ['2026-10-13']);
        final title = tester.getTopLeft(find.text('Essay')).dx;
        final why = tester.getTopLeft(find.text(PlanCopy.whyHere)).dx;
        expect(why, title);
        final button = find.ancestor(
          of: find.text(PlanCopy.whyHere),
          matching: appButtons(AppButtonKind.text),
        );
        final size = tester.getSize(button);
        final target = isIos ? 44 : 48;
        expect(size.height, greaterThanOrEqualTo(target));
        expect(size.width, greaterThanOrEqualTo(target));
      },
      variant: bothPlatforms,
    );
  });
}
