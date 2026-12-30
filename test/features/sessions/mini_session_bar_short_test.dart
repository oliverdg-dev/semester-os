import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/pump_app.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The one-line session bar (UX_FLOWS §7): in a short window, or where large
/// text leaves little height, the task takes one line, with its minutes beside
/// it where they fit whole and under it where they do not.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  const long = 'Essay on the causes and the consequences of the revolution';
  final button = inBar(appButtons(AppButtonKind.text));

  Future<(PlanHarness, String)> open(
    WidgetTester tester, {
    double width = 844,
    double height = 390,
    double scale = 1.0,
    String title = long,
    bool paused = false,
    int minutesAgo = 5,
    int planned = 60,
    int seconds = 754,
  }) async {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = todayHarness();
    final task = await seedEssay(tester, h, title: title);
    final id = paused
        ? await pausedSession(tester, h, task, seconds: seconds)
        : await runningSession(
            tester,
            h,
            task,
            minutesAgo: minutesAgo,
            minutes: planned,
          );
    await pumpToday(tester, h, width: width, height: height, settle: true);
    // Tasks, not Plan: Plan lists the task by the same name.
    await goToTab(tester, 'Tasks');
    return (h, id);
  }

  Future<void> resize(WidgetTester tester, double width, double height) async {
    setWindowSize(tester, width, height);
    await tester.pumpAndSettle();
  }

  /// The short layout: the task on one line with the button beside it (under
  /// it, the button has moved to keep the task's words whole).
  bool short(WidgetTester tester, String title) =>
      tester.widget<Text>(barText(title)).maxLines == 1 &&
      tester.getRect(button).top < tester.getRect(barText(title)).bottom;

  /// The minutes beside the task, not under it.
  bool beside(WidgetTester tester, String title, String minutes) {
    final task = tester.getRect(barText(title));
    final time = tester.getRect(barText(minutes));
    final side = time.left >= task.right - 0.5;
    expect(side, time.top < task.bottom - 0.5, reason: 'one layout or other');
    return side;
  }

  /// The size the minutes are drawn at, after any shrinking.
  double drawn(WidgetTester tester, String minutes) {
    final finder = barText(minutes);
    final text = tester.widget<Text>(finder);
    final scaled = MediaQuery.textScalerOf(tester.element(finder))
        .scale(text.style!.fontSize!);
    return scaled * tester.getRect(finder).width / tester.getSize(finder).width;
  }

  bool cut(WidgetTester tester, String title) => tester
      .renderObject<RenderParagraph>(
        find.descendant(of: barText(title), matching: find.byType(RichText)),
      )
      .didExceedMaxLines;

  /// Task, minutes and button whole, inside the bar and not over each other.
  void expectTidy(WidgetTester tester, String title, String minutes) {
    final bar = tester.getRect(miniBar).inflate(0.5);
    final parts = [
      tester.getRect(barText(title)),
      tester.getRect(barText(minutes)),
      tester.getRect(button),
    ];
    for (final (i, a) in parts.indexed) {
      expect(bar.expandToInclude(a), bar, reason: 'part $i inside $bar: $a');
      for (final b in parts.skip(i + 1)) {
        final over = a.intersect(b);
        expect(over.width > 0.5 && over.height > 0.5, isFalse);
      }
    }
    expect(tester.takeException(), isNull);
  }

  for (final paused in [false, true]) {
    final minutes = paused ? '12 m so far' : '5 m of 1 h';
    testWidgets('479 high is one line, 480 two, '
        '${paused ? 'paused' : 'running'}', (tester) async {
      await open(tester, width: 400, height: 479, paused: paused);
      expect(short(tester, long), isTrue);
      expect(beside(tester, long, minutes), isTrue);
      expect(cut(tester, long), isTrue);
      expect(tester.getSize(miniBar).height, lessThan(64));
      expectTidy(tester, long, minutes);

      await resize(tester, 400, 480);
      expect(short(tester, long), isFalse);
      expect(beside(tester, long, minutes), isFalse);
      expect(cut(tester, long), isFalse, reason: 'two lines cut nothing');
      expectTidy(tester, long, minutes);
    }, variant: bothPlatforms);
  }

  // Twice 240 is the short window's own 480; three times is 720.
  for (final (height, scale, one) in [
    (568.0, 2.0, false),
    (479.0, 2.0, true),
    (720.0, 3.0, false),
    (719.0, 3.0, true),
  ]) {
    testWidgets('large text: $height high at $scale', (tester) async {
      await open(
        tester,
        width: 400,
        height: height,
        scale: scale,
        title: 'Essay',
      );
      expect(short(tester, 'Essay'), one);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  }

  for (final (width, height) in [
    (568.0, 320.0),
    (844.0, 390.0),
    (320.0, 568.0),
    (360.0, 640.0),
  ]) {
    for (final scale in [1.0, 1.3, 2.0, 3.0]) {
      testWidgets('$width x $height at $scale: nothing overflows, with a '
          'snackbar too', (tester) async {
        // Over time: the longest words the bar says.
        await open(
          tester,
          width: width,
          height: height,
          scale: scale,
          minutesAgo: 90,
        );
        const minutes = '1 h 30 m of 1 h';
        final one = height < 480 || height < 240 * scale;
        expect(short(tester, long), one);
        // Two lines of a long title scroll inside the bar's share instead.
        void tidy() {
          if (one) {
            // Two single lines at most, neither shrunk away.
            expect(tester.getSize(miniBar).height, lessThanOrEqualTo(88));
            expect(
              tester.getSize(barText(minutes)).height,
              lessThanOrEqualTo(32),
            );
            expect(drawn(tester, minutes), greaterThanOrEqualTo(12.99));
            expect(
              tester.getSize(barText(long)).width,
              greaterThanOrEqualTo(32),
            );
            return expectTidy(tester, long, minutes);
          }
          expect(
            tester.getRect(button).bottom,
            lessThanOrEqualTo(tester.getRect(miniBar).bottom),
          );
          expect(tester.takeException(), isNull);
        }

        tidy();
        expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
        showConfirmationSnackBar(
          tester.element(find.byType(AdaptiveShell)),
          'Task added.',
        );
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byType(SnackBar)).bottom,
          lessThanOrEqualTo(tester.getRect(miniBar).top + 0.5),
        );
        tidy();
      }, variant: bothPlatforms);
    }
  }

  testWidgets('rotating while it runs: the minutes go on counting', (
    tester,
  ) async {
    final (h, id) = await open(tester, width: 390, height: 844);
    expect(short(tester, long), isFalse);
    await resize(tester, 844, 390);
    expect(short(tester, long), isTrue);
    await elapse(tester, h, const Duration(minutes: 1));
    expect(beside(tester, long, '6 m of 1 h'), isTrue);
    await resize(tester, 390, 844);
    expect(short(tester, long), isFalse);
    expect(await statusOf(tester, h, id), SessionStatus.active);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets('side and bottom insets keep the line clear', (tester) async {
    await open(tester, width: 568, height: 320, scale: 2.0);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    final ratio = tester.view.devicePixelRatio;
    final inset = FakeViewPadding(
      left: 44 * ratio,
      right: 44 * ratio,
      bottom: 21 * ratio,
    );
    tester.view.padding = inset;
    tester.view.viewPadding = inset;
    await tester.pumpAndSettle();
    expectTidy(tester, long, '5 m of 1 h');
    expect(tester.getRect(barText(long)).left, greaterThanOrEqualTo(44));
    expect(tester.getRect(button).right, lessThanOrEqualTo(568 - 44));
  }, variant: bothPlatforms);

  testWidgets('cut on screen, whole when spoken; targets big enough', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, width: 390, height: 844);
    const spoken = 'Studying $long, 5 minutes of 1 hour. Open the study timer';
    expect(find.bySemanticsLabel(spoken), findsOneWidget);
    await resize(tester, 320, 320);
    expect(cut(tester, long), isTrue);
    expect(find.bySemanticsLabel(spoken), findsOneWidget);
    await expectLater(
      tester,
      meetsGuideline(isIos ? iOSTapTargetGuideline : androidTapTargetGuideline),
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  }, variant: bothPlatforms);

  testWidgets('the button works and the line opens the timer', (tester) async {
    final (h, id) = await open(tester, width: 568, height: 320);
    await tapAndSettle(tester, barText('Pause'));
    expect(await statusOf(tester, h, id), SessionStatus.paused);
    await tapAndSettle(tester, barText('Resume'));
    expect(await statusOf(tester, h, id), SessionStatus.active);
    await tapAndSettle(tester, barText(long));
    expect(find.text('Studying'), findsOneWidget);
    expect(miniBar, findsNothing, reason: 'the timer has no bar');
  }, variant: bothPlatforms);

  for (final (title, label, ago, planned, paused) in [
    ('Essay', '5 m of 1 h', 5, 60, false),
    (long, '5 m of 1 h', 5, 60, false),
    ('Essay', '12 h 45 m of 13 h 30 m', 765, 810, false),
    (long, '12 h 45 m of 13 h 30 m', 765, 810, false),
    (long, '241 h so far', 5, 60, true),
  ]) {
    testWidgets('"$label" after "$title": whole, and never under its normal '
        'size', (tester) async {
      await open(
        tester,
        width: 320,
        height: 400,
        title: title,
        paused: paused,
        seconds: 241 * 3600,
        minutesAgo: ago,
        planned: planned,
      );
      // 280 is under any phone: there the longest minutes wrap instead.
      for (final width in [280.0, 320.0, 360.0, 400.0, 568.0, 844.0]) {
        await resize(tester, width, 400);
        for (final scale in [1.0, 1.3, 2.0, 3.0]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpAndSettle();
          final at = '$width at $scale';
          expect(short(tester, title), isTrue, reason: at);
          expect(drawn(tester, label), greaterThanOrEqualTo(12.99), reason: at);
          expectTidy(tester, title, label);
          // Beside the task they are never shrunk at all.
          if (beside(tester, title, label)) {
            expect(
              tester.getRect(barText(label)).width,
              closeTo(tester.getSize(barText(label)).width, 0.5),
              reason: at,
            );
          }
        }
      }
      // Both arrangements were seen.
      await resize(tester, 844, 400);
      expect(beside(tester, title, label), isTrue);
      if (label.length > 15) {
        await resize(tester, 320, 400);
        expect(beside(tester, title, label), isFalse);
      }
    }, variant: bothPlatforms);
  }

  testWidgets('the keyboard does not make the window short', (tester) async {
    await open(tester, width: 400, height: 700);
    addTearDown(tester.view.resetViewInsets);
    final size = tester.getSize(miniBar);
    tester.view.viewInsets = FakeViewPadding(
      bottom: 320 * tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();
    expect(short(tester, long), isFalse);
    expect(tester.getSize(miniBar), size);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  /// The keyboard focus on the bar's [part] (its task or its button).
  Future<FocusNode> focus(WidgetTester tester, Finder part) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    final node = Focus.of(tester.element(part))..requestFocus();
    await tester.pumpAndSettle();
    expect(node.hasPrimaryFocus, isTrue);
    return node;
  }

  for (final (name, part) in [('task', long), ('button', 'Pause')]) {
    testWidgets('the keyboard stays on the $name when the bar changes '
        'layout', (tester) async {
      await open(tester, width: 400, height: 500);
      final node = await focus(tester, barText(part));

      Future<void> to(double width, double height, double scale) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await resize(tester, width, height);
        final at = '$width x $height at $scale';
        expect(FocusManager.instance.primaryFocus, same(node), reason: at);
        expect(node.hasPrimaryFocus, isTrue, reason: at);
      }

      await to(400, 470, 1);
      expect(short(tester, long), isTrue);
      await to(400, 500, 1);
      expect(short(tester, long), isFalse);
      await to(400, 700, 2);
      await to(400, 700, 3);
      expect(short(tester, long), isTrue);
      await to(400, 700, 2);
      await to(390, 844, 1);
      await to(844, 390, 1);
      expect(short(tester, long), isTrue);
      await to(390, 844, 1);
    }, variant: bothPlatforms);
  }

  // At these widths the longer words go under the task and the shorter ones sit
  // beside it, so a tick moves them.
  for (final (ago, planned, android, ios, lines) in [
    (59, 120, 240.0, 254.0, ['59 m of 2 h', '1 h of 2 h', '1 h 1 m of 2 h']),
    (
      599,
      660,
      280.0,
      294.0,
      ['9 h 59 m of 11 h', '10 h of 11 h', '10 h 1 m of 11 h'],
    ),
  ]) {
    for (final part in ['task', 'button']) {
      testWidgets('${lines[0]} on: the minutes move and the $part keeps the '
          'keyboard', (tester) async {
        final (h, _) = await open(
          tester,
          width: isIos ? ios : android,
          height: 400,
          title: 'Essay',
          minutesAgo: ago,
          planned: planned,
        );
        final node = await focus(
          tester,
          barText(part == 'task' ? 'Essay' : 'Pause'),
        );
        expect(beside(tester, 'Essay', lines[0]), isFalse);
        await elapse(tester, h, const Duration(minutes: 1));
        expect(beside(tester, 'Essay', lines[1]), isTrue);
        expect(node.hasPrimaryFocus, isTrue);
        await elapse(tester, h, const Duration(minutes: 1));
        expect(beside(tester, 'Essay', lines[2]), isFalse);
        expect(node.hasPrimaryFocus, isTrue);
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }
  }

  // Smaller text than usual must not wrap the minutes in less than the column.
  for (final bold in [false, true]) {
    for (final scale in [0.7, 0.8]) {
      testWidgets(
        '280 wide at $scale${bold ? ', bold text' : ''}: long minutes '
        'under the task stay on one line',
        (tester) async {
          if (bold) {
            tester.platformDispatcher.accessibilityFeaturesTestValue =
                const FakeAccessibilityFeatures(boldText: true);
            addTearDown(
              tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
            );
          }
          await open(
            tester,
            width: 280,
            height: 320,
            scale: scale,
            // Wider than the column at text 1.0, not at this size.
            minutesAgo: 999 * 60 + 59,
            planned: 999 * 60 + 59,
          );
          const minutes = '999 h 59 m of 999 h 59 m';
          expect(beside(tester, long, minutes), isFalse);
          final lines = tester
              .renderObject<RenderParagraph>(
                find.descendant(
                  of: barText(minutes),
                  matching: find.byType(RichText),
                ),
              )
              .getBoxesForSelection(
                const TextSelection(
                  baseOffset: 0,
                  extentOffset: minutes.length,
                ),
              )
              .map((b) => b.top)
              .toSet();
          expect(lines, hasLength(1));
          expect(tester.takeException(), isNull);
        },
        variant: bothPlatforms,
      );
    }
  }
}
