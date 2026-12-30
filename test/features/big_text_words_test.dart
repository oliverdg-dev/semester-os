import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/app_info.dart';
import 'package:semester_os/app/recovery_app.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/dev/dev_tools.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/adaptive_pickers.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/core/widgets/grouped_list.dart';
import 'package:semester_os/core/widgets/settings_list.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/reminders/presentation/reminders_screen.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/mini_session_bar.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';
import 'package:semester_os/features/settings/presentation/planning_defaults_screen.dart';
import 'package:semester_os/features/tasks/presentation/task_form_copy.dart';
import 'package:semester_os/features/tasks/presentation/widgets/deadline_fields.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/session_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Large text does not split a word where a layout exists that keeps it whole:
/// the mini session bar, the iOS grouped row, the switch row, the number field
/// row, the picker's Cancel and Done, and the settings row. In its own file: the real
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
  List<String> splitIn(RenderParagraph paragraph) {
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

  List<String> splitWords(WidgetTester tester, Finder finder) => splitIn(
    tester.renderObject<RenderParagraph>(
      find.descendant(of: finder, matching: find.byType(RichText)),
    ),
  );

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

  const widths = [320.0, 375.0, 430.0];
  const scales = [1.0, 2.0, 3.12];

  /// [home] alone in a light [width] wide window at [scale].
  Future<void> page(
    WidgetTester tester,
    Widget home, {
    required double width,
    required double scale,
    double height = 2400,
    bool bold = false,
  }) async {
    textSettings(tester, scale, bold);
    setWindowSize(tester, width, height);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light, platform: defaultTargetPlatform),
        home: Scaffold(body: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  double wordWidth(WidgetTester tester, String text) => tester
      .renderObject<RenderParagraph>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      )
      .getMinIntrinsicWidth(double.infinity);

  /// The first whole width at which [wraps] is false.
  Future<double> firstFitting(
    Future<void> Function(double width) show,
    bool Function() wraps, {
    double from = 150,
  }) async {
    for (var width = from; width < 800; width++) {
      await show(width);
      if (!wraps()) return width;
    }
    fail('never fits');
  }

  const switchLabels = [
    DeadlineCopy.endOfDay,
    TaskFormCopy.repeatLabel,
    ReminderCopy.toggle,
    ReminderCopy.taskNames,
  ];

  Finder switchFinder() => find.byType(isIos ? CupertinoSwitch : Switch);

  bool switchUnder(WidgetTester tester, String label) =>
      tester.getRect(switchFinder()).top >=
      tester.getRect(find.text(label)).bottom - 0.5;

  Widget switchForm(
    String label, {
    bool value = false,
    ValueChanged<bool>? on,
  }) => FormPage(
    children: [
      FormSection(
        children: [
          SwitchRow(label: label, value: value, onChanged: on ?? (_) {}),
        ],
      ),
    ],
  );

  for (final width in widths) {
    for (final scale in scales) {
      testWidgets('switch rows $width wide at $scale', (tester) async {
        for (final label in switchLabels) {
          final semantics = tester.ensureSemantics();
          final changes = <bool>[];
          await page(
            tester,
            switchForm(label, on: changes.add),
            width: width,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
          // Wider than the whole iOS row even on a line of its own: 256.
          final tooLong =
              isIos &&
              width == 320 &&
              scale == 3.12 &&
              label == ReminderCopy.taskNames;
          expect(
            splitWords(tester, find.text(label)),
            tooLong ? ['notifications'] : isEmpty,
          );
          if (scale == 1.0) expect(switchUnder(tester, label), isFalse);
          final window = Offset.zero & Size(width, 2400);
          final control = tester.getRect(switchFinder());
          expect(window.expandToInclude(control), window);
          expect(
            tester.getSemantics(find.bySemanticsLabel(label)),
            isSemantics(
              label: label,
              hasToggledState: true,
              isToggled: false,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
          await tester.tap(find.text(label));
          await tester.tap(switchFinder());
          await tester.pumpAndSettle();
          expect(changes, [true, true]);
          semantics.dispose();
        }
      }, variant: bothPlatforms);
    }
  }

  testWidgets('the switch goes under the label one dp short of its longest '
      'word', (tester) async {
    const label = ReminderCopy.taskNames;
    Future<void> show(double width) =>
        page(tester, switchForm(label), width: width, scale: 2.0);
    final fits = await firstFitting(show, () => switchUnder(tester, label));
    // Beside the word: the gap and the switch; around them the row's padding.
    final chrome = isIos ? 12 + 59 + 4 * 16 : 16 + 60 + 2 * 16;
    expect(fits, (wordWidth(tester, label) + chrome).ceilToDouble());
    await show(fits);
    expect(splitWords(tester, find.text(label)), isEmpty);
    await show(fits - 1);
    expect(switchUnder(tester, label), isTrue);
    expect(splitWords(tester, find.text(label)), isEmpty);
  }, variant: bothPlatforms);

  testWidgets('the switch row keeps keyboard focus when the switch moves', (
    tester,
  ) async {
    const label = ReminderCopy.taskNames;
    final changes = <bool>[];
    await page(
      tester,
      switchForm(label, on: changes.add),
      width: 700,
      scale: 2.0,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final node = FocusManager.instance.primaryFocus!;
    expect(switchUnder(tester, label), isFalse);

    // One focus stop for the whole row: the next Tab comes back to it.
    Future<void> expectOnlyStop() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, same(node));
    }

    await expectOnlyStop();

    for (final width in [280.0, 700.0]) {
      resizeWindow(tester, Size(width, 2400));
      await tester.pumpAndSettle();
      expect(switchUnder(tester, label), width == 280);
      expect(FocusManager.instance.primaryFocus, same(node));
      await expectOnlyStop();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(changes, [true]);
  }, variant: bothPlatforms);

  // Every label of an inline number field in the app, with its unit.
  final numberFields = [
    (TaskFormCopy.estimateLabel, TaskFormCopy.minutesUnit),
    (TaskFormCopy.gradeWeightLabel, TaskFormCopy.percentUnit),
    (PlanningDefaultsCopy.diffPctLabel, PlanningDefaultsCopy.percentUnit),
    (PlanningDefaultsCopy.diffMinutesLabel, PlanningDefaultsCopy.minutesUnit),
    (SessionCopy.minutesLabel, SessionCopy.minutesUnit),
    for (final type in TaskType.values)
      (
        PlanningDefaultsCopy.estimateLabel(type),
        PlanningDefaultsCopy.minutesUnit,
      ),
  ];

  for (final width in widths) {
    for (final scale in scales) {
      testWidgets('number fields $width wide at $scale', (tester) async {
        final controller = TextEditingController(text: '1440');
        addTearDown(controller.dispose);
        for (final (label, unit) in numberFields) {
          await page(
            tester,
            FormPage(
              children: [
                FormSection(
                  children: [
                    AdaptiveTextField(
                      label: label,
                      unit: unit,
                      inline: true,
                      controller: controller,
                    ),
                  ],
                ),
              ],
            ),
            width: width,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
          // The row is as wide as it gets: the label is on its own line, and
          // this word is wider than that line.
          final tooLong =
              width == 320 && scale == 3.12 && label == 'Assignment';
          if (tooLong) {
            expect(wordWidth(tester, label), greaterThan(width - 4 * 16));
          }
          expect(
            splitWords(tester, find.text(label)),
            tooLong ? [label] : isEmpty,
            reason: label,
          );
          expect(find.text(unit), findsOneWidget);
          expect(find.text('1440'), findsOneWidget);
        }
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }
  }

  Finder barButton(String label) => find.widgetWithText(CupertinoButton, label);

  /// The wheel popup of [pick], and what it resolved to.
  Future<List<Object?>> openPicker(
    WidgetTester tester,
    Future<Object?> Function(BuildContext) pick, {
    required double width,
    required double scale,
    double height = 932,
    bool bold = false,
  }) async {
    final results = <Object?>[];
    // A new app: the popup of the width before is gone.
    await tester.pumpWidget(const SizedBox());
    await page(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(await pick(context)),
          child: const Text('Go'),
        ),
      ),
      width: width,
      scale: scale,
      height: height,
      bold: bold,
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    return results;
  }

  Future<Object?> date(BuildContext context) =>
      pickCivilDate(context, initial: CivilDate(2026, 10, 12));
  Future<Object?> time(BuildContext context) =>
      pickMinuteOfDay(context, initial: 600);

  Widget settings(SettingsTile tile) => SettingsColumn(
    children: [
      SettingsSection(tiles: [tile]),
    ],
  );

  Rect wheel(WidgetTester tester) =>
      tester.getRect(find.byType(CupertinoDatePicker));

  for (final size in const [Size(320, 568), Size(375, 667), Size(430, 932)]) {
    for (final (scale, bold) in [
      for (final scale in scales) ...[(scale, false), (scale, true)],
    ]) {
      testWidgets('picker buttons ${size.width}x${size.height} at $scale'
          '${bold ? ', bold' : ''}', (tester) async {
        for (final pick in [date, time]) {
          final results = await openPicker(
            tester,
            pick,
            width: size.width,
            height: size.height,
            scale: scale,
            bold: bold,
          );
          expect(tester.takeException(), isNull);
          for (final label in ['Cancel', 'Done']) {
            expect(splitWords(tester, find.text(label)), isEmpty);
            final target = tester.getRect(barButton(label));
            expect(target.height, greaterThanOrEqualTo(44));
            expect(target.width, greaterThanOrEqualTo(44));
            final window = Offset.zero & size;
            expect(window.expandToInclude(target), window);
          }
          // One row, as a bar: at the two edges, level with each other.
          final cancel = tester.getRect(barButton('Cancel'));
          final done = tester.getRect(barButton('Done'));
          expect(done.top, cancel.top);
          expect(cancel.left, 0);
          expect(done.right, size.width);
          // Under 2.0 and more the popup's 300 is still mostly wheel: the
          // toolbar is as tall as a navigation bar's text makes it, no more.
          expect(cancel.height, lessThanOrEqualTo(64));
          expect(wheel(tester).height, greaterThanOrEqualTo(300 - 64));
          await tester.tap(find.text('Done'));
          await tester.pumpAndSettle();
          expect(results.single, isNotNull);
        }
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }
  }

  testWidgets('the toolbar stops growing where a navigation bar does', (
    tester,
  ) async {
    Future<double> drawn(double scale) async {
      await openPicker(tester, date, width: 430, scale: scale);
      return tester.getSize(find.text('Cancel')).height;
    }

    final normal = await drawn(1.0);
    expect(await drawn(1.2), greaterThan(normal));
    expect(await drawn(3.12), closeTo(await drawn(1.235), 0.01));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  Finder chips() => find.byType(DateChips);

  Widget dateChips({ValueChanged<CivilDate>? onChoose}) => FormPage(
    children: [
      FormSection(
        children: [
          DateChips(
            today: CivilDate(2026, 10, 12),
            selected: CivilDate(2026, 10, 12),
            onChoose: onChoose ?? (_) {},
          ),
        ],
      ),
    ],
  );

  bool chipsStacked(WidgetTester tester) =>
      tester.getRect(find.text(DeadlineCopy.tomorrow)).top >=
      tester.getRect(find.text(DeadlineCopy.today)).bottom - 0.5;

  for (final width in widths) {
    for (final scale in scales) {
      testWidgets('date chips $width wide at $scale', (tester) async {
        final chosen = <CivilDate>[];
        await page(
          tester,
          dateChips(onChoose: chosen.add),
          width: width,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        for (final label in [DeadlineCopy.today, DeadlineCopy.tomorrow]) {
          expect(splitWords(tester, find.text(label)), isEmpty);
          await tester.tap(
            find.widgetWithText(isIos ? CupertinoButton : ChoiceChip, label),
          );
        }
        expect(chosen, [CivilDate(2026, 10, 12), CivilDate(2026, 10, 13)]);
        expect(tester.getSize(chips()).width, lessThanOrEqualTo(width));
        if (scale == 1.0) expect(chipsStacked(tester), isFalse);
      }, variant: bothPlatforms);
    }
  }

  testWidgets('the date chips stack, full width, one dp short of half for '
      'each', (tester) async {
    Future<void> show(double width) =>
        page(tester, dateChips(), width: width, scale: 2.0);
    final fits = await firstFitting(show, () => chipsStacked(tester));
    // Two halves, the gap, the row's padding and the group's gutters.
    expect(
      fits,
      (2 * wordWidth(tester, DeadlineCopy.tomorrow) + 8 + 4 * 16)
          .ceilToDouble(),
    );
    await show(fits - 1);
    expect(splitWords(tester, find.text(DeadlineCopy.tomorrow)), isEmpty);
    for (final label in [DeadlineCopy.today, DeadlineCopy.tomorrow]) {
      expect(
        tester.getSize(find.widgetWithText(CupertinoButton, label)).width,
        fits - 1 - 4 * 16,
      );
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  // A row alone: 16 of padding each side; the icon takes 24 and 12, the
  // chevron 8 and 18.
  testWidgets('the icon, then the chevron, make way for a word', (
    tester,
  ) async {
    const title = 'Reminders';
    final row = GroupedRow(
      title: title,
      leading: const Icon(CupertinoIcons.bell),
      chevron: true,
      onTap: () {},
    );
    bool has(IconData icon) => find.byIcon(icon).evaluate().isNotEmpty;
    await alone(tester, 700, row);
    final word = wordWidth(tester, title);
    Future<void> check(
      double width, {
      required bool icon,
      bool arrow = true,
    }) async {
      await alone(tester, width.floorToDouble(), row);
      expect(has(CupertinoIcons.bell), icon, reason: '$width');
      expect(has(CupertinoIcons.chevron_forward), arrow, reason: '$width');
    }

    final semantics = tester.ensureSemantics();
    final withBoth = (word + 32 + 36 + 26).ceilToDouble();
    final withArrow = (word + 32 + 26).ceilToDouble();
    final bare = (word + 32).ceilToDouble();
    await check(withBoth, icon: true);
    await check(withBoth - 1, icon: false);
    await check(withArrow, icon: false);
    await check(withArrow - 1, icon: false, arrow: false);
    expect(splitWords(tester, find.text(title)), isEmpty);
    expect(
      tester.getSemantics(find.bySemanticsLabel(title)),
      isSemantics(label: title, isButton: true, hasTapAction: true),
    );
    expect(tester.getSize(find.byType(GroupedRow)).height, greaterThan(44));
    await check(bare, icon: false, arrow: false);
    // Wider than the whole row: the chevron would not help, so it stays.
    await check(bare - 1, icon: false);
    semantics.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a value goes under first, then the chevron goes', (
    tester,
  ) async {
    const row = GroupedRow(title: 'Type', value: 'Assignment', chevron: true);
    await alone(tester, 700, row);
    final word = wordWidth(tester, 'Assignment');
    await alone(tester, (word + 32 + 26).ceilToDouble(), row);
    expect(below(tester, 'Type', 'Assignment'), isTrue);
    expect(find.byIcon(CupertinoIcons.chevron_forward), findsOneWidget);
    await alone(tester, (word + 32 + 26).ceilToDouble() - 1, row);
    expect(find.byIcon(CupertinoIcons.chevron_forward), findsNothing);
    expect(splitWords(tester, find.text('Assignment')), isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the Android settings icon makes way one dp short', (
    tester,
  ) async {
    const tile = SettingsTile(title: 'Reminders', icon: Icons.notifications);
    Future<void> show(double width) =>
        page(tester, settings(tile), width: width, scale: 2.0);
    await show(700);
    // The gutters, the icon and the gap after it.
    final fits = (wordWidth(tester, tile.title) + 2 * 16 + 24 + 16)
        .ceilToDouble();
    await show(fits);
    expect(find.byIcon(Icons.notifications), findsOneWidget);
    await show(fits - 1);
    expect(find.byIcon(Icons.notifications), findsNothing);
    expect(splitWords(tester, find.text(tile.title)), isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  // The settings rows that show a value.
  const tiles = [
    SettingsTile(title: 'Version', value: AppInfo.version),
    SettingsTile(title: 'Data format', value: '${AppInfo.schemaVersion}'),
    SettingsTile(title: 'Last error', value: 'None'),
  ];

  bool valueUnder(WidgetTester tester, SettingsTile tile) =>
      tester.getRect(find.text(tile.value!)).top >=
      tester.getRect(find.text(tile.title)).bottom - 0.5;

  for (final width in widths) {
    for (final scale in scales) {
      testWidgets('settings values $width wide at $scale', (tester) async {
        for (final tile in tiles) {
          final semantics = tester.ensureSemantics();
          await page(tester, settings(tile), width: width, scale: scale);
          expect(tester.takeException(), isNull);
          expect(splitWords(tester, find.text(tile.title)), isEmpty);
          expect(splitWords(tester, find.text(tile.value!)), isEmpty);
          if (scale == 1.0) expect(valueUnder(tester, tile), isFalse);
          // One announcement, the name before the value.
          expect(
            find.bySemanticsLabel(
              RegExp(
                '^${RegExp.escape(tile.title)}[,\n ]+'
                '${RegExp.escape(tile.value!)}\$',
              ),
            ),
            findsOneWidget,
          );
          semantics.dispose();
        }
      }, variant: bothPlatforms);
    }
  }

  testWidgets('a value under the title keeps the subtitle too', (tester) async {
    const tile = SettingsTile(
      title: 'Version',
      subtitle: 'Installed release',
      value: AppInfo.version,
    );
    await page(tester, settings(tile), width: 320, scale: 3.12);
    expect(tester.takeException(), isNull);
    expect(valueUnder(tester, tile), isTrue);
    for (final text in [tile.title, tile.subtitle!, tile.value!]) {
      expect(find.text(text), findsOneWidget);
      expect(splitWords(tester, find.text(text)), isEmpty);
    }
  }, variant: bothPlatforms);

  /// The words split in any row of every settings section on screen.
  List<String> splitRows(WidgetTester tester) {
    final rows = find.descendant(
      of: find.byType(SettingsSection),
      matching: find.byType(isIos ? GroupedRow : ListTile),
    );
    expect(rows, findsWidgets);
    return [
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.descendant(of: rows, matching: find.byType(RichText)),
      ))
        ...splitIn(paragraph),
    ];
  }

  for (final width in widths) {
    for (final scale in scales) {
      testWidgets('every settings row of the app $width wide at $scale', (
        tester,
      ) async {
        final split = <String, List<String>>{};
        Future<void> read(String screen) async {
          textSettings(tester, scale, false);
          // Tall enough that the lists build every row.
          resizeWindow(tester, Size(width, 9000));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: screen);
          final words = splitRows(tester);
          if (words.isNotEmpty) split[screen] = words;
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          resizeWindow(tester, const Size(430, 9000));
          await tester.pumpAndSettle();
        }

        final log = await pumpApp(
          tester,
          width: 430,
          height: 9000,
          overrides: [
            // A host, so the Developer rows are live and have their chevron.
            devHostProvider.overrideWithValue(
              DevHost(
                clock: DevClock.off,
                notice: null,
                setClock: (_, _) {},
                startOver: ({required reset, required seed}) async {},
              ),
            ),
          ],
        );
        // The longest a diagnostics row gets: a code and a type name.
        log.record(const DatabaseRecoveryFailure(), StackTrace.empty);
        for (final (screen, route) in [
          ('settings', Routes.settings),
          ('about', Routes.about),
          ('backup', Routes.backup),
          ('developer', Routes.developer),
        ]) {
          await pushRoute(tester, route(Routes.today));
          await read(screen);
          GoRouter.of(tester.element(find.byType(SettingsSection).first)).pop();
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          RecoveryApp(
            failure: const DatabaseUpgradeFailure(),
            backupTime: testNow,
            onRestore: () async {},
            onStartFresh: () async {},
            onRetry: () async {},
          ),
        );
        await tester.pumpAndSettle();
        await read('recovery');

        // What is left is each one word wider than its whole row.
        expect(split, {
          if (width == 320 && scale == 3.12 && isIos) ...{
            // 'Reminders' is 257 in a row of 256, 'diagnostics' 270.
            'settings': ['Reminders', 'diagnostics'],
            'about': ['(DatabaseRecoveryFailure)', 'diagnostics'],
          } else if (width == 320 && scale == 3.12)
            'about': ['SEM-DB-005', '(DatabaseRecoveryFailure)']
          else if (scale > 1 && !(width == 430 && scale == 2.0))
            'about': ['(DatabaseRecoveryFailure)'],
        });
      }, variant: bothPlatforms);
    }
  }

  testWidgets('a long value under the title sends the Android icon away', (
    tester,
  ) async {
    // The value's word is the long one, not the title's.
    const tile = SettingsTile(
      title: 'Last',
      value: 'Unavailable',
      icon: Icons.info_outline,
    );
    Future<void> show(double width) =>
        page(tester, settings(tile), width: width, scale: 2.0);
    await show(700);
    // The gutters, the icon and the gap after it.
    final fits = (wordWidth(tester, tile.value!) + 2 * 16 + 24 + 16)
        .ceilToDouble();
    await show(fits);
    expect(valueUnder(tester, tile), isTrue);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
    await show(fits - 1);
    expect(valueUnder(tester, tile), isTrue);
    expect(find.byIcon(Icons.info_outline), findsNothing);
    expect(splitWords(tester, find.text(tile.value!)), isEmpty);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the settings value goes under the title one dp short', (
    tester,
  ) async {
    for (final (icon, extra) in [(null, 0), (Icons.info_outline, 24 + 16)]) {
      final tile = SettingsTile(
        title: 'Version',
        value: AppInfo.version,
        icon: icon,
      );
      Future<void> show(double width) =>
          page(tester, settings(tile), width: width, scale: 2.0);
      final fits = await firstFitting(show, () => valueUnder(tester, tile));
      // The gap, the gutters and the icon's room.
      expect(
        fits,
        closeTo(
          wordWidth(tester, tile.title) +
              tester.getSize(find.text(tile.value!)).width +
              16 +
              2 * 16 +
              extra,
          1,
        ),
      );
      expect(splitWords(tester, find.text(tile.title)), isEmpty);
      await show(fits - 1);
      expect(valueUnder(tester, tile), isTrue);
      expect(splitWords(tester, find.text(tile.title)), isEmpty);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
