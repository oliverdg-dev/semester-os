import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/domain/undo_token.dart';
import 'package:semester_os/core/widgets/page_scaffold.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/availability/data/availability_repository.dart';
import 'package:semester_os/features/availability/presentation/study_times_screen.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';
import 'package:semester_os/features/tasks/presentation/task_actions.dart';

import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/session_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Long snackbars in small windows and at large text: they stay on the screen,
/// the words scroll and are spoken whole, and what can be tapped stays in
/// reach.
void main() {
  setUpAll(loadAppFonts);

  const long = '${AvailabilityRepository.undoOverlapMessage} (SEM-DATA-001)';
  const windows = [
    Size(320, 568),
    Size(360, 640),
    Size(568, 320),
    Size(844, 390),
    Size(1024, 768),
  ];

  for (final size in windows) {
    for (final session in [false, true]) {
      for (final tab in ['Plan', 'Tasks']) {
        testWidgets('$tab at $size${session ? ' with a session bar' : ''}: '
            'plain messages', (tester) async {
          await _open(tester, tab, size, session: session);
          final handle = tester.ensureSemantics();
          for (final message in [long, BackupCopy.restored]) {
            showConfirmationSnackBar(_page(tester), message);
            // The text grows and shrinks while the bar is up.
            for (final scale in [1.0, 2.0, 3.0, 1.0]) {
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              await settleUi(tester);
              final reason = '$scale: $message';
              _expectOnScreen(tester, size, reason);
              _expectSpoken(tester, message);
              await _expectReadToTheEnd(tester, message, reason);
              if (scale == 1) {
                expect(
                  _words(tester).position.maxScrollExtent,
                  0,
                  reason: 'ordinary text does not scroll: $reason',
                );
              }
            }
          }
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }
  }

  for (final screenReader in [false, true]) {
    testWidgets('rotating and resizing with a long message up'
        '${screenReader ? ', screen reader on' : ''}', (tester) async {
      if (screenReader) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(accessibleNavigation: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      await _open(tester, 'Plan', const Size(1024, 768), session: true);
      tester.platformDispatcher.textScaleFactorTestValue = 3;
      await settleUi(tester);
      // It stays for all of this; a confirmation would leave after 4 s.
      ScaffoldMessenger.of(_page(tester))
          .showSnackBar(messageSnackBar(long, persist: true));
      await settleUi(tester);
      for (final size in [...windows.reversed, const Size(568, 320)]) {
        resizeWindow(tester, size);
        await settleUi(tester);
        _expectOnScreen(tester, size, '$size');
      }
      // The keyboard comes up, then goes.
      resizeWindow(tester, const Size(320, 568));
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await settleUi(tester);
      _expectOnScreen(tester, const Size(320, 308), 'keyboard');
      tester.view.resetViewInsets();
      await settleUi(tester);
      _expectOnScreen(tester, const Size(320, 568), 'keyboard gone');
    }, variant: bothPlatforms);
  }

  for (final size in windows) {
    testWidgets(
      'Task added at $size: Schedule in reach, the words in a column wide '
      'enough to read',
      (tester) async {
        await _open(tester, 'Tasks', size, session: true);
        var scheduled = 0;
        for (final scale in [1.0, 2.0, 3.0]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await settleUi(tester);
          final page = _page(tester);
          ScaffoldMessenger.of(page)
            ..removeCurrentSnackBar()
            ..showSnackBar(
              taskAddedSnackBar(count: 1, onSchedule: () => scheduled++),
            );
          await settleUi(tester);
          _expectOnScreen(tester, size, '$scale');
          final words = find.descendant(
            of: find.byType(SnackBar),
            matching: find.byType(SingleChildScrollView),
          );
          expect(tester.getSize(words).width, greaterThanOrEqualTo(120));
          expect(tester.getSize(words).height, greaterThanOrEqualTo(40));
          _expectTarget(tester, find.byType(SnackBarAction), '$scale');
          await tester.tap(find.text('Schedule'));
          await settleUi(tester);
        }
        expect(scheduled, 3);
      },
      variant: bothPlatforms,
    );
  }

  for (final size in windows) {
    testWidgets('a long Undo at $size with a session bar: Undo in reach', (
      tester,
    ) async {
      await _open(tester, 'Plan', size, session: true);
      tester.platformDispatcher.textScaleFactorTestValue = 3;
      await settleUi(tester);
      var undone = false;
      final page = _page(tester);
      showUndoSnackBar(
        page,
        page as WidgetRef,
        message: long,
        token: UndoToken('x', () async => undone = true),
      );
      await settleUi(tester);
      _expectOnScreen(tester, size, '$size');
      _expectTarget(tester, find.byType(SnackBarAction), '$size');
      await tester.tap(find.text('Undo'));
      await settleUi(tester);
      expect(undone, isTrue);
    }, variant: bothPlatforms);
  }

  testWidgets(
    'a page pushed in a tab at 568x320, text 2: its bar keeps its room',
    (tester) async {
      final h = todayHarness();
      await pausedSession(tester, h, await seedEssay(tester, h));
      await pumpToday(tester, h);
      await pushRoute(tester, Routes.studyTimes(Routes.today));
      resizeWindow(tester, const Size(568, 320));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await settleUi(tester);
      showConfirmationSnackBar(
        tester.element(find.byType(StudyTimesScreen)),
        long,
      );
      await settleUi(tester);
      _expectOnScreen(tester, const Size(568, 320), 'pushed');
    },
    variant: bothPlatforms,
  );

  testWidgets(
    'the add button leaves rather than reach into the app bar, and returns',
    (tester) async {
      await _open(tester, 'Tasks', const Size(568, 320), session: true);
      final button = find.byType(FloatingActionButton);
      // What the button is for; iOS has it in the navigation bar.
      final add = isIos
          ? find.bySemanticsLabel('Add task')
          : find.byTooltip('Add task');
      void expectBelowAppBar() {
        for (final element in button.evaluate()) {
          expect(
            tester.getRect(find.byWidget(element.widget)).top,
            greaterThanOrEqualTo(
              tester.getRect(find.text('Tasks').first).bottom,
            ),
          );
        }
      }

      expect(add, findsOneWidget);
      showConfirmationSnackBar(_page(tester), 'Saved');
      await settleUi(tester);
      expect(button, findsNothing);
      if (isIos) expect(add, findsOneWidget);
      // A taller window has room for it again while the bar shows.
      resizeWindow(tester, const Size(360, 640));
      await settleUi(tester);
      expect(add, findsOneWidget);
      expectBelowAppBar();
      resizeWindow(tester, const Size(568, 320));
      await settleUi(tester);
      expect(button, findsNothing);
      ScaffoldMessenger.of(_page(tester)).removeCurrentSnackBar();
      await settleUi(tester);
      expect(add, findsOneWidget);
    },
    variant: bothPlatforms,
  );

  // Onboarding's custom times: a page with its own bar at the bottom.
  testWidgets('a long message rests above a page\'s own bottom bar', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    setWindowSize(tester, 568, 320);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        builder: (context, child) => AppScaffoldMessenger(child: child!),
        home: DetailScaffold(
          title: 'Study times',
          body: const SizedBox.expand(),
          bottomBar: Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: FilledButton(onPressed: () {}, child: const Text('Next')),
          ),
        ),
      ),
    );
    ScaffoldMessenger.of(tester.element(find.byType(DetailScaffold)))
        .showSnackBar(messageSnackBar(long, persist: true));
    await tester.pumpAndSettle();
    _expectOnScreen(tester, const Size(568, 320), 'bottom bar');
  }, variant: bothPlatforms);

  // What a Scaffold keeps at its bottom is told to the snackbar. With hardly
  // any room the space above and below the words gives way first; and one
  // line shows even if more was told than is there.
  for (final (told, there) in const [(230.0, 230.0), (260.0, 200.0)]) {
    testWidgets('$told told, $there there: one whole line', (tester) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.platformDispatcher.textScaleFactorTestValue = 3;
      setWindowSize(tester, 400, 320);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          builder: (context, child) => AppScaffoldMessenger(child: child!),
          home: SnackBarBase(
            bars: told,
            child: Scaffold(bottomNavigationBar: SizedBox(height: there)),
          ),
        ),
      );
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
          .showSnackBar(messageSnackBar(long, persist: true));
      await tester.pumpAndSettle();
      _expectOnScreen(tester, const Size(400, 320), '$told');
      final words = find.descendant(
        of: find.byType(SnackBar),
        matching: find.byType(SingleChildScrollView),
      );
      final line = tester
          .renderObject<RenderParagraph>(
            find.descendant(of: words, matching: find.byType(RichText)),
          )
          .preferredLineHeight;
      expect(tester.getSize(words).height, greaterThanOrEqualTo(line));
    }, variant: bothPlatforms);
  }

  // A bottom bar can grow under a snackbar: setup's shows why Continue failed.
  testWidgets('a bottom bar growing under a snackbar', (tester) async {
    setWindowSize(tester, 400, 320);
    var height = 80.0;
    late StateSetter grow;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        builder: (context, child) => AppScaffoldMessenger(child: child!),
        home: StatefulBuilder(
          builder: (context, setState) {
            grow = setState;
            return SnackBarAboveBar(
              bar: SizedBox(height: height),
              builder: (bar) => Scaffold(bottomNavigationBar: bar),
            );
          },
        ),
      ),
    );
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
        .showSnackBar(messageSnackBar(long * 4, persist: true));
    await tester.pumpAndSettle();
    for (final next in [220.0, 1000.0, 80.0]) {
      grow(() => height = next);
      await tester.pumpAndSettle();
      _expectOnScreen(tester, const Size(400, 320), 'bar $next');
    }
  }, variant: bothPlatforms);

  // Every snackbar is built by the helpers, so it cannot run off the screen.
  test('no snackbar is built outside undo_snackbar.dart', () {
    final own = RegExp(r'\bSnackBar\(');
    expect([
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.endsWith('core/widgets/undo_snackbar.dart') &&
            own.hasMatch(file.readAsStringSync()))
          file.path,
    ], isEmpty);
  });
}

