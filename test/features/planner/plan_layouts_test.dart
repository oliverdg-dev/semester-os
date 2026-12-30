import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/application/plan_focus.dart';
import 'package:semester_os/features/planner/presentation/plan_agenda.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_extras.dart';
import 'package:semester_os/features/planner/presentation/plan_layout.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// The Plan tab's layouts: the width class and text scale pick one of day
/// strip, 3-day grid, 7-day grid with tray, or agenda (RESPONSIVE_DESIGN §2).
void main() {
  setUpAll(loadAppFonts);

  final todayButton = appButton(AppButtonKind.text, PlanCopy.todayButton);

  /// Scrolls the page (not the navigation) down to the missed group.
  Future<void> scrollToMissed(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text('Missed · 1 session'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  /// Scrolls [finder] into view and taps it (a block can sit below the fold).
  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<PlanHarness> open(
    WidgetTester tester, {
    double width = 400,
    double height = 900,
    double scale = 1.0,
    bool late = false,
  }) async {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = layoutHarness();
    final ids = await seedWeek(tester, h);
    if (late) await addLateSession(tester, h, ids.essay);
    await pumpPlan(tester, h, width: width, height: height);
    return h;
  }

  group('which layout', () {
    test('the width class picks the layout below text scale 1.3', () {
      for (final (w, expected) in [
        (WidthClass.compact, PlanLayout.dayStrip),
        (WidthClass.medium, PlanLayout.threeDay),
        (WidthClass.expanded, PlanLayout.weekGrid),
      ]) {
        expect(planLayoutFor(width: w, textScale: 1.0), expected);
        expect(planLayoutFor(width: w, textScale: 1.29), expected);
      }
    });

    test('from exactly 1.3 every width falls back to the agenda', () {
      for (final w in WidthClass.values) {
        expect(planLayoutFor(width: w, textScale: 1.3), PlanLayout.agenda);
        expect(planLayoutFor(width: w, textScale: 2.0), PlanLayout.agenda);
      }
    });

    testWidgets('widgets: 360 strip, 700 3-day, 1024 7-day with tray, a '
        'landscape phone strip', (tester) async {
      await open(tester, width: 360, height: 800);
      expect(stripFinder, findsOneWidget);
      expect(gridFinder, findsNothing);
      // No tray beside the grid, so none claims nothing is waiting.
      expect(find.text(PlanCopy.trayEmpty), findsNothing);
      expect(tester.takeException(), isNull);

      await open(tester, width: 700, height: 900);
      expect(stripFinder, findsNothing);
      expect(gridFinder, findsOneWidget);
      // No tray beside the grid, so none claims nothing is waiting.
      expect(find.text(PlanCopy.trayEmpty), findsNothing);
      expect(tester.takeException(), isNull);

      await open(tester, width: 1024, height: 900);
      expect(gridFinder, findsOneWidget);
      expect(find.byType(UnscheduledTray), findsOneWidget);

      await open(tester, width: 852, height: 393);
      expect(stripFinder, findsOneWidget);
      expect(gridFinder, findsNothing);
    }, variant: bothPlatforms);

    for (final (w, h) in [(360.0, 800.0), (700.0, 900.0), (1024.0, 900.0)]) {
      testWidgets('at $w the agenda starts at exactly 1.3 and not at 1.29', (
        tester,
      ) async {
        await open(tester, width: w, height: h, scale: 1.29);
        expect(find.text(PlanCopy.upcomingHeader), findsNothing);
        expect(
          stripFinder.evaluate().isNotEmpty || gridFinder.evaluate().isNotEmpty,
          isTrue,
        );
        expect(tester.takeException(), isNull);
        await open(tester, width: w, height: h, scale: 1.3);
        expect(find.text(PlanCopy.upcomingHeader), findsOneWidget);
        expect(stripFinder, findsNothing);
        expect(gridFinder, findsNothing);
        expect(find.byType(PlanAgendaDay), findsWidgets);
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }
  });

  group('no overflow, nothing cut off', () {
    for (final (w, h) in [
      (360.0, 800.0),
      (700.0, 900.0),
      (1024.0, 900.0),
      (852.0, 393.0),
    ]) {
      for (final scale in [1.0, 1.29, 1.3, 2.0]) {
        testWidgets('${w}x$h at text $scale', (tester) async {
          await open(tester, width: w, height: h, scale: scale, late: true);
          expect(tester.takeException(), isNull);
          // Grid block titles are one line with an ellipsis by design.
          expectNoTruncation(tester, ellipsized: {'Essay', 'Reading'});
          // The primary action stays on the page (it may be scrolled away: a
          // grid opens on today's next session).
          expect(
            find.widgetWithText(
              AppButton,
              PlanCopy.updatePlan,
              skipOffstage: false,
            ),
            findsOneWidget,
          );
        }, variant: bothPlatforms);
      }
    }
  });

  group('compact: day strip and the chosen day', () {
    testWidgets('today is chosen and marked, its agenda shows', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, width: 360, height: 800);
      expect(find.text('Today, Mon 12 Oct'), findsOneWidget);
      final today = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^Mon 12 Oct, today')),
      );
      expect(today.label, 'Mon 12 Oct, today, 2 sessions, 45 minutes of study');
      expect(
        today,
        isSemantics(isSelected: true, isButton: true, hasTapAction: true),
      );
      final tue = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^Tue 13 Oct')),
      );
      expect(tue.label, 'Tue 13 Oct, 2 sessions, 1 hour 45 minutes of study');
      expect(
        tue,
        isSemantics(isSelected: false, isButton: true, hasTapAction: true),
      );
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('a day without sessions says so and a day with some lists '
        'them with their status', (tester) async {
      await open(tester, width: 360, height: 800);
      await tester.tap(find.bySemanticsLabel(RegExp('^Thu 15 Oct')));
      await tester.pumpAndSettle();
      expect(find.text('Thu 15 Oct'), findsOneWidget);
      expect(find.text(PlanCopy.nothingPlannedDay), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('^Tue 13 Oct')));
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.nothingPlannedDay), findsNothing);
      expect(find.text('Tomorrow, Tue 13 Oct'), findsOneWidget);
      expect(find.text('Planned'), findsNWidgets(2));
    }, variant: bothPlatforms);

    testWidgets('today lists its missed and planned sessions in time order', (
      tester,
    ) async {
      await open(tester, width: 360, height: 800);
      final missed = tester.getTopLeft(find.text('Missed').first).dy;
      final planned = tester.getTopLeft(find.text('Planned').first).dy;
      expect(missed, lessThan(planned));
    }, variant: bothPlatforms);

    testWidgets('the strip steps by week and Today brings it back', (
      tester,
    ) async {
      await open(tester, width: 360, height: 800);
      expect(find.text('Mon 12 Oct to Sun 18 Oct'), findsOneWidget);
      expect(todayButton, findsNothing);
      await tester.tap(find.byTooltip('Next week'));
      await tester.pumpAndSettle();
      expect(find.text('Mon 19 Oct to Sun 25 Oct'), findsOneWidget);
      expect(find.text('Mon 19 Oct'), findsOneWidget);
      await tester.tap(todayButton);
      await tester.pumpAndSettle();
      expect(find.text('Mon 12 Oct to Sun 18 Oct'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous week'));
      await tester.pumpAndSettle();
      expect(find.text('Mon 5 Oct to Sun 11 Oct'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the week starts on the day Planning defaults says', (
      tester,
    ) async {
      final h = layoutHarness();
      await seedWeek(tester, h);
      await tester.runAsync(() async {
        final d = await h.settings.planningDefaults();
        await h.settings.savePlanningDefaults(
          d.copyWith(weekStartDay: DateTime.sunday),
        );
      });
      await pumpPlan(tester, h, width: 360, height: 800);
      expect(find.text('Sun 11 Oct to Sat 17 Oct'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the chosen day survives a visit to another tab', (
      tester,
    ) async {
      await open(tester, width: 360, height: 800);
      await tester.tap(find.bySemanticsLabel(RegExp('^Wed 14 Oct')));
      await tester.pumpAndSettle();
      expect(find.text('Wed 14 Oct'), findsWidgets);
      await goToTab(tester, 'Tasks');
      await goToTab(tester, 'Plan');
      expect(
        containerOf(tester).read(planFocusDayProvider)?.toIso(),
        '2026-10-14',
      );
      expect(find.text('Wed 14 Oct'), findsWidgets);
      expect(find.text('Pinned'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Tab reaches a chip and Enter chooses it', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, width: 360, height: 800);
      final wed = find.descendant(
        of: find.bySemanticsLabel(RegExp('^Wed 14 Oct')),
        matching: find.byType(InkWell),
      );
      var focused = false;
      for (var i = 0; i < 60 && !focused; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final at = FocusManager.instance.primaryFocus?.context;
        focused =
            at?.findAncestorWidgetOfExactType<InkWell>() ==
            tester.widget<InkWell>(wed);
      }
      expect(focused, isTrue, reason: 'Tab never reached the Wednesday chip');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        containerOf(tester).read(planFocusDayProvider)?.toIso(),
        '2026-10-14',
      );
      handle.dispose();
    });
  });

  group('day strip: load bars and platform controls', () {
    double fillOf(WidgetTester tester, String chip) {
      final box = find.descendant(
        of: find.bySemanticsLabel(RegExp('^$chip')),
        matching: find.byType(FractionallySizedBox),
      );
      return tester.widget<FractionallySizedBox>(box).widthFactor!;
    }

    testWidgets('a bar fills with planned minutes against the daily limit '
        'and stops at full', (tester) async {
      final handle = tester.ensureSemantics();
      final h = layoutHarness();
      final ids = await seedWeek(tester, h);
      await tester.runAsync(
        () => h.addSession(ids.lab, '2026-10-13', 9, 0, minutes: 200),
      );
      await pumpPlan(tester, h, width: 360, height: 800);
      // 240 minutes a day: Mon 45, Tue 60 + 45 + 200 (over), Thu nothing.
      expect(fillOf(tester, 'Mon 12 Oct'), closeTo(45 / 240, 0.001));
      expect(fillOf(tester, 'Tue 13 Oct'), 1.0);
      expect(fillOf(tester, 'Thu 15 Oct'), 0.0);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('the step buttons use the platform icons', (tester) async {
      await open(tester, width: 360, height: 800);
      expect(
        find.byIcon(isIos ? CupertinoIcons.chevron_right : Icons.chevron_right),
        findsOneWidget,
      );
      expect(
        find.byIcon(isIos ? Icons.chevron_right : CupertinoIcons.chevron_right),
        findsNothing,
      );
    }, variant: bothPlatforms);
  });

  group('medium and expanded grids', () {
    testWidgets('3 days from the chosen day; Next moves by 3', (tester) async {
      await open(tester, width: 700, height: 900);
      expect(find.text('Mon 12 Oct to Wed 14 Oct'), findsOneWidget);
      // The grid opened on today's 16:00 session, so bring the range bar back.
      await tester.ensureVisible(find.byTooltip('Next 3 days'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next 3 days'));
      await tester.pumpAndSettle();
      expect(find.text('Thu 15 Oct to Sat 17 Oct'), findsOneWidget);
      expect(find.text(PlanCopy.nothingPlannedRange), findsOneWidget);
      await tester.tap(todayButton);
      await tester.pumpAndSettle();
      expect(find.text('Mon 12 Oct to Wed 14 Oct'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('7 days from the week start, with the tray', (tester) async {
      await open(tester, width: 1024, height: 900);
      expect(find.text('Mon 12 Oct to Sun 18 Oct'), findsOneWidget);
      expect(find.text('Not planned yet'), findsOneWidget);
      expect(find.text("Doesn't fit"), findsNothing);
      // Lab has no session; Essay and Reading are covered.
      expect(find.text('Lab'), findsOneWidget);
      expect(find.text('1 h 30 m not planned'), findsOneWidget);
      final tray = find.byType(UnscheduledTray);
      expect(
        find.descendant(of: tray, matching: find.text('Essay')),
        findsNothing,
      );
      expect(
        find.descendant(of: tray, matching: find.text('Reading')),
        findsNothing,
      );
    }, variant: bothPlatforms);

    testWidgets('the tray says everything is planned when it is', (
      tester,
    ) async {
      final h = layoutHarness();
      final ids = await seedWeek(tester, h);
      await tester.runAsync(
        () => h.addSession(ids.lab, '2026-10-15', 10, 0, minutes: 90),
      );
      await pumpPlan(tester, h, width: 1024, height: 900);
      expect(find.text(PlanCopy.trayEmpty), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the tray has no entry once Lab is completed', (tester) async {
      final h = layoutHarness();
      final ids = await seedWeek(tester, h);
      await tester.runAsync(() => h.tasks.complete(ids.lab));
      await pumpPlan(tester, h, width: 1024, height: 900);
      expect(find.text(PlanCopy.trayEmpty), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the week follows the week start setting', (tester) async {
      final h = layoutHarness();
      await seedWeek(tester, h);
      await tester.runAsync(() async {
        final d = await h.settings.planningDefaults();
        await h.settings.savePlanningDefaults(
          d.copyWith(weekStartDay: DateTime.wednesday),
        );
      });
      await pumpPlan(tester, h, width: 1024, height: 900);
      expect(find.text('Wed 7 Oct to Tue 13 Oct'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('empty days of the week are columns with nothing in them', (
      tester,
    ) async {
      await open(tester, width: 1024, height: 900);
      final handle = tester.ensureSemantics();
      for (final day in [
        'Thu 15 Oct',
        'Fri 16 Oct',
        'Sat 17 Oct',
        'Sun 18 Oct',
      ]) {
        expect(find.bySemanticsLabel(day), findsOneWidget);
      }
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('a session across midnight is drawn on both days', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, width: 1024, height: 900, late: true);
      final parts = find.bySemanticsLabel(
        RegExp('^Essay, Tue 13 Oct, 23:00 to 01:00 the next day'),
      );
      expect(parts, findsNWidgets(2));
      final left = tester.getTopLeft(parts.first);
      final right = tester.getTopLeft(parts.last);
      expect(right.dx, greaterThan(left.dx));
      // Tuesday's part runs to the bottom of the grid; Wednesday's starts at
      // the top of its hour range.
      expect(tester.takeException(), isNull);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('overlapping sessions sit side by side, both readable and '
        'tappable', (tester) async {
      final handle = tester.ensureSemantics();
      final h = layoutHarness();
      final ids = await seedWeek(tester, h);
      // "Study now" at 16:30 overlaps Tuesday's planned Essay (16:00-17:00).
      await tester.runAsync(
        () => h.addSession(
          ids.reading,
          '2026-10-13',
          16,
          30,
          minutes: 60,
          adHoc: true,
          pinned: true,
        ),
      );
      await pumpPlan(tester, h, width: 1024, height: 900);
      final planned = find.bySemanticsLabel(
        RegExp('^Essay, Tue 13 Oct, 16:00'),
      );
      final studyNow = find.bySemanticsLabel(
        RegExp('^Reading, Tue 13 Oct, 16:30'),
      );
      expect(planned, findsOneWidget);
      expect(studyNow, findsOneWidget);
      final a = tester.getRect(planned);
      final b = tester.getRect(studyNow);
      expect(a.overlaps(b), isFalse);
      expect(a.width, greaterThanOrEqualTo(Space.minTarget));
      expect(b.width, greaterThanOrEqualTo(Space.minTarget));
      // The column grew: a lane is as wide as a lane of an empty day.
      final empty = tester.getRect(find.bySemanticsLabel('Thu 15 Oct'));
      expect(a.width, closeTo(empty.width, 1.5));
      await tapVisible(tester, studyNow);
      expect(find.byType(SessionDetailScreen), findsOneWidget);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('a 15 minute session is drawn as a 48 dp tap target', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final h = layoutHarness();
      final ids = await seedWeek(tester, h);
      await tester.runAsync(
        () => h.addSession(ids.reading, '2026-10-15', 10, 0, minutes: 15),
      );
      await pumpPlan(tester, h, width: 1024, height: 900);
      final short = tester.getRect(
        find.bySemanticsLabel(RegExp('^Reading, Thu 15 Oct, 10:00 to 10:15')),
      );
      expect(short.height, greaterThanOrEqualTo(Space.minTarget));
      expect(short.width, greaterThanOrEqualTo(Space.minTarget));
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('a block opens the session detail', (tester) async {
      await open(tester, width: 1024, height: 900);
      final block = find.bySemanticsLabel(RegExp('^Essay, Wed 14 Oct, 16:00'));
      final handle = tester.ensureSemantics();
      await tapVisible(tester, block);
      expect(find.byType(SessionDetailScreen), findsOneWidget);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('every block is one node: title, date, time, status', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, width: 1024, height: 900);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(RegExp('^Essay, Wed 14 Oct')))
            .label,
        'Essay, Wed 14 Oct, 16:00 to 17:00, pinned, planned',
      );
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(RegExp('^Essay, Mon 12 Oct')))
            .label,
        'Essay, Mon 12 Oct, 06:00 to 07:00, missed',
      );
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(RegExp('^Reading, Mon 12 Oct')))
            .label,
        'Reading, Mon 12 Oct, 16:00 to 16:45, planned',
      );
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('nothing drags: a drag across a block changes no session', (
      tester,
    ) async {
      final h = await open(tester, width: 1024, height: 900);
      expect(find.byType(Draggable), findsNothing);
      expect(find.byType(LongPressDraggable), findsNothing);
      expect(find.byType(Dismissible), findsNothing);
      expect(find.byType(DragTarget), findsNothing);
      final before = await tester.runAsync(h.liveSessions);
      final handle = tester.ensureSemantics();
      final block = find.bySemanticsLabel(RegExp('^Essay, Wed 14 Oct, 16:00'));
      await tester.ensureVisible(block);
      await tester.pumpAndSettle();
      await tester.drag(block, const Offset(120, 140));
      await tester.pumpAndSettle();
      await tester.longPress(block);
      await tester.pumpAndSettle();
      expect(await tester.runAsync(h.liveSessions), before);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('a status is an icon and a word away from colour: missed, '
        'planned and finished blocks differ in icon', (tester) async {
      await open(tester, width: 1024, height: 900);
      final android = !isIos;
      expect(
        find.byIcon(
          android ? Icons.event_busy : CupertinoIcons.calendar_badge_minus,
        ),
        findsWidgets,
      );
      expect(
        find.byIcon(android ? Icons.schedule : CupertinoIcons.clock),
        findsWidgets,
      );
    }, variant: bothPlatforms);
  });

  group('resize and selection', () {
    testWidgets('1024 to 700 to 1024 keeps the chosen day', (tester) async {
      await open(tester, width: 360, height: 800);
      await tester.tap(find.bySemanticsLabel(RegExp('^Wed 14 Oct')));
      await tester.pumpAndSettle();
      for (final (w, text) in [
        (700.0, 'Wed 14 Oct to Fri 16 Oct'),
        (1024.0, 'Mon 12 Oct to Sun 18 Oct'),
        (700.0, 'Wed 14 Oct to Fri 16 Oct'),
        (360.0, 'Mon 12 Oct to Sun 18 Oct'),
      ]) {
        resizeWindow(tester, Size(w, 900));
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget, reason: '$w');
        expect(
          containerOf(tester).read(planFocusDayProvider)?.toIso(),
          '2026-10-14',
        );
      }
      expect(find.text('Wed 14 Oct'), findsWidgets);
    }, variant: bothPlatforms);

    testWidgets('growing text to 1.3 and back keeps the chosen day', (
      tester,
    ) async {
      await open(tester, width: 360, height: 800);
      await tester.tap(find.bySemanticsLabel(RegExp('^Wed 14 Oct')));
      await tester.pumpAndSettle();
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.upcomingHeader), findsOneWidget);
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      await tester.pumpAndSettle();
      expect(find.text('Wed 14 Oct'), findsWidgets);
      expect(stripFinder, findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('missed history', () {
    for (final (w, h) in [(360.0, 800.0), (700.0, 900.0), (1024.0, 900.0)]) {
      testWidgets('at $w: collapsed with a count, opens to the session', (
        tester,
      ) async {
        await open(tester, width: w, height: h);
        await scrollToMissed(tester);
        expect(find.text('Missed · 1 session'), findsOneWidget);
        // The group is collapsed: its row is not built.
        expect(
          find.descendant(
            of: find.byType(MissedHistoryGroup),
            matching: find.byType(PlanSessionRow),
          ),
          findsNothing,
        );
        final header = find.text('Missed · 1 session');
        await tester.ensureVisible(header);
        await tester.pumpAndSettle();
        await tester.tap(header);
        await tester.pumpAndSettle();
        final row = find.descendant(
          of: find.byType(MissedHistoryGroup),
          matching: find.byType(PlanSessionRow),
        );
        expect(row, findsOneWidget);
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.byType(SessionDetailScreen), findsOneWidget);
      }, variant: bothPlatforms);
    }

    testWidgets('the agenda fallback ends with the group too', (tester) async {
      await open(tester, width: 360, height: 800, scale: 1.3);
      await scrollToMissed(tester);
      expect(find.text('Missed · 1 session'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a parked session past its end is paused, never missed', (
      tester,
    ) async {
      final h = layoutHarness();
      final ids = await seedWeek(tester, h);
      await tester.runAsync(
        () => h.addSession(
          ids.essay,
          '2026-10-12',
          7,
          0,
          startedAt: h.instant('2026-10-12', 7, 5),
          accumulatedSeconds: 600,
        ),
      );
      // Tall: the unplanned work sits above the missed history.
      await pumpPlan(tester, h, width: 360, height: 1400);
      expect(find.text('Missed · 1 session'), findsOneWidget);
      expect(find.text('Paused'), findsWidgets);
    }, variant: bothPlatforms);

    testWidgets('no group when nothing is missed', (tester) async {
      final h = layoutHarness();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() => h.addSession(ids.essay, '2026-10-13', 16, 0));
      await pumpPlan(tester, h, width: 360, height: 800);
      expect(find.byType(MissedHistoryGroup), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a session slips into the group when its end passes', (
      tester,
    ) async {
      final h = layoutHarness();
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() => h.addSession(ids.essay, '2026-10-12', 10, 0));
      // Room for the "Weekly review" link, which wraps under the button in
      // the wide test font: the group is a lazy item and must be built.
      await pumpPlan(tester, h, width: 360, height: 900);
      expect(find.byType(MissedHistoryGroup), findsNothing);
      // 11:01 Manila: one minute past its end. The page wakes by itself.
      h.setLocalNow('2026-10-12', 11, 1);
      await tester.pump(const Duration(hours: 2));
      await tester.pumpAndSettle();
      expect(find.byType(MissedHistoryGroup), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
