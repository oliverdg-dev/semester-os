import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';
import 'support.dart';

/// Grid blocks (critique finding 5) and where the grid opens.
void main() {
  const long = 'Organic Chemistry and Biochemical Mechanisms II';

  /// Tue: a 1 h pinned "Essay" of the long subject, a 15 minute pinned one
  /// without a subject, and a 3 h one of the long subject.
  Future<PlanHarness> blocks(WidgetTester tester, {double width = 1024}) async {
    final h = layoutHarness();
    await tester.runAsync(() async {
      final subject = await h.subjects.create(
        const SubjectInput(name: long, colorIndex: 1),
      );
      final a = await h.addTask('Essay', subjectId: subject.id);
      final b = await h.addTask('Quiz');
      final c = await h.addTask('Project', subjectId: subject.id);
      await h.addSession(a.id, '2026-10-13', 10, 0, pinned: true);
      await h.addSession(b.id, '2026-10-14', 10, 0, minutes: 15, pinned: true);
      await h.addSession(c.id, '2026-10-12', 13, 0, minutes: 180);
    });
    await pumpPlan(tester, h, width: width, height: 1600);
    return h;
  }

  // The first: the tray beside the hours names tasks too.
  Finder inGrid(Finder f) => find.descendant(of: gridFinder, matching: f).first;

  Finder pin() => find.byIcon(isIos ? CupertinoIcons.pin_fill : Icons.push_pin);

  Finder block(String title) => find
      .ancestor(of: inGrid(find.text(title)), matching: find.byType(Material))
      .first;

  Finder within(String title, Finder f) =>
      find.descendant(of: block(title), matching: f);

  for (final width in [700.0, 1024.0]) {
    for (final scale in [1.0, 1.29]) {
      for (final dark in [false, true]) {
        testWidgets('blocks at $width, $scale, ${dark ? 'dark' : 'light'}', (
          tester,
        ) async {
          useScale(tester, scale);
          if (dark) useDark(tester);
          await blocks(tester, width: width);
          // Long block: title, subject, no pin.
          expect(within('Project', find.text(long)), findsOneWidget);
          expect(within('Project', pin()), findsNothing);
          // One hour, pinned: the pin and the title.
          expect(within('Essay', pin()), findsOneWidget);
          // Short, pinned, no subject: pin and title stay; no subject line.
          expect(within('Quiz', pin()), findsOneWidget);
          expect(within('Quiz', find.byType(Text)), findsWidgets);
          expect(within('Quiz', find.textContaining(long)), findsNothing);
          // The subject colour outlines the block, not a side stripe.
          final context = tester.element(block('Project'));
          final shape =
              tester.widget<Material>(block('Project')).shape!
                  as RoundedRectangleBorder;
          expect(shape.side.color, context.semantic.subjects[1]);
          expect(tester.takeException(), isNull);
          await expectGuidelines(tester);
        }, variant: bothPlatforms);
      }
    }
  }

  testWidgets('a short block drops the subject and keeps one title line', (
    tester,
  ) async {
    final h = layoutHarness();
    await tester.runAsync(() async {
      final subject = await h.subjects.create(
        const SubjectInput(name: 'Biology', colorIndex: 0),
      );
      final a = await h.addTask('Essay', subjectId: subject.id);
      await h.addSession(a.id, '2026-10-13', 10, 0, minutes: 30);
    });
    await pumpPlan(tester, h, width: 1024);
    expect(within('Essay', find.text('Biology')), findsNothing);
    final title = tester.widget<Text>(inGrid(find.text('Essay')));
    expect(title.maxLines, 1);
    final rect = tester.getRect(inGrid(find.text('Essay')));
    expect(
      rect.bottom,
      lessThanOrEqualTo(tester.getRect(block('Essay')).bottom),
    );
  }, variant: bothPlatforms);

  group('the grid opens on today\'s next session', () {
    /// Monday 09:00; [today] sessions on Monday at the given hours, and one
    /// early on Tuesday that sets the grid's first hour.
    Future<void> open(
      WidgetTester tester, {
      required List<int> today,
      double width = 1024,
      double height = 768,
      SessionStatus status = SessionStatus.planned,
    }) async {
      final h = layoutHarness();
      await tester.runAsync(() async {
        final t = await h.addTask('Early');
        final e = await h.addTask('Essay');
        await h.addSession(t.id, '2026-10-13', 6, 0);
        for (final hour in today) {
          await h.addSession(
            e.id,
            '2026-10-12',
            hour,
            0,
            status: status,
            actualMinutes: status == SessionStatus.planned ? null : 0,
          );
        }
      });
      await pumpPlan(tester, h, width: width, height: height);
    }

    double offset(WidgetTester tester) => Scrollable.of(
      tester.element(gridFinder),
      axis: Axis.vertical,
    ).position.pixels;

    for (final (width, height) in [
      (700.0, 900.0),
      (1024.0, 768.0),
      (1180.0, 820.0),
    ]) {
      testWidgets('a later one is in sight at $width x $height', (
        tester,
      ) async {
        await open(tester, today: [20], width: width, height: height);
        expect(inGrid(find.text('Essay')).hitTestable(), findsOneWidget);
        expect(offset(tester), greaterThan(0));
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }

    testWidgets('one running now is in sight', (tester) async {
      // 08:00 to 09:00 has ended; 09:00 is running by the clock.
      await open(tester, today: [9], height: 600);
      expect(inGrid(find.text('Essay')).hitTestable(), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('one already in view moves nothing', (tester) async {
      await open(tester, today: [10], height: 900);
      expect(offset(tester), 0);
    }, variant: bothPlatforms);

    for (final status in [SessionStatus.completed, SessionStatus.skipped]) {
      testWidgets('a ${status.name} one later today moves nothing', (
        tester,
      ) async {
        await open(tester, today: [20], status: status);
        expect(offset(tester), 0);
      }, variant: bothPlatforms);
    }

    testWidgets('a day with no session moves nothing', (tester) async {
      await open(tester, today: []);
      expect(offset(tester), 0);
    }, variant: bothPlatforms);
  });
}