Future<void> _open(
  WidgetTester tester,
  String tab,
  Size size, {
  required bool session,
}) async {
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final h = todayHarness();
  final task = await seedEssay(tester, h);
  if (session) await pausedSession(tester, h, task);
  await pumpToday(tester, h);
  await goToTab(tester, tab);
  resizeWindow(tester, size);
  await settleUi(tester);
}

/// A context (and `WidgetRef`) on the page shown.
BuildContext _page(WidgetTester tester) => tester.allElements.firstWhere(
  (e) => e is WidgetRef && e.findAncestorWidgetOfExactType<Scaffold>() != null,
);

ScrollableState _words(WidgetTester tester) => tester.state(
  find.descendant(of: find.byType(SnackBar), matching: find.byType(Scrollable)),
);

/// Nothing thrown, and the bar inside the window.
void _expectOnScreen(WidgetTester tester, Size size, String reason) {
  expect(tester.takeException(), isNull, reason: reason);
  final bar = tester.getRect(
    find
        .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
        .first,
  );
  expect(bar.top, greaterThanOrEqualTo(0), reason: reason);
  expect(bar.bottom, lessThanOrEqualTo(size.height), reason: reason);
}

/// Scrolls the words to their end: their last line is then inside the window of
/// the bar that shows them.
Future<void> _expectReadToTheEnd(
  WidgetTester tester,
  String message,
  String reason,
) async {
  final position = _words(tester).position;
  if (position.maxScrollExtent > 0) {
    // Enough of it shows to read a line, and to drag.
    expect(
      position.viewportDimension,
      greaterThanOrEqualTo(48),
      reason: reason,
    );
  }
  position.jumpTo(position.maxScrollExtent);
  await tester.pump();
  final shown = tester.getRect(
    find.descendant(
      of: find.byType(SnackBar),
      matching: find.byType(SingleChildScrollView),
    ),
  );
  expect(
    tester.getRect(find.text(message)).bottom,
    lessThanOrEqualTo(shown.bottom + 0.5),
    reason: reason,
  );
  position.jumpTo(0);
  await tester.pump();
}

void _expectSpoken(WidgetTester tester, String message) {
  var node = tester.getSemantics(find.bySemanticsLabel(message).first);
  while (!node.flagsCollection.isLiveRegion && node.parent != null) {
    node = node.parent!;
  }
  expect(node.flagsCollection.isLiveRegion, isTrue);
  expect(node.label, message);
}

void _expectTarget(WidgetTester tester, Finder action, String reason) {
  final size = tester.getSize(action);
  final target = isIos ? 44.0 : 48.0;
  expect(size.width, greaterThanOrEqualTo(target), reason: reason);
  expect(size.height, greaterThanOrEqualTo(target), reason: reason);
  expect(action.hitTestable(), findsOneWidget, reason: reason);
}
