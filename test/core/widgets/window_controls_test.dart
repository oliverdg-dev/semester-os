import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/adaptive_pickers.dart';
import 'package:semester_os/core/widgets/window_controls.dart';
import 'package:semester_os/features/availability/presentation/study_times_copy.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_sheets.dart';
import 'package:semester_os/features/settings/presentation/planning_defaults_screen.dart';
import 'package:semester_os/features/tasks/presentation/quick_add_sheet.dart';

import '../../support/load_fonts.dart';
import '../../support/pump_app.dart';
import '../../support/study_times_ui.dart';
import '../../support/ui_helpers.dart';

/// iPadOS 26 window controls (RESPONSIVE_DESIGN §1): in an iPad window the
/// leading end of every top bar stays right of them.

/// The controls end about this far from the window's left edge.
const controlsRight = 70.0;

/// An iPad Pro 13 in points, at 2 pixels a point.
const screen = Size(1032, 1376);

/// Puts the app in a window of [window] points on that iPad.
Future<void> setPadWindow(
  WidgetTester tester,
  Size window, {
  bool landscapeDisplay = false,
}) async {
  final display = landscapeDisplay ? screen.flipped : screen;
  tester.view.display.devicePixelRatio = 2;
  tester.view.display.size = display * 2;
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = window * 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.view.display.reset);
  await tester.pumpAndSettle();
}

void setTextScale(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

final back = find.byType(CupertinoNavigationBarBackButton);
Finder barButton(String label) => find.widgetWithText(CupertinoButton, label);

double leftOf(WidgetTester tester, Finder f) => tester.getRect(f).left;

/// Leading, title and trailing of the page's bar do not run into each other,
/// and the title stays clear of the controls.
void expectBarApart(WidgetTester tester, String title, {String? trailing}) {
  final bar = find.byType(CupertinoNavigationBar).last;
  Rect of(String text) =>
      tester.getRect(find.descendant(of: bar, matching: find.text(text)).first);
  final leading = tester.getRect(find.descendant(of: bar, matching: back));
  final middle = of(title);
  final window = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  expect(leading.left, greaterThanOrEqualTo(controlsRight));
  expect(middle.left, greaterThanOrEqualTo(leading.right));
  expect(middle.right, lessThanOrEqualTo(window));
  if (trailing != null) {
    expect(of(trailing).left, greaterThanOrEqualTo(middle.right));
    expect(of(trailing).right, lessThanOrEqualTo(window));
  }
}

/// The bar's [title]: whole, on one line, inside the bar, clear of the
/// buttons, and still one header for a screen reader.
void expectWholeTitle(WidgetTester tester, String title, {String? trailing}) {
  final bar = find.byType(CupertinoNavigationBar).last;
  Finder inBar(Finder f) => find.descendant(of: bar, matching: f);
  final text = inBar(find.text(title));
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: text, matching: find.byType(RichText)),
  );
  final lines = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: title.length),
  );
  expect({for (final box in lines) box.top}, hasLength(1));
  expect(paragraph.didExceedMaxLines, isFalse);
  // As drawn, after any scaling down.
  final drawn = MatrixUtils.transformRect(
    paragraph.getTransformTo(null),
    Offset.zero & paragraph.size,
  );
  final barRect = tester.getRect(bar);
  expect(drawn.top, greaterThanOrEqualTo(barRect.top));
  expect(drawn.bottom, lessThanOrEqualTo(barRect.bottom));
  // The font size as drawn: iOS's own smallest text is 11.
  expect(
    paragraph.textScaler.scale(17) * drawn.height / paragraph.size.height,
    greaterThanOrEqualTo(11),
  );
  final buttons = inBar(find.byType(CupertinoButton));
  final leading = tester.getRect(buttons.first);
  expect(leading.left, greaterThanOrEqualTo(controlsRight));
  expect(drawn.left, greaterThanOrEqualTo(leading.right - 0.01));
  if (trailing != null) {
    final end = tester.getRect(inBar(find.text(trailing)));
    expect(drawn.right, lessThanOrEqualTo(end.left + 0.01));
  }
  expect(drawn.right, lessThanOrEqualTo(barRect.right));
  expect(
    tester.getSemantics(text),
    matchesSemantics(label: title, isHeader: true),
  );
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Settings').first);
  await tester.pumpAndSettle();
}

