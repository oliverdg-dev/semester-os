import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/dashboard/presentation/widgets/today_sessions.dart';
import 'package:semester_os/features/planner/presentation/plan_agenda.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// A session planned for Wed 14 Oct 18:00 and started on Tue 13 Oct 19:54 is
/// shown everywhere at 19:54, never at tomorrow's 18:00.
void main() {
  const begun = '19:54\u2060–\u206020:44';
  const planned = '18:00\u2060–\u206018:50';
  const other = '19:55\u2060–\u206020:25';

  /// "Now" is Tue 13 Oct 20:00 in Manila.
  Future<(PlanHarness, String)> seedBegun(
    WidgetTester tester, {
    SessionStatus status = SessionStatus.active,
  }) async {
    final h = todayHarness(now: '2026-10-13 12:00');
    final task = await seedEssay(tester, h);
    final started = h.instant('2026-10-13', 19, 54);
    final s = await seed(tester, () async {
      await h.addSession(task, '2026-10-13', 19, 55, minutes: 30);
      return h.addSession(
        task,
        '2026-10-14',
        18,
        0,
        minutes: 50,
        status: status,
        pinned: true,
        startedAt: started,
        segmentStartedAt: status == SessionStatus.active ? started : null,
        endedAt: status == SessionStatus.completed
            ? h.instant('2026-10-13', 19, 59)
            : null,
        actualMinutes: status == SessionStatus.completed ? 5 : null,
      );
    });
    return (h, s.id);
  }

  Finder inList(Finder finder) =>
      find.descendant(of: find.byType(TodaySessions), matching: finder);

  for (final status in [
    SessionStatus.active,
    SessionStatus.paused,
    SessionStatus.completed,
  ]) {
    testWidgets('Today lists a ${status.name} session when it began, in that '
        'order, and says so', (tester) async {
      final (h, _) = await seedBegun(tester, status: status);
      await pumpToday(tester, h);
      expect(inList(find.text(begun)), findsOneWidget);
      expect(find.text(planned), findsNothing);
      expect(
        tester.getTopLeft(inList(find.text(begun))).dy,
        lessThan(tester.getTopLeft(inList(find.text(other))).dy),
      );
      final handle = tester.ensureSemantics();
      expect(
        find.bySemanticsLabel(RegExp('^19:54 to 20:44, Essay, Biology')),
        findsOneWidget,
      );
      handle.dispose();
    }, variant: bothPlatforms);
  }

  testWidgets('the detail says when it began, never tomorrow', (tester) async {
    final (h, id) = await seedBegun(tester);
    await pumpToday(tester, h);
    await pushRoute(
      tester,
      Routes.sessionDetail(Routes.today),
      params: {'id': id},
    );
    expect(find.text('Tue 13 Oct, 19:54\u2060–\u206020:44'), findsOneWidget);
    expect(find.textContaining('Wed 14 Oct'), findsNothing);
  }, variant: bothPlatforms);

  for (final (name, width, scale) in [
    ('the day strip agenda', 400.0, 1.0),
    ('the upcoming agenda at large text', 400.0, 1.3),
  ]) {
    testWidgets('Plan, $name: under today at 19:54, first', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final (h, _) = await seedBegun(tester, status: SessionStatus.paused);
      await pumpPlan(tester, h, width: width, height: 1400);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      final handle = tester.ensureSemantics();
      final label = find.bySemanticsLabel(
        'Essay, Tue 13 Oct, 19:54 to 20:44, pinned, paused',
      );
      final labelWithSubject = find.bySemanticsLabel(
        'Essay, Tue 13 Oct, 19:54 to 20:44, Biology, pinned, paused',
      );
      expect(label.evaluate().length + labelWithSubject.evaluate().length, 1);
      final today = find.ancestor(
        of: find.textContaining(begun),
        matching: find.byType(PlanAgendaDay),
      );
      expect(
        find.descendant(of: today, matching: find.text('Today, Tue 13 Oct')),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(find.textContaining(begun)).dy,
        lessThan(tester.getTopLeft(find.textContaining(other)).dy),
      );
      expect(find.textContaining(planned), findsNothing);
      handle.dispose();
    }, variant: bothPlatforms);
  }

  testWidgets('Plan grid: the block is read at 19:54 on Tuesday', (
    tester,
  ) async {
    final (h, _) = await seedBegun(tester, status: SessionStatus.paused);
    await pumpPlan(tester, h, width: 700);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final handle = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel(RegExp('^Essay, Tue 13 Oct, 19:54 to 20:44')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('18:00 to 18:50')), findsNothing);
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('a parked session ahead on Today says when it started', (
    tester,
  ) async {
    final h = todayHarness(now: '2026-10-13 12:00');
    final task = await seedEssay(tester, h);
    await seed(
      tester,
      () => h.addSession(
        task,
        '2026-10-14',
        18,
        0,
        pinned: true,
        startedAt: h.instant('2026-10-13', 19, 0),
        accumulatedSeconds: 600,
      ),
    );
    await pumpToday(tester, h);
    expect(blockText('Next: Essay'), findsOneWidget);
    expect(blockText('Started 19:00 · 1 h · Biology'), findsOneWidget);
    expect(find.textContaining('18:00'), findsNothing);
  }, variant: bothPlatforms);
}
