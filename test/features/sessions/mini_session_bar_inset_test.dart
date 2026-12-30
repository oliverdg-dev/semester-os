import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/planner/application/proposal_review.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/plan_ui.dart' show handmadeProposal;
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The mini session bar and the bottom system inset (the gesture handle):
/// with nothing below it (Android rail or drawer) its text and button stay
/// above the inset; above a NavigationBar or tab bar it adds nothing.
void main() {
  final button = inBar(appButtons(AppButtonKind.text));
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  /// The Plan tab (Today hides the bar) with a running session and a bottom
  /// system inset of [inset] dp.
  Future<void> open(
    WidgetTester tester, {
    required double width,
    required double inset,
    double height = 900,
    double scale = 1.0,
  }) async {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetViewInsets);
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    await runningSession(tester, h, task);
    await pumpToday(tester, h, width: width, height: height);
    final ratio = tester.view.devicePixelRatio;
    tester.view.padding = FakeViewPadding(bottom: inset * ratio);
    tester.view.viewPadding = FakeViewPadding(bottom: inset * ratio);
    await tester.pumpAndSettle();
    await goToTab(tester, 'Plan');
  }

  /// Lowest point of the bar's text and of its button.
  (double, double) contentBottoms(WidgetTester tester) => (
    tester.getRect(barText('Essay')).bottom >
            tester.getRect(barText('5 m of 1 h')).bottom
        ? tester.getRect(barText('Essay')).bottom
        : tester.getRect(barText('5 m of 1 h')).bottom,
    tester.getRect(button).bottom,
  );

  for (final (width, height) in [(700.0, 900.0), (1024.0, 768.0)]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('beside the navigation at $width, text $scale', (
        tester,
      ) async {
        await open(
          tester,
          width: width,
          height: height,
          inset: 0,
          scale: scale,
        );
        final plain = tester.getRect(miniBar);
        final plainButton = tester.getRect(button);
        expect(plain.bottom, height);
        for (final inset in [24.0, 48.0]) {
          await open(
            tester,
            width: width,
            height: height,
            inset: inset,
            scale: scale,
          );
          final bar = tester.getRect(miniBar);
          expect(bar.bottom, height, reason: 'the surface reaches the edge');
          expect(bar.height, closeTo(plain.height + inset, 0.01));
          final (text, action) = contentBottoms(tester);
          expect(text, lessThanOrEqualTo(height - inset));
          expect(action, lessThanOrEqualTo(height - inset));
          expect(tester.getSize(button), plainButton.size);
          expect(tester.takeException(), isNull);
        }
      }, variant: android);
    }
  }

  testWidgets('a short window at text 2.0: capped, still usable', (
    tester,
  ) async {
    await open(tester, width: 700, height: 480, inset: 48, scale: 2.0);
    final bar = tester.getRect(miniBar);
    expect(bar.height, lessThanOrEqualTo(480 * 0.35 + 48 + 0.5));
    expect(tester.getRect(button).bottom, lessThanOrEqualTo(480 - 48));
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    expect(barText('Pause').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: android);

  for (final (name, variant) in [
    ('compact Android', android),
    ('iOS', TargetPlatformVariant.only(TargetPlatform.iOS)),
  ]) {
    for (final width in [400.0, if (name == 'iOS') 1024.0]) {
      testWidgets('$name at $width: no gap above the navigation', (
        tester,
      ) async {
        await open(tester, width: width, inset: 0);
        final plain = tester.getSize(miniBar);
        await open(tester, width: width, inset: 48);
        expect(tester.getSize(miniBar), plain);
        expect(
          tester.getRect(miniBar).bottom,
          closeTo(tester.getRect(navigation).top, 0.01),
        );
      }, variant: variant);
    }
  }

  testWidgets('a snackbar and the page rest above the bar', (tester) async {
    await open(tester, width: 700, inset: 48);
    showConfirmationSnackBar(
      tester.element(find.byType(AdaptiveShell)),
      'Saved',
    );
    await settleUi(tester);
    final bar = tester.getRect(miniBar);
    expect(
      tester.getRect(find.byType(SnackBar)).bottom,
      lessThanOrEqualTo(bar.top + 0.5),
    );
    expect(
      tester.getRect(find.byType(SnackBarReflow).first).bottom,
      lessThanOrEqualTo(bar.top + 0.5),
    );
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('the review\'s pinned Accept and Reject rest above the bar', (
    tester,
  ) async {
    await open(tester, width: 700, inset: 48);
    final h = todayHarness();
    final review = ProviderScope.containerOf(
      tester.element(find.byType(AdaptiveShell)),
    ).read(proposalReviewProvider.notifier);
    review.present(
      handmadeProposal(
        zone: h.zone,
        added: [('task', h.ms('2026-10-14', 16), 60)],
      ),
      firstPlan: false,
    );
    await tester.pumpAndSettle();
    final top = tester.getRect(miniBar).top;
    for (final label in [PlanCopy.accept, PlanCopy.reject]) {
      expect(tester.getRect(find.text(label)).bottom, lessThanOrEqualTo(top));
    }
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('with the keyboard open the inset is not added', (tester) async {
    await open(tester, width: 700, inset: 0);
    final plain = tester.getSize(miniBar);
    await open(tester, width: 700, inset: 48);
    // As the system reports it: the keyboard covers the gesture area, so the
    // padding drops to zero while the view padding stays.
    final ratio = tester.view.devicePixelRatio;
    tester.view.viewInsets = FakeViewPadding(bottom: 300 * ratio);
    tester.view.padding = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.getSize(miniBar), plain);
    expect(tester.takeException(), isNull);
  }, variant: android);
}