Future<void> openSkipSheet(WidgetTester tester, Size window) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildTheme(Brightness.light, platform: TargetPlatform.iOS),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showSkipSheet(
                  context,
                  studiedPrefill: 10,
                  onSave: (_) async {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await setPadWindow(tester, window);
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadIosStandInFont);

  group('isWindowedPad', () {
    bool windowed(
      Size view, {
      TargetPlatform platform = TargetPlatform.iOS,
      Size display = const Size(1640, 2360),
      double ratio = 2,
    }) => isWindowedPad(
      platform: platform,
      view: view,
      display: display,
      displayRatio: ratio,
    );

    test('full screen in either reported orientation is not windowed', () {
      for (final view in const [Size(1640, 2360), Size(2360, 1640)]) {
        for (final display in const [Size(1640, 2360), Size(2360, 1640)]) {
          expect(windowed(view, display: display), isFalse);
        }
      }
    });

    test('a smaller view is windowed, whichever side is smaller', () {
      expect(windowed(const Size(834, 2360)), isTrue);
      expect(windowed(const Size(1640, 1400)), isTrue);
      expect(
        windowed(const Size(834, 1400), display: const Size(2360, 1640)),
        isTrue,
      );
    });

    test('a few pixels of difference are not a window', () {
      expect(windowed(const Size(1636, 2364)), isFalse);
      expect(windowed(const Size(1635, 2360)), isTrue);
      expect(windowed(const Size(1640, 2355)), isTrue);
    });

    test('a zero display or ratio means not windowed', () {
      const view = Size(834, 1400);
      expect(windowed(view, display: Size.zero), isFalse);
      expect(windowed(view, display: const Size(0, 2360)), isFalse);
      expect(windowed(view, ratio: 0), isFalse);
    });

    test('iPhone and Android are never windowed', () {
      // iPhone 15 Pro Max, and a mini whose screen is not 3 pixels a point.
      for (final (display, ratio) in const [
        (Size(1290, 2796), 3.0),
        (Size(1080, 2340), 3.0),
      ]) {
        expect(
          windowed(const Size(600, 900), display: display, ratio: ratio),
          isFalse,
        );
      }
      expect(
        windowed(const Size(834, 1400), platform: TargetPlatform.android),
        isFalse,
      );
    });
  });

  testWidgets('full screen: no inset in either orientation', (tester) async {
    await pumpApp(tester);
    await setPadWindow(tester, screen);
    await openSettings(tester);
    final left = leftOf(tester, back);
    expect(left, lessThan(30));
    await setPadWindow(tester, screen, landscapeDisplay: true);
    expect(leftOf(tester, back), left);
    await setPadWindow(tester, screen.flipped);
    expect(leftOf(tester, back), left);
  }, variant: ios);

  testWidgets('iPhone and Android are unchanged in any size of view', (
    tester,
  ) async {
    await pumpApp(tester);
    if (isIos) {
      await openSettings(tester);
    } else {
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
    }
    final target = isIos ? back : find.byTooltip('Back');
    final left = leftOf(tester, target);
    // A view unlike its screen: an iPhone's screen, then on Android a tablet's.
    tester.view.display.size = isIos ? const Size(430, 932) : screen;
    tester.view.physicalSize = const Size(320, 700);
    await tester.pumpAndSettle();
    expect(leftOf(tester, target), left);
  }, variant: bothPlatforms);

  testWidgets('Settings: Back is clear of the controls and works', (
    tester,
  ) async {
    await pumpApp(tester);
    await setPadWindow(tester, const Size(417, 900));
    await openSettings(tester);
    expect(leftOf(tester, back), greaterThanOrEqualTo(controlsRight));
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(back, findsNothing);
  }, variant: ios);

  for (final width in [320.0, 417.0, 700.0, 1024.0]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      testWidgets('bars at $width wide, text $scale: apart and clear', (
        tester,
      ) async {
        await pumpApp(tester);
        await setPadWindow(tester, Size(width, 900));
        setTextScale(tester, scale);
        await tester.pumpAndSettle();
        await openSettings(tester);
        expectBarApart(tester, 'Settings');
        await tester.tap(back);
        await tester.pumpAndSettle();
        await goToTab(tester, 'Tasks');
        await openNewTaskForm(tester);
        // Two panes close the form, one pane goes back.
        if (back.evaluate().isNotEmpty) {
          expectBarApart(tester, 'New task', trailing: 'Save');
          await tester.tap(back);
          await tester.pumpAndSettle();
          expect(find.text('New task'), findsNothing);
        }
      }, variant: ios);
    }
  }

  testWidgets('two panes: the detail beside the list does not move', (
    tester,
  ) async {
    final close = find.byIcon(CupertinoIcons.xmark);
    await pumpApp(tester, width: 1024);
    await goToTab(tester, 'Tasks');
    await openNewTaskForm(tester);
    final left = leftOf(tester, close);
    await setPadWindow(tester, const Size(1000, 900));
    expect(leftOf(tester, close), left);
  }, variant: ios);

  testWidgets('a resize keeps unsaved text, focus and scroll', (tester) async {
    await pumpApp(tester);
    await setPadWindow(tester, screen);
    // One pane, in a window the form has to scroll in.
    await setPadWindow(tester, const Size(800, 500));
    await goToTab(tester, 'Tasks');
    await openNewTaskForm(tester);
    await tester.enterText(find.byType(EditableText).first, 'Essay draft');
    await tester.pumpAndSettle();
    final field = tester.state<EditableTextState>(
      find.byType(EditableText).first,
    );
    final scroll = tester.state<ScrollableState>(
      find
          .ancestor(
            of: find.byType(EditableText).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    scroll.position.jumpTo(20);
    await tester.pumpAndSettle();
    for (final size in const [Size(417, 500), Size(320, 500), Size(800, 500)]) {
      await setPadWindow(tester, size);
      expect(scroll.position.pixels, 20, reason: '$size');
      expect(field.mounted, isTrue);
      expect(field.textEditingValue.text, 'Essay draft');
      expect(field.widget.focusNode.hasFocus, isTrue);
    }
    expect(leftOf(tester, back), greaterThanOrEqualTo(controlsRight));
    // Full screen needs no scrolling; the text and focus stay.
    await setPadWindow(tester, screen);
    expect(field.textEditingValue.text, 'Essay draft');
    expect(field.widget.focusNode.hasFocus, isTrue);
  }, variant: ios);

  testWidgets('quick add in a short window: Cancel is clear and works', (
    tester,
  ) async {
    await pumpApp(tester);
    await setPadWindow(tester, const Size(417, 560));
    await goToTab(tester, 'Tasks');
    await openQuickAdd(tester);
    expect(
      leftOf(tester, barButton('Cancel')),
      greaterThanOrEqualTo(controlsRight),
    );
    await tester.tap(barButton('Cancel'));
    await tester.pumpAndSettle();
    expect(barButton('Cancel'), findsNothing);
  }, variant: ios);

  for (final scale in [1.0, 2.0, 3.0]) {
    testWidgets('a session sheet that reaches the top, text $scale', (
      tester,
    ) async {
      setTextScale(tester, scale);
      await openSkipSheet(tester, const Size(320, 500));
      final cancel = tester.getRect(barButton(SessionCopy.cancel));
      final save = tester.getRect(
        find
            .descendant(
              of: find.byType(CupertinoNavigationBar),
              matching: find.byType(CupertinoButton),
            )
            .last,
      );
      expect(cancel.left, greaterThanOrEqualTo(controlsRight));
      expect(save.left, greaterThanOrEqualTo(cancel.right));
      expect(save.right, lessThanOrEqualTo(320));
      await tester.tap(barButton(SessionCopy.cancel));
      await tester.pumpAndSettle();
      expect(barButton(SessionCopy.cancel), findsNothing);
    }, variant: ios);
  }

  testWidgets('a sheet that starts below the controls does not move', (
    tester,
  ) async {
    await openSkipSheet(tester, const Size(417, 900));
    expect(
      leftOf(tester, barButton(SessionCopy.cancel)),
      lessThan(controlsRight - 30),
    );
  }, variant: ios);

  testWidgets('onboarding: Back is clear of the controls', (tester) async {
    await pumpApp(tester, onboarding: true);
    await setPadWindow(tester, const Size(320, 700));
    await tester.ensureVisible(find.text(OnboardingCopy.getStarted));
    await tester.pumpAndSettle();
    await tester.tap(find.text(OnboardingCopy.getStarted));
    await tester.pumpAndSettle();
    expect(leftOf(tester, back), greaterThanOrEqualTo(controlsRight));
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(back, findsNothing);
  }, variant: ios);

  testWidgets('a resize moves Back of an open page both ways', (tester) async {
    await pumpApp(tester);
    await setPadWindow(tester, screen);
    await openSettings(tester);
    final full = leftOf(tester, back);
    await setPadWindow(tester, const Size(417, 900));
    expect(leftOf(tester, back), greaterThanOrEqualTo(controlsRight));
    await setPadWindow(tester, screen);
    expect(leftOf(tester, back), full);
  }, variant: ios);

  testWidgets('quick add in a tall window stays put', (tester) async {
    await pumpApp(tester);
    await setPadWindow(tester, const Size(417, 900));
    await goToTab(tester, 'Tasks');
    await openQuickAdd(tester);
    expect(leftOf(tester, barButton('Cancel')), lessThan(controlsRight - 30));
  }, variant: ios);

  testWidgets('a resize keeps quick add open with its typed text', (
    tester,
  ) async {
    await pumpApp(tester);
    await setPadWindow(tester, screen);
    await goToTab(tester, 'Tasks');
    await openQuickAdd(tester);
    await tester.enterText(find.byType(EditableText).first, 'Lab report');
    await tester.pumpAndSettle();
    final field = tester.state<EditableTextState>(
      find.byType(EditableText).first,
    );
    for (final size in const [Size(417, 560), Size(320, 900), screen]) {
      await setPadWindow(tester, size);
      expect(field.mounted, isTrue);
      expect(field.textEditingValue.text, 'Lab report');
      expect(field.widget.focusNode.hasFocus, isTrue);
      final short = size.height < 700 && size != screen;
      expect(
        leftOf(tester, barButton('Cancel')),
        short
            ? greaterThanOrEqualTo(controlsRight)
            : lessThan(controlsRight - 30),
      );
    }
  }, variant: ios);

  // A: titles with little room stay on one line.
  for (final scale in [1.0, 1.5, 2.0, 3.0]) {
    for (final (name, route, title, trailing) in [
      ('rhythm', Routes.onboardingRhythm, OnboardingCopy.rhythmTitle, null),
      (
        'planning',
        Routes.planningDefaults(Routes.today),
        PlanningDefaultsCopy.title,
        'Save',
      ),
      (
        'busy',
        Routes.studyTimes(Routes.today),
        StudyTimesCopy.addBusyTitle,
        'Save',
      ),
      (
        'study time',
        Routes.studyTimes(Routes.today),
        StudyTimesCopy.editTitle,
        'Save',
      ),
    ]) {
      testWidgets('$name title at 320 wide, text $scale: whole, one line', (
        tester,
      ) async {
        final db = await testDatabase(tester);
        // Onboarding's own route only opens while onboarding is needed.
        final first = name == 'rhythm';
        if (!first) await addStudyTimes(tester, db);
        await pumpApp(tester, database: db, onboarding: first);
        GoRouter.of(tester.element(find.byType(Scaffold).first)).goNamed(route);
        await tester.pumpAndSettle();
        // The two forms open from the study times page, at normal text.
        if (name == 'busy') {
          await tapVisible(tester, find.text(StudyTimesCopy.addBusy));
        } else if (name == 'study time') {
          await tapVisible(tester, studyChip('Monday', '18:00', '21:00'));
        }
        await setPadWindow(tester, const Size(320, 900));
        setTextScale(tester, scale);
        await tester.pumpAndSettle();
        expectWholeTitle(tester, title, trailing: trailing);
      }, variant: ios);
    }

    testWidgets('quick add title at 320 wide, text $scale: whole, one line', (
      tester,
    ) async {
      await pumpApp(tester);
      await setPadWindow(tester, const Size(320, 600));
      await goToTab(tester, 'Tasks');
      setTextScale(tester, scale);
      await tester.pumpAndSettle();
      await openQuickAdd(tester);
      expectWholeTitle(tester, QuickAddCopy.title, trailing: 'Save');
    }, variant: ios);
  }

  testWidgets('full screen: the title is drawn as before', (tester) async {
    await pumpApp(tester);
    await setPadWindow(tester, screen);
    await openSettings(tester);
    expect(
      find.descendant(
        of: find.byType(CupertinoNavigationBar),
        matching: find.byType(FittedBox),
      ),
      findsNothing,
    );
  }, variant: ios);

  // D: a wheel popup that reaches the top of a short window.
  for (final (picker, open) in [
    (
      'date',
      (BuildContext c) => pickCivilDate(c, initial: CivilDate(2026, 10, 12)),
    ),
    ('time', (BuildContext c) => pickMinuteOfDay(c, initial: 600)),
  ]) {
    for (final (height, bottom, clear) in const [
      (340.0, 0.0, true),
      (370.0, 20.0, true),
      (370.0, 0.0, false),
      (900.0, 0.0, false),
    ]) {
      testWidgets('$picker picker, $height tall, $bottom under it', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light, platform: TargetPlatform.iOS),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => open(context),
                child: const Text('open'),
              ),
            ),
          ),
        );
        tester.view.padding = FakeViewPadding(bottom: bottom * 2);
        tester.view.viewPadding = FakeViewPadding(bottom: bottom * 2);
        await setPadWindow(tester, Size(417, height));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(
          leftOf(tester, barButton('Cancel')),
          clear ? greaterThanOrEqualTo(controlsRight) : lessThan(30),
        );
        await tester.tap(barButton('Cancel'));
        await tester.pumpAndSettle();
        expect(barButton('Cancel'), findsNothing);
      }, variant: ios);
    }

    // QA: the inset once took its room from Cancel alone, which then broke
    // inside the word and pushed the wheel out of the popup.
    for (final scale in const [1.0, 1.5, 2.0, 3.0]) {
      testWidgets('$picker picker in the narrowest window, text $scale', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light, platform: TargetPlatform.iOS),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => open(context),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await setPadWindow(tester, const Size(320, 340));
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final label in ['Cancel', 'Done']) {
          final drawn = find.descendant(
            of: barButton(label),
            matching: find.byType(RichText),
          );
          final text = tester.renderObject<RenderParagraph>(drawn);
          final tops = {
            for (final box in text.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: label.length),
            ))
              box.top,
          };
          expect(tops, hasLength(1), reason: '$label is on one line');
          // Smaller only as far as needed: the two share what the inset leaves.
          final shrunk = tester.getRect(drawn).height / text.size.height;
          expect(
            17 * scale * shrunk,
            greaterThanOrEqualTo(scale == 1 ? 17 : 24),
            reason: 'drawn size of $label',
          );
        }
        final cancel = tester.getRect(barButton('Cancel'));
        final done = tester.getRect(barButton('Done'));
        expect(cancel.left, greaterThanOrEqualTo(controlsRight));
        expect(cancel.right, lessThanOrEqualTo(done.left));
        expect(done.right, lessThanOrEqualTo(320));
        expect(cancel.height, greaterThanOrEqualTo(44));
        expect(
          tester.getSize(find.byType(CupertinoDatePicker)).height,
          greaterThan(180),
        );
      }, variant: ios);
    }
  }
}
