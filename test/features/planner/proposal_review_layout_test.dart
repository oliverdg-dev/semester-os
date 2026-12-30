import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/proposal_review_body.dart';
import 'package:semester_os/features/planner/presentation/proposal_review_screen.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// The review at every width, at text scale 2.0, in both themes and with the
/// accessibility guidelines (RESPONSIVE_DESIGN §3, DESIGN_SYSTEM §12). The
/// bundled font is loaded so widths are real.
PlanHarness monday() => PlanHarness(now: '2026-10-12 01:00');

Finder accept() => appButton(AppButtonKind.filled, PlanCopy.accept);

Future<void> openRich(
  WidgetTester tester, {
  double width = 400,
  double height = 900,
}) async {
  final h = monday();
  final ids = await seedStudent(tester, h);
  await pumpPlan(tester, h, width: width, height: height);
  await presentRichReview(tester, h, ids);
}

Future<void> expandAll(WidgetTester tester) async {
  for (final label in ['This week', 'Next week']) {
    final header = find.textContaining(label);
    if (header.evaluate().isEmpty) continue;
    await tester.ensureVisible(header.first);
    await tester.pumpAndSettle();
    await tester.tap(header.first);
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(loadAppFonts);

  group('layout by width', () {
    for (final (w, h, name) in [
      (360.0, 800.0, 'compact 360'),
      (700.0, 900.0, 'medium 700'),
      (1024.0, 800.0, 'expanded 1024'),
      (852.0, 393.0, 'landscape phone 852x393'),
    ]) {
      testWidgets('$name: no overflow, nothing cut off, Accept reachable', (
        tester,
      ) async {
        await openRich(tester, width: w, height: h);
        await expandAll(tester);
        expect(tester.takeException(), isNull);
        expectNoTruncation(tester);
        await tester.ensureVisible(accept());
        await tester.pumpAndSettle();
        final rect = tester.getRect(accept());
        expect(rect.bottom, lessThanOrEqualTo(h));
        expect(rect.height, greaterThanOrEqualTo(isIos ? 44 : 48));
        // The long title wraps instead of disappearing.
        expect(find.textContaining('Comparative analysis'), findsWidgets);
      }, variant: bothPlatforms);
    }
  });

  group('text scale 2.0', () {
    for (final (w, h) in [(360.0, 800.0), (852.0, 393.0), (1024.0, 800.0)]) {
      testWidgets('at $w x $h nothing overflows or is cut off', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openRich(tester, width: w, height: h);
        await expandAll(tester);
        expect(tester.takeException(), isNull);
        expectNoTruncation(tester);
        await tester.ensureVisible(accept());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(PlanCopy.reject), findsWidgets);
      }, variant: bothPlatforms);
    }
  });

  group('compact <-> expanded', () {
    testWidgets('resizing keeps the proposal open and writes nothing', (
      tester,
    ) async {
      final h = monday();
      final ids = await seedStudent(tester, h);
      await pumpPlan(tester, h, width: 400, height: 900);
      await presentRichReview(tester, h, ids);
      final before = reviewState(tester).proposal!.id;
      final rows = await asyncDb(tester, () => fullDump(h.db));
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);

      resizeWindow(tester, const Size(1200, 800));
      await tester.pumpAndSettle();
      expect(reviewState(tester).proposal?.id, before);
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      expect(find.byType(ProposalSidePanel), findsOneWidget);
      expect(tester.takeException(), isNull);

      resizeWindow(tester, const Size(400, 900));
      await tester.pumpAndSettle();
      expect(reviewState(tester).proposal?.id, before);
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      expect(find.byType(ProposalSidePanel), findsNothing);
      expect(await asyncDb(tester, () => fullDump(h.db)), rows);
    }, variant: bothPlatforms);

    testWidgets('expanded: the Plan page and the review are side by side', (
      tester,
    ) async {
      await openRich(tester, width: 1024, height: 800);
      final panel = tester.getRect(find.text(PlanCopy.reviewTitle).first);
      final page = tester.getRect(find.text(PlanCopy.reviewOpenHeadline).first);
      expect(page.right, lessThan(panel.left));
      expect(find.byType(BackButton), findsNothing);
    }, variant: bothPlatforms);
  });

  group('accessibility', () {
    for (final dark in [false, true]) {
      testWidgets(
        'tap targets, labels and contrast, ${dark ? 'dark' : 'light'}',
        (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          await openRich(tester);
          await expandAll(tester);
          // Back to the top: the "Add study time" buttons of the warning rows
          // sit there, and a control cut by the viewport edge is not a tap
          // target the guideline can measure.
          await tester.drag(
            find
                .descendant(
                  of: find.byType(ProposalReviewBody),
                  matching: find.byType(SingleChildScrollView),
                )
                .first,
            const Offset(0, 3000),
          );
          await tester.pumpAndSettle();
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
        },
        variant: bothPlatforms,
      );
    }

    testWidgets('week header and "Why here?" announce their state', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRich(tester);

      final header = find.bySemanticsLabel(RegExp('This week'));
      expect(header, findsWidgets);
      SemanticsNode node() => tester.getSemantics(header.first);
      expect(node().flagsCollection.isButton, isTrue);
      expect(node().flagsCollection.isExpanded, Tristate.isFalse);

      await tester.ensureVisible(header.first);
      await tester.pumpAndSettle();
      await tester.tap(header.first);
      await tester.pumpAndSettle();
      expect(node().flagsCollection.isExpanded, Tristate.isTrue);

      // Spoken as "Why here? <task>, <when>", so each button is distinct.
      final why = find.bySemanticsLabel(RegExp(r'^Why here\? '));
      expect(why, findsWidgets);
      final whyNode = tester.getSemantics(why.first);
      expect(whyNode.flagsCollection.isButton, isTrue);
      expect(whyNode.flagsCollection.isExpanded, Tristate.isFalse);
      final button = appButton(AppButtonKind.text, PlanCopy.whyHere).first;
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(RegExp(r'^Why here\? ')).first)
            .flagsCollection
            .isExpanded,
        Tristate.isTrue,
      );
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('each warning is read as text, not only shown in colour', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRich(tester);
      expect(find.bySemanticsLabel(RegExp("Doesn't fit")), findsWidgets);
      expect(find.bySemanticsLabel(RegExp('short')), findsWidgets);
      handle.dispose();
    }, variant: bothPlatforms);
  });
}
