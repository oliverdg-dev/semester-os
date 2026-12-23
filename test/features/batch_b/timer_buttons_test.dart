import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_timer_screen.dart';

import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';
import 'support.dart';

/// The timer's layout (critique finding 7), its "Skip" (finding 11), and iOS
/// buttons (finding 9).
void main() {
  Finder onTimer(Finder f) =>
      find.descendant(of: find.byType(SessionTimerScreen), matching: f);

  /// Where everything on the timer sits (the state line aside: its words
  /// change, its place is asserted by the buttons below it).
  Map<String, Rect> layout(WidgetTester tester, String primary) => {
    for (final (name, finder) in [
      ('title', onTimer(find.text('Essay'))),
      ('planned', onTimer(find.textContaining('planned'))),
      ('primary', appButton(AppButtonKind.filled, primary)),
      ('complete', appButton(AppButtonKind.secondary, SessionCopy.complete)),
      ('skip', appButton(AppButtonKind.text, SessionCopy.skip)),
    ])
      name: tester.getRect(finder.last),
  };

  for (final width in widths) {
    for (final scale in scales) {
      // Past its plan the running state line is the longest one.
      for (final ago in [5, 70]) {
        testWidgets('$width at $scale, $ago minutes in: nothing moves between '
            'running and paused', (tester) async {
          useScale(tester, scale);
          final h = todayHarness();
          final task = await seedEssay(tester, h);
          await runningSession(tester, h, task, minutesAgo: ago);
          await pumpToday(tester, h, width: width, height: tall);
          await pushRoute(tester, Routes.timer(Routes.today));
          final running = layout(tester, SessionCopy.pause);
          await tester.ensureVisible(
            appButton(AppButtonKind.filled, SessionCopy.pause),
          );
          await settleUi(tester);
          final before = layout(tester, SessionCopy.pause);
          await tester.tap(appButton(AppButtonKind.filled, SessionCopy.pause));
          await settleUi(tester);
          expect(onTimer(find.text(SessionCopy.paused)), findsOneWidget);
          expect(layout(tester, SessionCopy.resume), before);
          // On the page margin on a phone: not centred by its content.
          if (width < 600) {
            expect(running['title']!.left, 16);
            expect(running['primary']!.left, 16);
            expect(running['primary']!.right, width - 16);
          }
          expect(tester.takeException(), isNull);
        }, variant: bothPlatforms);
      }
    }
  }

  for (final dark in [false, true]) {
    testWidgets('timer guidelines, ${dark ? 'dark' : 'light'}', (tester) async {
      if (dark) useDark(tester);
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await pausedSession(tester, h, task);
      await pumpToday(tester, h, width: 390, settle: true);
      await pushRoute(tester, Routes.timer(Routes.today));
      expect(onTimer(find.text(SessionCopy.skip)), findsOneWidget);
      expect(find.text(SessionCopy.more), findsNothing);
      await expectGuidelines(tester);
    }, variant: bothPlatforms);
  }

  /// Every screen with buttons: none of them a Material button on iOS. The one
  /// exemption is a snackbar's action ("Undo", "Schedule"): the snackbar is one
  /// shared Material component on both platforms (DESIGN_SYSTEM §7).
  testWidgets('the pages use the platform\'s buttons', (tester) async {
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    final paused = await pausedSession(tester, h, task);
    await pumpToday(tester, h, settle: true);
    final material = find.byWidgetPredicate(
      (w) => w is FilledButton || w is TextButton || w is OutlinedButton,
    );
    void check() {
      expect(find.byType(AppButton), findsWidgets);
      expect(material, isIos ? findsNothing : findsWidgets);
    }

    check();
    await goToTab(tester, 'Plan');
    check();
    await goToTab(tester, 'Today');
    await pushRoute(tester, Routes.timer(Routes.today));
    check();
    await tapBackButton(tester);
    await pushRoute(
      tester,
      Routes.sessionDetail(Routes.today),
      params: {'id': paused},
    );
    check();
    ScaffoldMessenger.of(tester.element(find.byType(AppButton).first))
        .showSnackBar(
          SnackBar(
            content: const Text('Task deleted'),
            action: SnackBarAction(label: 'Undo', onPressed: () {}),
          ),
        );
    await settleUi(tester);
    final exempt = find.descendant(
      of: find.byType(SnackBar),
      matching: find.byType(TextButton),
    );
    expect(exempt, findsWidgets);
    if (isIos) {
      expect(
        material.evaluate().toSet().difference(
          find
              .descendant(of: find.byType(SnackBar), matching: material)
              .evaluate()
              .toSet(),
        ),
        isEmpty,
      );
    }
  }, variant: bothPlatforms);
}
