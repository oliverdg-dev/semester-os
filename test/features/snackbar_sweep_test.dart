import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/undo_token.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/availability/data/availability_repository.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/sessions/presentation/mini_session_bar.dart';
import 'package:semester_os/features/sessions/presentation/session_timer_screen.dart';
import 'package:semester_os/features/tasks/presentation/task_actions.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';

import '../support/load_fonts.dart';
import '../support/onboarding_ui.dart';
import '../support/pump_app.dart';
import '../support/session_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Every kind of snackbar shown once, then the window, the system insets, the
/// keyboard and the text size change under it. In each of those the bar is on
/// the screen above the keyboard, at least one whole line of its words shows,
/// and its action can be tapped.
void main() {
  setUpAll(loadAppFonts);

  const long = '${AvailabilityRepository.undoOverlapMessage} (SEM-DATA-001)';

  for (final (screen, session, bold) in const [
    ('Plan', _Session.none, false),
    ('Plan', _Session.paused, false),
    ('Plan', _Session.paused, true),
    ('Plan', _Session.long, false),
    ('Plan', _Session.parked, false),
    ('Tasks', _Session.none, false),
    ('Tasks', _Session.paused, false),
    ('a task form', _Session.none, false),
    ('a task form', _Session.paused, false),
    ('Today', _Session.paused, false),
    ('Today', _Session.long, false),
    ('the timer', _Session.paused, false),
    ('setup', _Session.none, false),
  ]) {
    testWidgets('$screen, session ${session.name}${bold ? ', bold' : ''}', (
      tester,
    ) async {
      if (bold) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(boldText: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      await _open(tester, screen, session);
      var saved = 0;
      final kinds = <String, void Function(BuildContext)>{
        'Saved': (page) =>
            ScaffoldMessenger.of(page)
                .showSnackBar(messageSnackBar('Saved', persist: true)),
        'long': (page) =>
            ScaffoldMessenger.of(page)
                .showSnackBar(messageSnackBar(long, persist: true)),
        'Undo': (page) => showUndoSnackBar(
          page,
          page as WidgetRef,
          message: long,
          token: UndoToken('x', () async => saved++),
        ),
        'Task added': (page) =>
            ScaffoldMessenger.of(page)
                .showSnackBar(taskAddedSnackBar(count: 1, onSchedule: () {})),
      };
      final failures = <String>[];
      for (final MapEntry(key: kind, value: show) in kinds.entries) {
        // Shown upright at the usual text, and sideways at the largest.
        for (final (start, startScale) in const [
          (Size(320, 568), 1.0),
          (Size(844, 390), 3.0),
        ]) {
          _set(tester, start, _insets.first, 0, startScale);
          await settleUi(tester);
          ScaffoldMessenger.of(_page(tester)).removeCurrentSnackBar();
          await settleUi(tester);
          show(_page(tester));
          await settleUi(tester);
          // Text first: the bar is up when it changes.
          final scales = startScale == 1 ? [3.0, 2.0, 1.0] : [1.0, 2.0, 3.0];
          for (final scale in scales) {
            for (final size in _sizes) {
              for (final inset in _insets) {
                // Insets at the sides are a phone turned sideways.
                if (inset.side > 0 && size.width < size.height) continue;
                for (final keyboard in [0.0, 200.0, 300.0]) {
                  // No phone 320 high has a keyboard of 300.
                  if (size.height - keyboard < 100) continue;
                  _set(tester, size, inset, keyboard, scale);
                  // Zero time, so a bar that leaves by itself stays.
                  for (var i = 0; i < 3; i++) {
                    await tester.pump();
                  }
                  final where =
                      '$kind from $start $size $inset keyboard $keyboard '
                      'text $scale';
                  _expectSessionBarRoom(tester, where);
                  final wrong = _wrong(tester, size, keyboard);
                  if (wrong != null) failures.add('$where: $wrong');
                }
              }
            }
          }
        }
      }
      expect(
        failures,
        isEmpty,
        reason: '${failures.length}:\n${failures.take(40).join('\n')}',
      );
    }, variant: bothPlatforms);
  }

  // Room is kept for the session bar only where it shows: with none on screen
  // a snackbar and the add button are as they are with no session.
  for (final (screen, session) in const [
    ('Today', _Session.paused),
    ('the timer', _Session.paused),
    ('Plan', _Session.parked),
  ]) {
    testWidgets('$screen, session ${session.name}: no room kept for a bar', (
      tester,
    ) async {
      final measured = <List<Object>>[];
      for (final with_ in [_Session.none, session]) {
        await tester.pumpWidget(const SizedBox());
        // Each app is opened in the usual window.
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await _open(tester, screen, with_);
        final here = <Object>[];
        for (final scale in [1.0, 2.0, 3.0]) {
          _set(tester, const Size(568, 320), _insets.first, 0, scale);
          await settleUi(tester);
          ScaffoldMessenger.of(_page(tester))
            ..removeCurrentSnackBar()
            // Long enough to be cut by any room that is kept.
            ..showSnackBar(messageSnackBar(long * 4, persist: true));
          await settleUi(tester);
          here.add(tester.getSize(_scroll).height);
          if (screen == 'Today') {
            here.add(find.byType(FloatingActionButton).evaluate().length);
          }
        }
        measured.add(here);
      }
      expect(measured[1], measured[0]);
      // The navigation bar and nothing more is what a snackbar is told.
      expect(
        tester.widget<SnackBarBase>(find.byType(SnackBarBase).first).bars,
        isIos ? 50 : 80,
      );
    }, variant: bothPlatforms);
  }

  testWidgets('a parked session turning paused under a snackbar', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    await parkedSession(tester, h, task, endedMinutesAgo: -1);
    await pumpToday(tester, h);
    await goToTab(tester, 'Plan');
    _set(tester, const Size(568, 320), _insets.first, 0, 2);
    await settleUi(tester);
    expect(barShown(tester), isFalse);
    ScaffoldMessenger.of(_page(tester))
        .showSnackBar(messageSnackBar(long, persist: true));
    await settleUi(tester);
    final before = tester.getSize(_scroll).height;
    await runClock(tester, h, const Duration(seconds: 70));
    expect(barShown(tester), isTrue);
    expect(_wrong(tester, const Size(568, 320), 0), isNull);
    _expectSessionBarRoom(tester, 'after the clock');
    expect(tester.getSize(_scroll).height, lessThan(before));
  }, variant: bothPlatforms);

  testWidgets('a running session does not rebuild the shell each second', (
    tester,
  ) async {
    final h = todayHarness();
    await runningSession(tester, h, await seedEssay(tester, h));
    await pumpToday(tester, h);
    await goToTab(tester, 'Plan');
    expect(barShown(tester), isTrue);
    AdaptiveShell shell() => tester.widget(find.byType(AdaptiveShell));
    final before = shell();
    await runClock(tester, h, const Duration(seconds: 5));
    expect(identical(shell(), before), isTrue);
  });

  for (final session in [_Session.paused, _Session.long, _Session.running]) {
    testWidgets('session ${session.name}: the bar is never over maxHeightIn', (
      tester,
    ) async {
      await _open(tester, 'Plan', session);
      final over = <String>[];
      for (final width in [280.0, 320.0, 359.0, 360.0, 390.0, 568.0, 844.0]) {
        for (final height in [320.0, 568.0]) {
          for (final scale in [0.85, 1.0, 1.3, 1.5, 1.6, 2.0, 3.0]) {
            _set(tester, Size(width, height), _insets[1], 0, scale);
            await settleUi(tester);
            final thrown = tester.takeException();
            // Logged in TODOS.md: iOS, two lines of text in 280.
            final known = isIos && width == 280 && height == 568 && scale == 2;
            if (thrown != null && !known) {
              over.add('$width x $height text $scale: $thrown');
            }
            final context = tester.element(miniBar);
            final taken =
                tester.getSize(miniBar).height -
                MediaQuery.paddingOf(context).bottom;
            final most = MiniSessionBar.maxHeightIn(context);
            if (taken > most + 0.5) {
              over.add('$width x $height text $scale: $taken of $most');
            }
            // At the usual text nothing of an ordinary bar is scrolled away,
            // nor in a short window up to text 1.5.
            if (session == _Session.paused &&
                width >= 320 &&
                (scale <= 1 || (height == 320 && scale <= 1.5))) {
              final state = tester.state<ScrollableState>(
                inBar(find.byType(Scrollable)),
              );
              expect(
                state.position.maxScrollExtent,
                0,
                reason: '$width x $height text $scale',
              );
            }
          }
        }
      }
      expect(over, isEmpty);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  }

  testWidgets('bars that were whole before stay whole over a keyboard', (
    tester,
  ) async {
    await _open(tester, 'Plan', _Session.paused);
    for (final scale in [1.0, 1.3]) {
      _set(tester, const Size(360, 640), _insets.first, 300, scale);
      await settleUi(tester);
      final page = _page(tester);
      showConfirmationSnackBar(page, long);
      await settleUi(tester);
      expect(_words(tester).maxScrollExtent, 0, reason: 'plain $scale');
      ScaffoldMessenger.of(page).removeCurrentSnackBar();
      showUndoSnackBar(
        page,
        page as WidgetRef,
        message: long,
        token: UndoToken('x', () async {}),
      );
      await settleUi(tester);
      expect(_words(tester).maxScrollExtent, 0, reason: 'Undo $scale');
      ScaffoldMessenger.of(page).removeCurrentSnackBar();
      await settleUi(tester);
    }
  }, variant: bothPlatforms);

  testWidgets(
    'the add button stays where it fits, and goes where it does not',
    (tester) async {
      await _open(tester, 'Tasks', _Session.paused);
      final button = find.byType(FloatingActionButton);
      Future<void> at(Size size, double top, double scale) async {
        _set(tester, size, (top: top, bottom: 0.0, side: 0.0), 0, scale);
        await settleUi(tester);
        ScaffoldMessenger.of(_page(tester))
          ..removeCurrentSnackBar()
          ..showSnackBar(messageSnackBar('Saved', persist: true));
        await settleUi(tester);
      }

      // Android only has the button; iOS adds in the navigation bar.
      await at(const Size(844, 390), 0, 3);
      expect(button, isIos ? findsNothing : findsOneWidget);
      // Under a status bar the same room can be too little.
      for (var height = 320.0; height <= 480; height += 8) {
        await at(Size(568, height), 24, 1);
        for (final element in button.evaluate()) {
          expect(
            tester.getRect(find.byWidget(element.widget)).top,
            greaterThanOrEqualTo(24 + kToolbarHeight),
            reason: '$height high',
          );
        }
      }
    },
    variant: bothPlatforms,
  );
}

typedef _Inset = ({double top, double bottom, double side});

const _sizes = [
  Size(320, 568),
  Size(360, 640),
  Size(568, 320),
  Size(667, 375),
  Size(844, 390),
  Size(1024, 768),
];

const List<_Inset> _insets = [
  (top: 24, bottom: 0, side: 0),
  (top: 24, bottom: 24, side: 0),
  (top: 24, bottom: 48, side: 0),
  (top: 24, bottom: 21, side: 48),
];

void _set(
  WidgetTester tester,
  Size size,
  _Inset inset,
  double keyboard,
  double scale,
) {
  resizeWindow(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  tester.view.viewPadding = FakeViewPadding(
    top: inset.top,
    bottom: inset.bottom,
    left: inset.side,
    right: inset.side,
  );
  tester.view.padding = FakeViewPadding(
    top: inset.top,
    bottom: keyboard > 0 ? 0 : inset.bottom,
    left: inset.side,
    right: inset.side,
  );
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
}

/// Which session is in progress. [long] is a running one with the longest
/// minutes; [parked] one still ahead, which no bar shows.
enum _Session { none, paused, running, long, parked }

Future<void> _open(WidgetTester tester, String screen, _Session session) async {
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final h = todayHarness();
  if (screen == 'setup') {
    await pumpOnboarding(tester, h);
    await tapText(tester, OnboardingCopy.getStarted);
    await tapText(tester, OnboardingCopy.custom);
    return;
  }
  final task = await seedEssay(tester, h);
  switch (session) {
    case _Session.none:
      break;
    case _Session.paused:
      await pausedSession(tester, h, task);
    case _Session.running:
      await runningSession(tester, h, task);
    case _Session.long:
      await runningSession(tester, h, task, minutesAgo: 59999, minutes: 59999);
    case _Session.parked:
      await parkedSession(tester, h, task, endedMinutesAgo: -60);
  }
  await pumpToday(tester, h);
  if (screen == 'Today') return;
  await goToTab(tester, screen == 'Plan' ? 'Plan' : 'Tasks');
  if (screen == 'a task form') {
    await pushRoute(tester, Routes.taskNew);
    expect(find.byType(TaskFormScreen), findsOneWidget);
  }
  if (screen == 'the timer') {
    await pushRoute(tester, Routes.timer(Routes.tasks));
    expect(find.byType(SessionTimerScreen), findsOneWidget);
  }
}

/// A context (and `WidgetRef`) on the page shown.
BuildContext _page(WidgetTester tester) => tester.allElements.lastWhere(
  (e) => e is WidgetRef && e.findAncestorWidgetOfExactType<Scaffold>() != null,
);

Finder get _scroll => find.descendant(
  of: find.byType(SnackBar),
  matching: find.byType(SingleChildScrollView),
);

ScrollPosition _words(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: _scroll, matching: find.byType(Scrollable)),
    )
    .position;

/// The session bar is no taller than what a snackbar leaves for it.
void _expectSessionBarRoom(WidgetTester tester, String where) {
  if (miniBar.evaluate().isEmpty || !barShown(tester)) return;
  final context = tester.element(miniBar);
  expect(
    tester.getSize(miniBar).height - MediaQuery.paddingOf(context).bottom,
    lessThanOrEqualTo(MiniSessionBar.maxHeightIn(context) + 0.5),
    reason: where,
  );
}

/// What is wrong with the bar on screen, or null.
String? _wrong(WidgetTester tester, Size size, double keyboard) {
  final thrown = tester.takeException();
  if (thrown != null) return '$thrown'.split('\n').first;
  if (_scroll.evaluate().isEmpty) return 'no snackbar';
  final screen = Rect.fromLTRB(
    -0.5,
    -0.5,
    size.width + 0.5,
    size.height - keyboard + 0.5,
  );
  bool inside(Rect r) => screen.expandToInclude(r) == screen;
  final words = tester.getRect(_scroll);
  final line = tester
      .renderObject<RenderParagraph>(
        find.descendant(of: _scroll, matching: find.byType(RichText)).first,
      )
      .preferredLineHeight;
  if (words.height < line - 0.5) return 'words ${words.height} of $line';
  if (!inside(words)) return 'words off screen: $words';
  final action = find.byType(SnackBarAction);
  if (action.evaluate().isNotEmpty) {
    final r = tester.getRect(action);
    final target = isIos ? 44.0 : 48.0;
    if (r.height < target - 0.01 || r.width < target - 0.01) {
      return 'target ${r.size}';
    }
    if (!inside(r)) return 'action off screen: $r';
    if (action.hitTestable().evaluate().isEmpty) return 'action covered';
  }
  for (final element in find.byType(FloatingActionButton).evaluate()) {
    final r = tester.getRect(find.byWidget(element.widget));
    if (r.overlaps(words.deflate(0.5))) return 'add button over the words';
  }
  return null;
}
