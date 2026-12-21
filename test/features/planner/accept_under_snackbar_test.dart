import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/availability/presentation/study_times_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_ui.dart';
import '../../support/study_times_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';
import 'proposal_review_test.dart' show acceptButton, mondayMorning;

/// A floating snackbar left over from the previous screen ("Study time added",
/// 4 s; 10 s with Undo) must not cover the last controls of a page. The shell
/// lays the page out above it, so nothing needs to scroll first.

/// A two-line snackbar with Undo (a long message at large text), the tallest
/// the app shows.
Future<void> _showSnackBar(WidgetTester tester, Finder from) async {
  ScaffoldMessenger.of(tester.element(from.first)).showSnackBar(
    const SnackBar(
      content: Text('Study time copied to the other weekdays'),
      duration: Duration(seconds: 10),
      action: SnackBarAction(label: 'Undo', onPressed: _noop),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  // A page route above the shell has a Scaffold of its own, which shows the
  // bar as well.
  expect(find.byType(SnackBar), findsWidgets);
}

void _noop() {}

/// [target] does not touch the snackbar.
void _expectClear(WidgetTester tester, Finder target, {String? reason}) {
  final snack = tester.getRect(find.byType(SnackBar));
  final rect = tester.getRect(target.first);
  expect(rect.overlaps(snack), isFalse, reason: '$reason $rect vs $snack');
}

/// What of [target] shows inside its scroll view must not touch the snackbar
/// (the part scrolled out of the view is clipped, not covered).
void _expectVisiblePartClear(WidgetTester tester, Finder target, String why) {
  final viewport = tester.getRect(
    find.ancestor(of: target, matching: find.byType(Scrollable)).first,
  );
  final visible = tester.getRect(target.first).intersect(viewport);
  if (visible.width <= 0 || visible.height <= 0) return;
  final bar = tester.getRect(find.byType(SnackBar));
  expect(visible.overlaps(bar), isFalse, reason: '$why $visible vs $bar');
}

void main() {
  // The real font: the default test font is twice as wide, which wraps a
  // snackbar to a word a line.
  setUpAll(loadAppFonts);

  group('Accept, before any scroll, at every window height', () {
    for (final width in [400.0, 1024.0]) {
      for (var height = 400.0; height <= 1100; height += 50) {
        testWidgets('${width.toInt()} x ${height.toInt()}', (tester) async {
          final h = mondayMorning();
          await seedStudent(tester, h);
          await pumpPlan(tester, h, width: width, height: height);
          await tapPlanAction(tester, PlanCopy.generatePlan);
          await _showSnackBar(tester, find.text('Review plan'));
          final accept = acceptButton();
          _expectVisiblePartClear(tester, accept, 'Accept at rest');
          // Still reachable: scroll to it and tap.
          await tester.ensureVisible(accept);
          await tester.pump(const Duration(milliseconds: 300));
          _expectClear(tester, accept, reason: 'after scroll');
          await tester.tap(accept);
          await tester.pumpAndSettle();
          expect(find.text(PlanCopy.planUpdated), findsOneWidget);
        }, variant: bothPlatforms);
      }
    }
  });

  group('the last control of a page is clear of a snackbar', () {
    final shapes = [
      ('compact', 400.0, 800.0, 1.0),
      ('compact, text 2.0', 400.0, 800.0, 2.0),
      ('360 x 640, text 1.0', 360.0, 640.0, 1.0),
      ('360 x 640, text 2.0', 360.0, 640.0, 2.0),
      ('667 x 375, text 1.0', 667.0, 375.0, 1.0),
      ('667 x 375, text 2.0', 667.0, 375.0, 2.0),
      ('landscape phone', 852.0, 393.0, 1.0),
      ('852 x 393, text 2.0', 852.0, 393.0, 2.0),
      ('expanded', 1024.0, 768.0, 1.0),
      ('expanded, text 2.0', 1024.0, 768.0, 2.0),
    ];
    for (final (name, w, hgt, scale) in shapes) {
      testWidgets('Today, last deadline: $name', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = todayHarness();
        await seedEssay(tester, h);
        await seed(tester, () async {
          for (var i = 1; i <= 4; i++) {
            await h.addTask('Task $i', estimate: 30, date: '2026-10-2$i');
          }
        });
        await pumpToday(tester, h, width: w, height: hgt, settle: true);
        await _showSnackBar(tester, find.text('Today'));
        final last = find.text('Task 4');
        _expectVisiblePartClear(tester, last, 'before scrolling');
        await tester.ensureVisible(last);
        await tester.pump(const Duration(milliseconds: 300));
        _expectVisiblePartClear(tester, last, 'after scrolling');
        final area = tester.getRect(
          find.ancestor(of: last, matching: find.byType(Scrollable)).first,
        );
        // Where the room above the bar is smaller than the row, the row is
        // cut off by the page edge, never covered: nothing to tap there.
        if (area.contains(tester.getRect(last).center)) {
          await tester.tap(last);
          await tester.pumpAndSettle();
        }
        expect(find.text('Task 4'), findsWidgets);
      }, variant: bothPlatforms);

      testWidgets('the review\'s Accept: $name', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = mondayMorning();
        await seedStudent(tester, h);
        await pumpPlan(tester, h, width: w, height: hgt);
        await tapPlanAction(tester, PlanCopy.generatePlan);
        await _showSnackBar(tester, find.text('Review plan'));
        final accept = acceptButton();
        final viewport = tester.getRect(
          find.ancestor(of: accept, matching: find.byType(Scrollable)).first,
        );
        _expectVisiblePartClear(tester, accept, 'before scrolling');
        await tester.ensureVisible(accept);
        await tester.pump(const Duration(milliseconds: 300));
        _expectClear(tester, accept, reason: 'after scrolling');
        expect(
          viewport.contains(tester.getRect(accept).center),
          isTrue,
          reason: 'Accept is on screen, not just clear of the bar',
        );
        await tester.tap(accept);
        await tester.pumpAndSettle();
        expect(find.text(PlanCopy.planUpdated), findsOneWidget);
      }, variant: bothPlatforms);

      testWidgets('a form, last button: $name', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = todayHarness();
        await seedEssay(tester, h);
        await pumpToday(tester, h, width: w, height: hgt, settle: true);
        await openStudyTimes(tester);
        await tapVisible(tester, studyChip('Monday', '16:00', '21:00'));
        final delete = find.text(StudyTimesCopy.deleteStudyTime);
        expect(delete, findsOneWidget);
        await _showSnackBar(tester, delete);
        await tester.ensureVisible(delete);
        await tester.pump(const Duration(milliseconds: 300));
        _expectClear(tester, delete);
        await tester.tap(delete);
        await tester.pumpAndSettle();
        expect(find.text(StudyTimesCopy.deleteStudyTimeTitle), findsOneWidget);
      }, variant: bothPlatforms);
    }
  });

  group('the bar comes and goes', () {
    Rect pageArea(WidgetTester tester) =>
        tester.getRect(find.byType(SnackBarReflow));

    double inset(WidgetTester tester) => tester
        .widget<Padding>(
          find
              .descendant(
                of: find.byType(SnackBarReflow),
                matching: find.byType(Padding),
              )
              .first,
        )
        .padding
        .resolve(TextDirection.ltr)
        .bottom;

    testWidgets('the page ends exactly where the bar begins, and goes back '
        'when it leaves', (tester) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await pumpToday(tester, h, width: 400, height: 800, settle: true);
      expect(inset(tester), 0);
      await _showSnackBar(tester, find.text('Today'));
      final bar = tester.getRect(find.byType(SnackBar));
      final padded = tester.getRect(
        find
            .descendant(
              of: find.byType(SnackBarReflow),
              matching: find.byType(Padding),
            )
            .first,
      );
      expect(inset(tester), greaterThanOrEqualTo(bar.height));
      expect(padded.bottom - inset(tester), closeTo(bar.top, 0.6));
      ScaffoldMessenger.of(tester.element(find.text('Today').first))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(inset(tester), 0);
    }, variant: bothPlatforms);

    testWidgets('clearSnackBars with a queue leaves nothing reserved', (
      tester,
    ) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await pumpToday(tester, h, width: 400, height: 800, settle: true);
      final messenger = ScaffoldMessenger.of(
        tester.element(find.text('Today').first),
      );
      for (var i = 0; i < 3; i++) {
        messenger.showSnackBar(SnackBar(content: Text('Message $i')));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(inset(tester), greaterThan(0));
      messenger.clearSnackBars();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(inset(tester), 0);
      // A new one afterwards works as usual.
      messenger.showSnackBar(const SnackBar(content: Text('Again')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(inset(tester), greaterThan(0));
    }, variant: bothPlatforms);

    testWidgets('replacing a bar keeps the page out of the way until the '
        'last one closes', (tester) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await pumpToday(tester, h, width: 400, height: 800, settle: true);
      final messenger = ScaffoldMessenger.of(
        tester.element(find.text('Today').first),
      );
      messenger.showSnackBar(const SnackBar(content: Text('First')));
      await tester.pump();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Second')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Second'), findsOneWidget);
      expect(inset(tester), greaterThan(0));
    }, variant: bothPlatforms);

    testWidgets('the keyboard does not add to what the bar needs', (
      tester,
    ) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await pumpToday(tester, h, width: 400, height: 800, settle: true);
      await _showSnackBar(tester, find.text('Today'));
      final without = inset(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(inset(tester), lessThanOrEqualTo(without + 0.6));
      // Whatever the page keeps, it ends above the keyboard and the bar.
      expect(pageArea(tester).bottom, lessThanOrEqualTo(800 - 300 + 0.5));
    }, variant: bothPlatforms);

    testWidgets('the add button moves by no more than the bar needs', (
      tester,
    ) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await pumpToday(tester, h, width: 400, height: 800, settle: true);
      await goToTab(tester, 'Tasks');
      final fab = find.byType(FloatingActionButton);
      expect(fab, findsWidgets);
      final before = tester.getRect(fab.first);
      await _showSnackBar(tester, find.text('Tasks').first);
      final bar = tester.getRect(find.byType(SnackBar));
      final after = tester.getRect(fab.first);
      expect(
        before.top - after.top,
        lessThanOrEqualTo(bar.height + 0.6),
        reason: 'FAB moved $before to $after for a bar of ${bar.height}',
      );
      ScaffoldMessenger.of(tester.element(find.text('Tasks').first))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(tester.getRect(fab.first), before);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('the scroll position survives a bar appearing and leaving', (
      tester,
    ) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await seed(tester, () async {
        for (var i = 1; i <= 8; i++) {
          await h.addTask('Task $i', estimate: 30, date: '2026-10-2$i');
        }
      });
      await pumpToday(tester, h, width: 400, height: 560, settle: true);
      final scrollable = find.byType(Scrollable).first;
      await tester.drag(scrollable, const Offset(0, -200));
      await tester.pumpAndSettle();
      double pixels() =>
          tester.state<ScrollableState>(scrollable).position.pixels;
      final offset = pixels();
      expect(offset, greaterThan(0));

      await _showSnackBar(tester, find.text('Today'));
      expect(pixels(), closeTo(offset, 0.6));
      ScaffoldMessenger.of(tester.element(find.text('Today').first))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(pixels(), closeTo(offset, 0.6));
    }, variant: bothPlatforms);

    testWidgets('a focused field keeps focus and its text while a bar comes '
        'and goes', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 25, minutes: 60);
      await pumpToday(tester, h, width: 400, height: 700);
      await tapAndSettle(tester, blockText('Complete'));
      await typeMinutes(tester, '42');
      final field = find.byType(EditableText).first;
      tester.widget<EditableText>(field).focusNode.requestFocus();
      await tester.pump();
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);

      await _showSnackBar(tester, find.text('Today').first);
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
      ScaffoldMessenger.of(tester.element(find.text('Today').first))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
      expect(fieldText(tester), '42');
    }, variant: bothPlatforms);
  });
}
