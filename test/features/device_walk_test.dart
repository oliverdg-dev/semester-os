import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/time/civil_format.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/page_scaffold.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_extras.dart';

import '../support/load_fonts.dart';
import '../support/onboarding_ui.dart';
import '../support/plan_harness.dart';
import '../support/plan_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Findings from walking the app on a tablet, a foldable and a phone.
/// The bundled font is loaded so what wraps here wraps on a device.
void main() {
  setUpAll(loadAppFonts);

  Future<PlanHarness> plan(
    WidgetTester tester, {
    bool task = false,
    bool times = false,
    bool done = false,
    double width = 400,
  }) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await tester.runAsync(() async {
      if (times) await h.addDailyWindow(16 * 60, 20 * 60);
      if (task) {
        final t = await h.addTask('Essay', date: '2026-10-16');
        if (done) await h.tasks.complete(t.id);
      }
    });
    await pumpPlan(tester, h, width: width);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return h;
  }

  group('"No plan yet" says what is true', () {
    for (final (name, task, times, done, message) in [
      (
        'nothing yet',
        false,
        false,
        false,
        'Add a deadline and your study times, then generate a plan.',
      ),
      (
        'study times only',
        false,
        true,
        false,
        'Add a deadline, then generate a plan.',
      ),
      (
        'only a completed task, with study times',
        true,
        true,
        true,
        'Add a deadline, then generate a plan.',
      ),
      (
        'an open task and study times',
        true,
        true,
        false,
        'Your work has no sessions planned.',
      ),
    ]) {
      testWidgets(name, (tester) async {
        await plan(tester, task: task, times: times, done: done);
        expect(find.text(PlanCopy.noPlanHeadline), findsOneWidget);
        expect(find.text(message), findsOneWidget);
      }, variant: bothPlatforms);
    }
  });

  testWidgets('with no plan, Today and Plan both say "Generate plan"', (
    tester,
  ) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await tester.runAsync(() => h.addDailyWindow(16 * 60, 20 * 60));
    await pumpPlan(tester, h, openPlanTab: false);
    await tester.runAsync(() => h.addTask('Essay', date: '2026-10-16'));
    await tester.pumpAndSettle();
    expect(find.text(PlanCopy.firstPlanTitle), findsOneWidget);
    expect(appButton(AppButtonKind.secondary, 'Generate plan'), findsOneWidget);
    expect(find.text('Update plan'), findsNothing);
    await tester.tap(appButton(AppButtonKind.secondary, 'Generate plan'));
    await tester.pumpAndSettle();
    expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('the empty tray agrees with its heading', (tester) async {
    await plan(tester, times: true, task: true, done: true, width: 1200);
    // No session at all shows no layout, so give the week one.
    expect(find.byType(UnscheduledTray), findsNothing);
    await tester.pumpWidget(const SizedBox());

    final h = PlanHarness(now: '2026-10-12 01:00');
    await tester.runAsync(() async {
      final t = await h.addTask('Essay', estimate: 60, date: '2026-10-16');
      await h.addSession(t.id, '2026-10-13', 18, 0);
    });
    await pumpPlan(tester, h, width: 1200);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final tray = find.byType(UnscheduledTray);
    Finder inTray(String text) =>
        find.descendant(of: tray, matching: find.text(text));
    expect(inTray('Not planned yet'), findsOneWidget);
    expect(inTray('Nothing is waiting.'), findsOneWidget);
    expect(inTray('Everything is planned.'), findsNothing);
  }, variant: bothPlatforms);

  group('a pushed page\'s title', () {
    for (final width in [400.0, 700.0, 1024.0]) {
      testWidgets('without Back starts at the content margin, $width', (
        tester,
      ) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = Size(width, 900);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: const DetailScaffold(title: 'Root page', body: SizedBox()),
          ),
        );
        expect(
          tester.getTopLeft(find.text('Root page')).dx,
          width < 600 ? 16 : 24,
        );
      });
    }
  });

  group('a time range stays on one line', () {
    /// Whether the range of [sentence] sits on one line when laid out [width]
    /// wide.
    Future<bool> onOneLine(
      WidgetTester tester,
      String sentence,
      double width,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'IBM Plex Sans'),
          home: Material(
            child: Center(
              child: SizedBox(width: width, child: Text(sentence)),
            ),
          ),
        ),
      );
      final start = sentence.indexOf('18:00');
      final end = sentence.indexOf('21:00') + '21:00'.length;
      final boxes = tester
          .renderObject<RenderParagraph>(find.byType(RichText))
          .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
          );
      // Boxes of one line overlap vertically, whatever font drew each.
      return boxes.map((b) => b.top).reduce(math.max) <
          boxes.map((b) => b.bottom).reduce(math.min);
    }

    testWidgets('at every width of a phone', (tester) async {
      var plainBroke = false;
      for (var width = 200.0; width <= 420; width += 2) {
        final note = OnboardingCopy.skippedNote;
        expect(await onOneLine(tester, note, width), isTrue, reason: '$width');
        plainBroke |= !await onOneLine(tester, spokenText(note), width);
      }
      expect(plainBroke, isTrue, reason: 'the widths must be able to break it');
    });

    test('the joiners are not part of what is spoken', () {
      final range = formatMinuteRange(18 * 60, 21 * 60);
      expect(range, '18:00\u2060–\u206021:00');
      expect(spokenText(range), '18:00–21:00');
      expect(spokenText(''), '');
    });

    testWidgets('the note after Skip is read without them', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await tapText(tester, OnboardingCopy.skip);
      final handle = tester.ensureSemantics();
      expect(
        find.bySemanticsLabel(
          'Study times are set to Monday to Friday, 18:00–21:00.',
        ),
        findsOneWidget,
      );
      handle.dispose();
    }, variant: bothPlatforms);
  });

  group('the running block', () {
    setUpAll(() async {
      await loadAppFonts();
      await loadIosStandInFont();
    });

    Future<void> today(WidgetTester tester, double width, double height) async {
      final h = todayHarness();
      await runningSession(tester, h, await seedEssay(tester, h));
      await pumpToday(tester, h, width: width, height: height);
    }

    double line(WidgetTester tester, String label) =>
        tester.getCenter(blockText(label)).dy;

    for (final width in [700.0, 839.0]) {
      testWidgets('in two medium columns ($width): one line, "Open timer" in '
          'More with Skip', (tester) async {
        await today(tester, width, 900);
        expect(blockText('Open timer'), findsNothing);
        expect({
          for (final l in ['Pause', 'Complete', 'More']) line(tester, l),
        }, hasLength(1));
        await tapAndSettle(tester, blockText('More'));
        expect(find.text('Open timer'), findsOneWidget);
        expect(find.text('Skip'), findsOneWidget);
        await tapAndSettle(tester, find.text('Open timer'));
        expect(find.text('Study timer'), findsOneWidget);
      }, variant: bothPlatforms);
    }

    for (final (width, height) in [(390.0, 844.0), (1024.0, 768.0)]) {
      testWidgets('keeps "Open timer" on one line at $width', (tester) async {
        await today(tester, width, height);
        expect({
          for (final l in ['Pause', 'Complete', 'Open timer']) line(tester, l),
        }, hasLength(1));
        expect(blockText('More'), findsNothing);
      }, variant: bothPlatforms);
    }
  });
}
