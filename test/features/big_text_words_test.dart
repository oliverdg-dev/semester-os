import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/grouped_list.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/mini_session_bar.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';

import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/session_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Large text does not split a word where a layout exists that keeps it whole:
/// the mini session bar and the iOS grouped row. In its own file: the real
/// fonts would change the contrast readings of other tests.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  const short = 'Calculus midterm';
  const long = 'Essay on the causes and consequences of the French revolution';
  const oneWord = 'Pneumonoultramicroscopicsilicovolcanoconiosis';

  void textSettings(WidgetTester tester, double scale, bool bold) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    if (!bold) return;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(boldText: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  /// The words of the text in [finder] drawn on more than one line.
  List<String> splitWords(WidgetTester tester, Finder finder) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: finder, matching: find.byType(RichText)),
    );
    return [
      for (final word in RegExp(
        r'[^ ]+',
      ).allMatches(paragraph.text.toPlainText()))
        if ({
              for (final box in paragraph.getBoxesForSelection(
                TextSelection(baseOffset: word.start, extentOffset: word.end),
              ))
                box.top.round(),
            }.length >
            1)
          word[0]!,
    ];
  }

  final button = inBar(appButtons(AppButtonKind.text));

  /// The button under the text, not beside it.
  bool stacked(WidgetTester tester, String title) =>
      tester.getRect(button).top >= tester.getRect(barText(title)).bottom - 0.5;

  Future<void> openBar(
    WidgetTester tester, {
    required double width,
    required double height,
    required double scale,
    required String state,
    String title = short,
    bool bold = false,
  }) async {
    textSettings(tester, scale, bold);
    final h = todayHarness();
    final task = await seedEssay(tester, h, title: title);
    switch (state) {
      case 'active':
        await runningSession(tester, h, task);
      case 'paused':
        await pausedSession(tester, h, task);
      case 'parked':
        await parkedSession(tester, h, task);
    }
    // Opened large enough to navigate, then brought to the size under test.
    await pumpToday(tester, h, width: 430, height: 932, settle: true);
    await goToTab(tester, 'Tasks');
    resizeWindow(tester, Size(width, height));
    await tester.pumpAndSettle();
  }

  testWidgets('the button under the text ends in line with its margin', (
    tester,
  ) async {
    await openBar(tester, width: 430, height: 932, scale: 3.1, state: 'paused');
    expect(stacked(tester, short), isTrue);
    final label = tester.getRect(
      find.descendant(of: button, matching: find.byType(RichText)),
    );
    expect(tester.getRect(miniBar).right - label.right, closeTo(16, 1));
  }, variant: bothPlatforms);

  const sizes = [
    Size(280, 568),
    Size(320, 568),
    Size(375, 667),
    Size(430, 932),
    Size(568, 320),
  ];

  for (final size in sizes) {
    for (final scale in [1.0, 1.3, 2.0, 3.1]) {
      for (final (state, title, bold) in [
        ('paused', short, false),
        ('active', short, true),
        ('parked', long, false),
        ('paused', long, true),
        ('active', oneWord, false),
      ]) {
        testWidgets('bar ${size.width}x${size.height} at $scale, $state, '
            '${title.split(' ').first}${bold ? ', bold' : ''}', (tester) async {
          final semantics = tester.ensureSemantics();
          await openBar(
            tester,
            width: size.width,
            height: size.height,
            scale: scale,
            state: state,
            title: title,
            bold: bold,
          );
          expect(tester.takeException(), isNull);

          // A single endless word may break; every other word is whole.
          if (title != oneWord) {
            expect(splitWords(tester, barText(title)), isEmpty);
          }
          final bar = tester.getRect(miniBar);
          expect(
            bar.height,
            lessThanOrEqualTo(
              MiniSessionBar.maxHeightIn(tester.element(miniBar)) + 0.5,
            ),
          );
          expect(button, findsOneWidget);
          final target = tester.getRect(button);
          expect(target.height, greaterThanOrEqualTo(isIos ? 44 : 48));
          expect(bar.inflate(0.5).expandToInclude(target), bar.inflate(0.5));

          final running = state == 'active';
          expect(
            find.bySemanticsLabel(
              RegExp(
                '^${running ? 'Studying' : 'Paused'} ${RegExp.escape(title)}, '
                r'.*Open the study timer$',
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp(r'^(Pause|Resume)$')),
            findsOneWidget,
          );

          // Normal text on a phone: the button stays beside the text.
          if (scale <= 1.3 && size.width >= 375 && title == short) {
            expect(stacked(tester, title), isFalse);
          }

          showConfirmationSnackBar(
            tester.element(find.byType(AdaptiveShell)),
            'Task added.',
          );
          await tester.pumpAndSettle();
          expect(
            tester.getRect(find.byType(SnackBar)).bottom,
            lessThanOrEqualTo(tester.getRect(miniBar).top + 0.5),
          );
          expect(tester.takeException(), isNull);
          semantics.dispose();
        }, variant: bothPlatforms);
      }
    }
  }

  testWidgets('430x932 at 3.1: the button under one line of the task, a '
      'quarter of the window', (tester) async {
    await openBar(tester, width: 430, height: 932, scale: 3.1, state: 'paused');
    expect(stacked(tester, short), isTrue);
    expect(tester.widget<Text>(barText(short)).maxLines, 1);
    expect(tester.getSize(miniBar).height, lessThan(932 * 0.27));
    final scroll = tester.state<ScrollableState>(
      inBar(find.byType(Scrollable)),
    );
    expect(scroll.position.maxScrollExtent, 0, reason: 'nothing hidden');
  }, variant: bothPlatforms);

  testWidgets('pressing the button under the text keeps it working and '
      'focused', (tester) async {
    await openBar(tester, width: 280, height: 800, scale: 2.0, state: 'paused');
    expect(stacked(tester, short), isTrue);
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    final node = Focus.of(tester.element(barText('Resume')))..requestFocus();
    await tester.pumpAndSettle();

    // To a window where it goes beside the text, and back.
    resizeWindow(tester, const Size(590, 800));
    await tester.pumpAndSettle();
    expect(stacked(tester, short), isFalse);
    expect(node.hasPrimaryFocus, isTrue);
    resizeWindow(tester, const Size(280, 800));
    await tester.pumpAndSettle();
    expect(stacked(tester, short), isTrue);
    expect(node.hasPrimaryFocus, isTrue);

    await tapAndSettle(tester, barText('Resume'));
    expect(barText('Pause'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  Finder onDetail(String text) => find.descendant(
    of: find.byType(SessionDetailScreen),
    matching: find.text(text),
  );

  for (final width in [280.0, 320.0, 375.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0, 3.1]) {
      for (final bold in [false, true]) {
        testWidgets(
          'detail $width wide at $scale${bold ? ', bold' : ''}: Status',
          (tester) async {
            textSettings(tester, scale, bold);
            final h = todayHarness();
            final taskId = await seedEssay(tester, h);
            final session = await seed(
              tester,
              () => h.sessions.create(
                NewStudySession(
                  taskId: taskId,
                  plannedStart: h.instant('2026-10-13', 18),
                  plannedEnd: h.instant('2026-10-13', 19),
                ),
              ),
            );
            await pumpToday(tester, h, settle: true, width: 430);
            await pushRoute(
              tester,
              Routes.sessionDetail(Routes.today),
              params: {'id': session.id},
            );
            resizeWindow(tester, Size(width, 1600));
            await tester.pumpAndSettle();
            expect(splitWords(tester, onDetail('Status')), isEmpty);
            expect(splitWords(tester, onDetail('Planned')), isEmpty);
            if (scale <= 1.3) {
              expect(
                tester.getRect(onDetail('Planned')).left,
                greaterThan(tester.getRect(onDetail('Status')).right),
              );
            }
            expect(tester.takeException(), isNull);
          },
          variant: TargetPlatformVariant.only(TargetPlatform.iOS),
        );
      }
    }
  }

  /// A row alone in a [width] wide window, at text 2.0.
  Future<void> alone(WidgetTester tester, double width, GroupedRow row) async {
    textSettings(tester, 2.0, false);
    setWindowSize(tester, width, 800);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light, platform: TargetPlatform.iOS),
        home: Scaffold(body: Column(children: [row])),
      ),
    );
  }

  bool below(WidgetTester tester, String title, String value) =>
      tester.getRect(find.text(value)).top >=
      tester.getRect(find.text(title)).bottom - 0.5;

  /// The narrowest width, to the point, that keeps [value] beside the title.
  Future<double> narrowestBeside(
    WidgetTester tester,
    GroupedRow Function() build,
  ) async {
    for (var width = 150.0; width < 700; width++) {
      await alone(tester, width, build());
      if (!below(tester, 'Difficulty', 'Hard')) return width;
    }
    fail('never beside');
  }

  testWidgets('the leading icon and the chevron take room from the title', (
    tester,
  ) async {
    GroupedRow build({Icon? leading, bool chevron = false}) => GroupedRow(
      title: 'Difficulty',
      value: 'Hard',
      leading: leading,
      chevron: chevron,
    );
    final plain = await narrowestBeside(tester, build);
    for (final (leading, chevron, extra) in [
      // 24 for the icon and 12 after it; 8 before the chevron and 18.
      (const Icon(Icons.flag), false, 36.0),
      (const Icon(Icons.flag, size: 40), false, 52.0),
      (null, true, 26.0),
      (const Icon(Icons.flag), true, 62.0),
    ]) {
      GroupedRow with_() => build(leading: leading, chevron: chevron);
      final narrowest = await narrowestBeside(tester, with_);
      expect(narrowest - plain, closeTo(extra, 1), reason: '$extra');
      expect(splitWords(tester, find.text('Difficulty')), isEmpty);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a subtitle word moves the value down too', (tester) async {
    await alone(
      tester,
      320,
      const GroupedRow(title: 'Day', subtitle: 'Mathematics', value: 'Planned'),
    );
    expect(splitWords(tester, find.text('Mathematics')), isEmpty);
    expect(below(tester, 'Mathematics', 'Planned'), isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
