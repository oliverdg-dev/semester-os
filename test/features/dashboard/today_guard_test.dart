import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';

import '../../support/plan_harness.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The long-running guard (UX_FLOWS §7): a session that has run for more than
/// its plan plus an hour asks for the real minutes. Planned 60 minutes, so the
/// line is at 120: +59 is 119 minutes, +61 is 121.
Future<(PlanHarness, String)> _running(
  WidgetTester tester, {
  required int minutesAgo,
  int planned = 60,
  PlanHarness? on,
}) async {
  final h = on ?? todayHarness();
  final task = await seedEssay(tester, h);
  final id = await runningSession(
    tester,
    h,
    task,
    minutesAgo: minutesAgo,
    minutes: planned,
  );
  await pumpToday(tester, h);
  return (h, id);
}

void main() {
  group('asked when Today opens', () {
    testWidgets('+59 minutes: nothing is asked', (tester) async {
      await _running(tester, minutesAgo: 119);
      expect(find.text('Still studying Essay?'), findsNothing);
      expect(find.text('Studying Essay'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('+60 minutes exactly: still nothing', (tester) async {
      await _running(tester, minutesAgo: 120);
      expect(find.text('Still studying Essay?'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('+61 minutes: the dialog, with the planned minutes prefilled', (
      tester,
    ) async {
      await _running(tester, minutesAgo: 121);
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsOneWidget);
      expect(
        find.text(
          "You've had it open for 2 h 1 m. "
          'How long did you actually study?',
        ),
        findsOneWidget,
      );
      expect(fieldText(tester), '60');
    }, variant: bothPlatforms);

    testWidgets('Save records the minutes typed and completes the session', (
      tester,
    ) async {
      final (h, id) = await _running(tester, minutesAgo: 121);
      await settleUi(tester);
      await typeMinutes(tester, '45');
      await tapAndSettle(tester, find.text('Save'));
      expect(find.text('Still studying Essay?'), findsNothing);
      final s = await stored(tester, h, id);
      expect((s.status, s.actualMinutes), (SessionStatus.completed, 45));
    }, variant: bothPlatforms);

    testWidgets('Keep studying leaves the session alone and is not asked '
        'again while Today stays open', (tester) async {
      final (h, id) = await _running(tester, minutesAgo: 121);
      await settleUi(tester);
      await tapAndSettle(tester, find.text('Keep studying'));
      expect(find.text('Still studying Essay?'), findsNothing);
      expect((await stored(tester, h, id)).status, SessionStatus.active);
      await elapse(tester, h, const Duration(minutes: 5));
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('out of range minutes are refused inside the dialog', (
      tester,
    ) async {
      final (h, id) = await _running(tester, minutesAgo: 121);
      await settleUi(tester);
      await typeMinutes(tester, '1441');
      await tapAndSettle(tester, find.text('Save'));
      expect(find.text('Enter minutes from 0 to 1440.'), findsOneWidget);
      expect((await stored(tester, h, id)).status, SessionStatus.active);
      await typeMinutes(tester, '0');
      await tapAndSettle(tester, find.text('Save'));
      expect((await stored(tester, h, id)).actualMinutes, 0);
    }, variant: bothPlatforms);

    testWidgets('a paused session is never asked, however long ago', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          9,
          0,
          status: SessionStatus.paused,
          startedAt: h.now.subtract(const Duration(hours: 6)),
          accumulatedSeconds: 600,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('Paused: Essay'), findsOneWidget);
      expect(find.textContaining('Still studying'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('asked when the line is crossed or Complete is tapped', () {
    testWidgets('a session crossing +60 minutes while Today is open asks by '
        'itself', (tester) async {
      final (h, _) = await _running(tester, minutesAgo: 120);
      expect(find.text('Still studying Essay?'), findsNothing);
      h.advance(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Complete at +59 opens the sheet with the elapsed minutes', (
      tester,
    ) async {
      await _running(tester, minutesAgo: 119);
      await tapAndSettle(tester, blockText('Complete'));
      expect(find.text('How long did you study?'), findsWidgets);
      expect(fieldText(tester), '119');
      expect(find.text('Still studying Essay?'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('Complete after Keep studying at +61 asks again, prefilled '
        'with the plan', (tester) async {
      await _running(tester, minutesAgo: 121);
      await settleUi(tester);
      await tapAndSettle(tester, find.text('Keep studying'));
      await tapAndSettle(tester, blockText('Complete'));
      expect(find.text('Still studying Essay?'), findsOneWidget);
      expect(fieldText(tester), '60');
      expect(find.text('How long did you study?'), findsNothing);
    }, variant: bothPlatforms);
  });

  // A restart keeps only the stored columns (file reopening is covered at the
  // service level in test/features/sessions/session_restart_test.dart; a file
  // database cannot be driven from a widget test's fake-async zone). So each
  // case stores the columns a run leaves behind, then opens Today at the later
  // time with nothing else carried over.
  group('after a restart (only the stored columns, a later clock)', () {
    testWidgets('active: elapsed time derives from the stored start', (
      tester,
    ) async {
      final h = todayHarness(now: '2026-10-13 07:03');
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 3);
      await pumpToday(tester, h);
      expect(find.text('Studying Essay'), findsOneWidget);
      expect(find.text('3:00 of 1 h · Biology'), findsOneWidget);
      expect(find.text('Still studying Essay?'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('paused: the studied time is kept and does not grow', (
      tester,
    ) async {
      final h = todayHarness(now: '2026-10-13 09:00');
      final task = await seedEssay(tester, h);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          15,
          0,
          status: SessionStatus.paused,
          startedAt: h.instant('2026-10-13', 15),
          accumulatedSeconds: 240,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('Paused: Essay'), findsOneWidget);
      expect(find.text('4:00 so far · Biology'), findsOneWidget);
      expect(find.textContaining('Still studying'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('+61 minutes: asked on opening', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 121);
      await pumpToday(tester, h);
      await settleUi(tester);
      expect(find.text('Still studying Essay?'), findsOneWidget);
      expect(fieldText(tester), '60');
    }, variant: bothPlatforms);

    testWidgets('+59 minutes: no question', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 119);
      await pumpToday(tester, h);
      await settleUi(tester);
      expect(find.text('Studying Essay'), findsOneWidget);
      expect(find.text('Still studying Essay?'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('clock moved back 10 minutes: elapsed never goes negative', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task, minutesAgo: 5);
      await pumpToday(tester, h);
      expect(find.text('5:00 of 1 h · Biology'), findsOneWidget);
      h.advance(const Duration(minutes: -10));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('0:00 of 1 h · Biology'), findsOneWidget);
      expect(find.text('Still studying Essay?'), findsNothing);
    }, variant: bothPlatforms);
  });
}
