import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';

import '../../support/load_fonts.dart';
import '../../support/session_ui.dart';
import '../../support/state_support.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// "This session is gone" and the pages built like it: whatever the window and
/// text size, the words scroll and keep off the side insets.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  // A short phone at the largest text (it must scroll), and a tablet with side
  // insets, where the gutter is wider on Android.
  const cases = [(320.0, 480.0, 3.0, 44.0), (700.0, 900.0, 1.0, 44.0)];

  void window(WidgetTester tester, double scale, double inset) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.padding = FakeViewPadding(left: inset, right: inset);
    addTearDown(tester.view.reset);
  }

  Finder scroller(String message) => find.ancestor(
    of: find.text(message),
    matching: find.byType(SingleChildScrollView),
  );

  /// The words sit on the page gutter, clear of the sides, and the last line
  /// can be scrolled into the window.
  Future<void> readable(
    WidgetTester tester,
    String headline,
    String message,
    double width,
    double inset,
  ) async {
    expect(tester.takeException(), isNull);
    final gutter = isIos || width < 600 ? Space.gutterCompact : Space.xl;
    for (final words in [headline, message]) {
      final text = find.text(words);
      expect(text, findsOneWidget);
      final rect = tester.getRect(text);
      // From the page's own edge: a rail beside it moves both.
      final edge = tester.getRect(scroller(message));
      expect(edge.left, greaterThanOrEqualTo(inset), reason: words);
      expect(rect.left, edge.left + gutter, reason: words);
      expect(rect.right, lessThanOrEqualTo(width - inset - gutter));
    }
    final page = tester.widget<SingleChildScrollView>(scroller(message));
    final padding = page.padding!.resolve(TextDirection.ltr);
    expect((padding.left, padding.right), (gutter, gutter));
    await tester.ensureVisible(find.text(message));
    await settleUi(tester);
    expect(
      tester.getRect(find.text(message)).top,
      lessThan(tester.view.physicalSize.height),
    );
    expect(tester.takeException(), isNull);
  }

  for (final edit in [false, true]) {
    for (final (width, height, scale, inset, live) in [
      for (final (w, h, s, i) in cases) (w, h, s, i, false),
      // With the session bar and a snackbar taking their room too.
      (320.0, 480.0, 3.0, 44.0, true),
    ]) {
      // Retry finds the session gone (detail), or the route names one that is
      // no longer there (edit time).
      testWidgets(
        '${edit ? 'Edit time' : 'Session detail'} gone, $width x $height'
        '${live ? ', bar and snackbar' : ''}',
        (tester) async {
          window(tester, scale, inset);
          final h = todayHarness();
          final task = await seedEssay(tester, h);
          if (live) await pausedSession(tester, h, task);
          final flaky = Flaky();
          await pumpToday(
            tester,
            h,
            width: width,
            height: height,
            overrides: [flakySessions(flaky)],
          );
          await pushRoute(
            tester,
            edit
                ? Routes.sessionEdit(Routes.today)
                : Routes.sessionDetail(Routes.today),
            params: {'id': 'nothing'},
          );
          await tester.pump(const Duration(seconds: 1));
          final retry = appButton(AppButtonKind.filled, 'Retry');
          await tester.ensureVisible(retry);
          await settleUi(tester);
          flaky.heal();
          await tapAndSettle(tester, retry);
          if (live) {
            showConfirmationSnackBar(
              tester.element(find.text(SessionCopy.gone)),
              'Saved',
            );
            await settleUi(tester);
          }
          await readable(
            tester,
            SessionCopy.gone,
            SessionCopy.goneHint,
            width,
            inset,
          );
        },
        variant: bothPlatforms,
      );
    }
  }

  for (final (width, height, scale, inset) in cases) {
    testWidgets('Edit time not allowed, $width x $height', (tester) async {
      window(tester, scale, inset);
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = (await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          9,
          0,
          status: SessionStatus.completed,
          actualMinutes: 50,
        ),
      )).id;
      await pumpToday(tester, h, width: width, height: height, settle: true);
      await pushRoute(
        tester,
        Routes.sessionEdit(Routes.today),
        params: {'id': id},
      );
      const failure = SessionTransitionFailure();
      await readable(
        tester,
        failure.userMessage,
        'Error code ${failure.code}',
        width,
        inset,
      );
    }, variant: bothPlatforms);

    testWidgets('Timer with no session, $width x $height', (tester) async {
      window(tester, scale, inset);
      final h = todayHarness();
      await pumpToday(tester, h, width: width, height: height, settle: true);
      await pushRoute(tester, Routes.timer(Routes.today));
      await readable(
        tester,
        SessionCopy.noSessionHeadline,
        SessionCopy.noSessionMessage,
        width,
        inset,
      );
    }, variant: bothPlatforms);
  }
}
