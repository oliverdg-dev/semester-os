import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/widgets/error_state.dart';
import 'package:semester_os/core/widgets/subject_swatch.dart';
import 'package:semester_os/features/dashboard/presentation/widgets/today_sessions.dart';
import 'package:semester_os/features/insights/presentation/widgets/insight_parts.dart';
import 'package:semester_os/features/planner/presentation/plan_agenda.dart';
import 'package:semester_os/features/planner/presentation/plan_grid.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_sheets.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../support/load_fonts.dart';
import '../support/onboarding_ui.dart';
import '../support/plan_harness.dart';
import '../support/plan_layout_ui.dart';
import '../support/plan_ui.dart';
import '../support/pump_app.dart';
import '../support/state_support.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// The design polish batch of the native audit (Phase 6).
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  void textScale(WidgetTester tester, double scale) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  /// [child] alone, on the app's theme.
  Future<void> show(
    WidgetTester tester,
    Widget child, {
    double width = 400,
    double height = 900,
    Brightness brightness = Brightness.light,
  }) async {
    setWindowSize(tester, width, height);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildTheme(brightness, platform: defaultTargetPlatform),
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('1: subject swatch in session rows', () {
    for (final width in [360.0, 700.0]) {
      testWidgets('agenda rows at $width', (tester) async {
        // Large text shows the agenda at every width.
        textScale(tester, width < 600 ? 1.0 : 1.3);
        final h = layoutHarness();
        await tester.runAsync(() async {
          await h.addDailyWindow(16 * 60, 20 * 60);
          final s = await h.subjects.create(
            const SubjectInput(
              name: 'Comparative Constitutional Law and Legal Theory',
              colorIndex: 3,
            ),
          );
          final named = await h.addTask('Essay', subjectId: s.id);
          final bare = await h.addTask('Reading');
          await h.addSession(named.id, '2026-10-12', 16, 0);
          await h.addSession(bare.id, '2026-10-12', 18, 0);
        });
        await pumpPlan(tester, h, width: width, height: 1600);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        final rows = find.byType(PlanSessionRow);
        expect(rows, findsNWidgets(2));
        Finder inRow(int i, Finder f) =>
            find.descendant(of: rows.at(i), matching: f);
        expect(
          tester
              .widget<SubjectSwatch>(inRow(0, find.byType(SubjectSwatch)))
              .colorIndex,
          3,
        );
        expect(inRow(1, find.byType(SubjectSwatch)), findsNothing);
        // The time line holds the time alone; the status is as quiet as it.
        expect(inRow(0, find.textContaining('Comparative')), findsOneWidget);
        expect(
          tester
              .widget<Text>(inRow(0, find.textContaining('16:00')))
              .data!
              .contains('Comparative'),
          isFalse,
        );
        final theme = Theme.of(tester.element(rows.first));
        expect(
          tester.widget<Text>(inRow(0, find.text('Planned'))).style!.fontSize,
          theme.textTheme.bodySmall!.fontSize,
        );
        expect(
          find.bySemanticsLabel(
            RegExp('^Essay, .*Comparative Constitutional Law'),
          ),
          findsWidgets,
        );
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }

    testWidgets('proposal review rows', (tester) async {
      final h = layoutHarness();
      await tester.runAsync(() async {
        await h.addDailyWindow(16 * 60, 20 * 60);
        final s = await h.subjects.create(
          const SubjectInput(name: 'Biology', colorIndex: 5),
        );
        await h.addTask('Essay', subjectId: s.id, date: '2026-10-16');
        await h.addTask('Reading', date: '2026-10-16');
      });
      await pumpPlan(tester, h, height: 2400);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await tester.tap(find.text('Generate plan'));
      await tester.pumpAndSettle();
      final names = find.text('Biology');
      expect(names, findsWidgets);
      final swatches = find.byType(SubjectSwatch);
      expect(swatches.evaluate().length, names.evaluate().length);
      expect(tester.widget<SubjectSwatch>(swatches.first).colorIndex, 5);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  });

  group('2: Complete and Skip sheets', () {
    const long = 'Draft the comparative essay on constitutional courts';
    for (final (title, open) in [
      (SessionCopy.completeTitle, true),
      (SessionCopy.skipTitle, false),
    ]) {
      for (final (width, height, scale) in [
        (320.0, 568.0, 1.0),
        (320.0, 568.0, 3.0),
        (1024.0, 768.0, 1.0),
      ]) {
        testWidgets('"$title" at $width, $scale', (tester) async {
          textScale(tester, scale);
          final handle = tester.ensureSemantics();
          await show(
            tester,
            Builder(
              builder: (context) => TextButton(
                onPressed: () => open
                    ? showCompleteSheet(
                        context,
                        taskTitle: long,
                        prefillMinutes: 30,
                        onSave: (_) async {},
                      )
                    : showSkipSheet(
                        context,
                        taskTitle: long,
                        studiedPrefill: 0,
                        onSave: (_) async {},
                      ),
                child: const Text('open'),
              ),
            ),
            width: width,
            height: height,
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(find.text(title), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(CupertinoNavigationBar),
              matching: find.text(title),
            ),
            findsNothing,
          );
          final node = tester.getSemantics(find.text(title));
          expect(node.flagsCollection.isHeader, isTrue);
          if (isIos) {
            expect(node.flagsCollection.namesRoute, isTrue);
            final bar = tester.getRect(find.byType(CupertinoNavigationBar));
            expect(
              tester.getRect(find.text(title)).top,
              greaterThanOrEqualTo(bar.bottom + Space.lg),
            );
            expect(
              find.descendant(
                of: find.byType(CupertinoNavigationBar),
                matching: find.text(SessionCopy.cancel),
              ),
              findsOneWidget,
            );
          }
          expect(
            tester.getRect(find.text(long)).top,
            greaterThan(tester.getRect(find.text(title)).bottom - 0.5),
          );
          expect(tester.takeException(), isNull);
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }
  });

  group('4: the shortfall line', () {
    for (final brightness in Brightness.values) {
      testWidgets('neutral words, indigo icon, ${brightness.name}', (
        tester,
      ) async {
        await show(tester, const CapacityLine(90), brightness: brightness);
        final context = tester.element(find.byType(CapacityLine));
        expect(
          tester.widget<Icon>(find.byType(Icon)).color,
          context.semantic.capacity,
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byType(CapacityLine),
            matching: find.byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText().length > 5,
            ),
          ),
        );
        expect(
          paragraph.text.style!.color,
          Theme.of(context).colorScheme.onSurface,
        );
      }, variant: bothPlatforms);
    }
  });

  group('5: ErrorState', () {
    /// The error's title sits on the gutter once, not twice.
    void expectOnGutter(WidgetTester tester, double width) {
      final error = find.byType(ErrorState);
      expect(error, findsOneWidget);
      final title = find
          .descendant(of: error, matching: find.byType(Text))
          .first;
      final gutter = isIos || width < 600 ? Space.gutterCompact : Space.xl;
      final pane = tester.getRect(find.byType(CustomScrollView).first).left;
      expect(tester.getTopLeft(title).dx, closeTo(pane + gutter, 1.5));
    }

    for (final width in [360.0, 700.0]) {
      testWidgets('on the Subjects segment it keeps the margin, $width', (
        tester,
      ) async {
        final h = PlanHarness(now: '2026-10-12 01:00');
        await pumpApp(
          tester,
          width: width,
          height: 900,
          database: h.db,
          clock: h.clock,
          overrides: [...planOverrides(h), flakySubjects(Flaky())],
        );
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        await goToTab(tester, 'Tasks');
        await tester.tap(find.text('Subjects'));
        await tester.pumpAndSettle();
        expectOnGutter(tester, width);
      }, variant: bothPlatforms);

      testWidgets('a failed plan generation keeps the margin, $width', (
        tester,
      ) async {
        final h = layoutHarness();
        await seedStudent(tester, h);
        await pumpPlan(
          tester,
          h,
          width: width,
          runner: (_) async => throw StateError('no plan'),
        );
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        await tester.tap(find.text('Generate plan'));
        await tester.pumpAndSettle();
        expectOnGutter(tester, width);
      }, variant: bothPlatforms);
    }

    testWidgets('a drag scrolls to the actions on a short window', (
      tester,
    ) async {
      textScale(tester, 3.0);
      await show(
        tester,
        ErrorState(
          error: const UnexpectedFailure(),
          onRetry: () {},
          goToToday: true,
        ),
        width: 320,
        height: 320,
      );
      final last = find.text('Go to Today');
      expect(last.hitTestable(), findsNothing, reason: 'starts below');
      await tester.drag(find.byType(ErrorState), const Offset(0, -1000));
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
    }, variant: bothPlatforms);

    for (final (width, height, scale) in [
      (320.0, 480.0, 3.0),
      (400.0, 900.0, 1.0),
      (1024.0, 768.0, 1.0),
    ]) {
      testWidgets('top-start on the gutter, a heading, $width at $scale', (
        tester,
      ) async {
        textScale(tester, scale);
        final handle = tester.ensureSemantics();
        await show(
          tester,
          ErrorState(
            error: const UnexpectedFailure(),
            onRetry: () {},
            goToToday: true,
          ),
          width: width,
          height: height,
        );
        final gutter = isIos || width < 600 ? Space.gutterCompact : Space.xl;
        final title = find.text(const UnexpectedFailure().userMessage);
        expect(tester.getTopLeft(title).dx, gutter);
        expect(tester.getTopLeft(find.byType(Icon).first).dy, Space.lg);
        expect(tester.getSemantics(title).flagsCollection.isHeader, isTrue);
        // Every action can be reached, and nothing overflows.
        await tester.ensureVisible(find.text('Go to Today'));
        expect(tester.takeException(), isNull);
        handle.dispose();
      }, variant: bothPlatforms);
    }

    for (final width in [360.0, 1024.0]) {
      for (final tab in ['Today', 'Tasks', 'Plan', 'Insights']) {
        testWidgets('on $tab at $width it keeps the page\'s own margin', (
          tester,
        ) async {
          final h = PlanHarness(now: '2026-10-12 01:00');
          await tester.runAsync(() => h.addTask('Essay'));
          await pumpApp(
            tester,
            width: width,
            height: 900,
            database: h.db,
            clock: h.clock,
            overrides: [...planOverrides(h), flakyTasks(Flaky())],
          );
          addTearDown(() => tester.pumpWidget(const SizedBox()));
          if (tab != 'Today') await goToTab(tester, tab);
          final error = find.byType(ErrorState);
          expect(error, findsOneWidget);
          final title = find.descendant(
            of: error,
            matching: find.text(const UnexpectedFailure().userMessage),
          );
          final gutter = isIos || width < 600 ? Space.gutterCompact : Space.xl;
          // The content pane starts beside the rail or drawer.
          final pane = tester.getRect(find.byType(CustomScrollView).first).left;
          expect(tester.getTopLeft(title).dx, closeTo(pane + gutter, 1.5));
          expect(tester.takeException(), isNull);
        }, variant: bothPlatforms);
      }
    }
  });

  group('6: grid block times', () {
    for (final (width, scale) in [(700.0, 1.0), (700.0, 1.29), (1024.0, 1.0)]) {
      testWidgets('are the title\'s size and whole, $width at $scale', (
        tester,
      ) async {
        textScale(tester, scale);
        final h = layoutHarness();
        await seedWeek(tester, h);
        await pumpPlan(tester, h, width: width, height: 2400);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        final grid = find.byType(PlanTimeGrid);
        final times = find.descendant(
          of: grid,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.style?.fontFeatures != null &&
                RegExp(r'^\d\d:\d\d').hasMatch(w.data ?? '') &&
                (w.data!.contains('⁠') || w.data!.length == 5),
          ),
        );
        final fitted = find.descendant(
          of: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_Block',
          ),
          matching: find.byType(FittedBox),
        );
        expect(fitted, findsWidgets);
        for (var i = 0; i < fitted.evaluate().length; i++) {
          final block = find.ancestor(
            of: fitted.at(i),
            matching: find.byType(Column),
          );
          final column = tester.widget<Column>(block.first);
          final title = column.children.whereType<Text>().first;
          final time = tester.widget<Text>(
            find.descendant(of: fitted.at(i), matching: find.byType(Text)),
          );
          expect(time.style!.fontSize, title.style!.fontSize);
          expect(time.style!.height, title.style!.height);
          expect(
            time.style!.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: fitted.at(i), matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
          expect(
            paragraph.size.width + 0.5,
            greaterThanOrEqualTo(
              paragraph.getMaxIntrinsicWidth(double.infinity),
            ),
            reason: '${time.data} is cut',
          );
        }
        expect(times, findsWidgets);
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }
  });

  group('7: Android quick add actions', () {
    for (final width in [320.0, 360.0, 375.0, 411.0]) {
      for (final scale in [1.0, 1.3, 2.0, 3.0]) {
        testWidgets('$width at $scale with the keyboard open', (tester) async {
          textScale(tester, scale);
          await pumpApp(tester, width: width, height: 780);
          addTearDown(() => tester.pumpWidget(const SizedBox()));
          await openQuickAdd(tester);
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await tester.pumpAndSettle();

          Rect of(String label) => tester.getRect(
            find.ancestor(
              of: find.text(label),
              matching: find.bySubtype<ButtonStyleButton>(),
            ),
          );
          await tester.ensureVisible(find.text('More options'));
          await tester.pumpAndSettle();
          final more = of('More options');
          final type = tester.getRect(find.text('Type'));
          // Its own row under Type, at the start edge of the form.
          expect(more.top, greaterThan(type.bottom));
          expect(more.left, Space.lg);
          final cancel = of('Cancel');
          final another = of('Save and add another');
          final save = of('Save');
          expect(more.bottom, lessThanOrEqualTo(cancel.top + 0.5));
          // Reading order: Cancel, then "Save and add another", then Save.
          expect(another.top, greaterThanOrEqualTo(cancel.top - 0.5));
          expect(save.top, greaterThanOrEqualTo(another.top - 0.5));
          if (scale == 1.0 && width >= 360) {
            expect(another.center.dy, cancel.center.dy, reason: 'one row');
            expect(save.center.dy, cancel.center.dy, reason: 'one row');
          }
          expect(tester.takeException(), isNull);
        }, variant: TargetPlatformVariant.only(TargetPlatform.android));
      }
    }

    testWidgets('Tab goes Type, More options, Cancel, add another, Save', (
      tester,
    ) async {
      await pumpApp(tester, width: 375, height: 900);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await openQuickAdd(tester);
      await tester.enterText(find.byType(TextField).first, 'Essay');
      final order = <String>[];
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final context = FocusManager.instance.primaryFocus?.context;
        if (context == null) continue;
        String? label;
        void visit(Element e) {
          final w = e.widget;
          if (w is Text) label ??= w.data;
          e.visitChildren(visit);
        }

        (context as Element).visitChildren(visit);
        if (label != null) order.add(label!);
      }
      const actions = [
        'More options',
        'Cancel',
        'Save and add another',
        'Save',
      ];
      final start = order.indexOf('More options');
      expect(start, isNonNegative, reason: '$order');
      expect(order.sublist(start, start + 4), actions, reason: '$order');
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('8: the large title bar', () {
    /// The bottom border the bar paints now.
    double hairline(WidgetTester tester) {
      var alpha = 0.0;
      final boxes = find.descendant(
        of: find.byType(CupertinoSliverNavigationBar),
        matching: find.byType(DecoratedBox),
      );
      for (final box in tester.widgetList<DecoratedBox>(boxes)) {
        final decoration = box.decoration;
        if (decoration is BoxDecoration && decoration.border is Border) {
          final side = (decoration.border! as Border).bottom;
          if (side.color.a > alpha) alpha = side.color.a;
        }
      }
      return alpha;
    }

    for (final brightness in Brightness.values) {
      testWidgets('has no line at rest and one once scrolled under, '
          '${brightness.name}', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final db = await testDatabase(tester, seed: true);
        await pumpApp(tester, width: 390, height: 500, database: db);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        await goToTab(tester, 'Tasks');
        expect(hairline(tester), 0);
        final scroll = find.byType(CustomScrollView).hitTestable();
        await tester.drag(scroll, const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(hairline(tester), greaterThan(0));
        ScrollableState state() => tester.state<ScrollableState>(
          find.descendant(of: scroll, matching: find.byType(Scrollable)).first,
        );
        final offset = state().position.pixels;
        await goToTab(tester, 'Plan');
        await goToTab(tester, 'Tasks');
        expect(state().position.pixels, offset);
        await tester.drag(scroll, const Offset(0, 900));
        await tester.pumpAndSettle();
        expect(hairline(tester), 0);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }

    testWidgets('Android has no large title bar', (tester) async {
      await pumpApp(tester);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      expect(find.byType(CupertinoSliverNavigationBar), findsNothing);
    });
  });

  group('9: Next deadlines rows open something', () {
    for (final (width, scale) in [(320.0, 1.0), (360.0, 3.0), (1024.0, 1.0)]) {
      testWidgets('with a chevron, $width at $scale', (tester) async {
        textScale(tester, scale);
        final h = todayHarness();
        await seedEssay(
          tester,
          h,
          title: 'Draft the comparative essay on constitutional courts',
        );
        await pumpToday(tester, h, width: width, height: 2400, settle: true);
        final title = find.textContaining('comparative essay').last;
        final row = find.ancestor(of: title, matching: find.byType(InkWell));
        final chevron = find.descendant(
          of: row.first,
          matching: find.byIcon(
            isIos ? CupertinoIcons.chevron_forward : Icons.chevron_right,
          ),
        );
        expect(chevron, findsOneWidget);
        expect(
          tester.getRect(chevron).right,
          closeTo(tester.getRect(row.first).right, 0.5),
        );
        expect(tester.takeException(), isNull);
        await tester.tap(chevron);
        await tester.pumpAndSettle();
        expect(find.text('Edit task'), findsOneWidget);
      }, variant: bothPlatforms);
    }
  });

  group('9: the chevron is not spoken', () {
    testWidgets('a row says its task, subject and deadline only', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final h = todayHarness();
      await seedEssay(tester, h);
      await pumpToday(tester, h, height: 2400, settle: true);
      final row = find.ancestor(
        of: find.byIcon(
          isIos ? CupertinoIcons.chevron_forward : Icons.chevron_right,
        ),
        matching: find.byType(InkWell),
      );
      expect(
        tester.getSemantics(row).label,
        'Essay\nBiology\nDue Fri 16 Oct, end of day',
      );
      handle.dispose();
    }, variant: bothPlatforms);
  });

  group('10: onboarding buttons', () {
    for (final width in [360.0, 700.0, 1024.0]) {
      testWidgets('never wider than the timer panel, $width', (tester) async {
        final h = PlanHarness();
        await pumpOnboarding(tester, h, width: width);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        final button = tester.getRect(
          find.bySubtype<ButtonStyleButton>().evaluate().isNotEmpty
              ? find.bySubtype<ButtonStyleButton>().first
              : find.byType(CupertinoButton).first,
        );
        final gutter = isIos || width < 600 ? Space.gutterCompact : Space.xl;
        expect(button.left, gutter);
        expect(
          button.width,
          width - 2 * gutter < Space.timerMaxWidth
              ? width - 2 * gutter
              : Space.timerMaxWidth,
        );
      }, variant: bothPlatforms);
    }
  });

  group('11: Today progress with nothing studied', () {
    for (final brightness in Brightness.values) {
      testWidgets('draws no bar and keeps its room, ${brightness.name}', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        Widget view(int studied, int planned) => TodayProgressView(
          studiedMinutes: studied,
          plannedMinutes: planned,
          fraction: planned == 0 ? 0 : studied / planned,
        );
        Future<void> pumpView(int studied, int planned) => show(
          tester,
          Column(children: [view(studied, planned), const Text('below')]),
          brightness: brightness,
        );
        final bar = find.byType(LinearProgressIndicator).hitTestable();
        bool painted() => tester
            .widgetList<Visibility>(find.byType(Visibility))
            .every((v) => v.visible);

        await pumpView(0, 180);
        expect(painted(), isFalse);
        final words = find.text('0 m of 3 h studied today');
        expect(words, findsOneWidget);
        expect(
          tester.getSemantics(find.byType(TodayProgressView)),
          isSemantics(
            label: '0 minutes of 3 hours studied today',
            value: '0 percent',
          ),
        );
        final below = tester.getTopLeft(find.text('below'));

        await pumpView(1, 180);
        expect(painted(), isTrue);
        expect(bar, findsOneWidget);
        expect(tester.getTopLeft(find.text('below')), below);

        // Nothing planned: no bar and no room for one.
        await pumpView(0, 0);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        handle.dispose();
      }, variant: bothPlatforms);
    }
  });
}
