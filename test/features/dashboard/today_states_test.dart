import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/availability/presentation/study_times_screen.dart';
import 'package:semester_os/features/tasks/presentation/quick_add_sheet.dart';

import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The eight next-action states and what decides between them (UX_FLOWS §3).
/// "Now" is Tue 13 Oct 2026, 15:00 in Manila. Exactly one filled button leads
/// every state.
void expectOnePrimary(WidgetTester tester, String label) {
  expect(appButtons(AppButtonKind.filled), findsOneWidget);
  expect(appButton(AppButtonKind.filled, label), findsOneWidget);
}

void main() {
  group('the eight states', () {
    testWidgets(
      'no tasks: Add your first deadline, Quick add opens quick add',
      (tester) async {
        final h = todayHarness();
        await pumpToday(tester, h, settle: true);
        expect(find.text('Add your first deadline'), findsOneWidget);
        expect(find.text('SemesterOS plans the rest.'), findsOneWidget);
        expectOnePrimary(tester, 'Quick add');
        expect(find.text('No sessions planned yet'), findsNothing);
        await tester.tap(appButton(AppButtonKind.filled, 'Quick add'));
        await tester.pumpAndSettle();
        expect(find.byType(QuickAddForm), findsOneWidget);
      },
      variant: bothPlatforms,
    );

    testWidgets('no study times: When can you study?, Set study times opens '
        'the editor', (tester) async {
      final h = todayHarness();
      await seedEssay(tester, h, studyTimes: false);
      await pumpToday(tester, h, settle: true);
      expect(find.text('When can you study?'), findsOneWidget);
      expect(find.text('Set your study times to get a plan.'), findsOneWidget);
      expectOnePrimary(tester, 'Set study times');
      expect(find.text('No sessions planned yet'), findsNothing);
      await tester.tap(appButton(AppButtonKind.filled, 'Set study times'));
      await tester.pumpAndSettle();
      expect(find.byType(StudyTimesScreen), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('open tasks and nothing planned: names the deadline, Study now '
        'primary, Open Plan opens the Plan tab', (tester) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      await pumpToday(tester, h, settle: true);
      expect(find.text('No sessions planned yet'), findsOneWidget);
      expect(find.text('Next deadline: Essay'), findsOneWidget);
      expect(find.text('Fri 16 Oct · in 3 days'), findsOneWidget);
      expectOnePrimary(tester, 'Study now');
      expect(find.text('Open Plan'), findsOneWidget);
      await tester.tap(find.text('Open Plan'));
      await tester.pumpAndSettle();
      expect(find.text('No plan yet'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('next session later today: Next, time, length, subject, Start '
        'now, and Details beside it', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('18:00 · 1 h · Biology'), findsOneWidget);
      expectOnePrimary(tester, 'Start now');
      expect(blockWidget(AppButtonKind.text, 'Details'), findsOneWidget);
      expect(find.text('No sessions planned yet'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('session active: Studying, elapsed of planned, Pause primary, '
        'Complete beside it', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final started = h.now.subtract(const Duration(minutes: 5));
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          14,
          55,
          status: SessionStatus.active,
          startedAt: started,
          segmentStartedAt: started,
        ),
      );
      await pumpToday(tester, h);
      expect(find.text('Studying Essay'), findsOneWidget);
      expect(find.text('5 m of 1 h · Biology'), findsOneWidget);
      expectOnePrimary(tester, 'Pause');
      expect(blockWidget(AppButtonKind.text, 'Complete'), findsOneWidget);
      expect(blockText('More'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('session paused: Paused, elapsed so far, Resume primary, '
        'Complete and Skip', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          14,
          30,
          status: SessionStatus.paused,
          startedAt: h.now.subtract(const Duration(minutes: 30)),
          accumulatedSeconds: 754,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('Paused: Essay'), findsOneWidget);
      expect(find.text('12 m so far · Biology'), findsOneWidget);
      expectOnePrimary(tester, 'Resume');
      expect(blockWidget(AppButtonKind.text, 'Complete'), findsOneWidget);
      expect(blockWidget(AppButtonKind.text, 'More'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('one session slipped by and nothing upcoming: Re-plan', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-13', 9, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('A session slipped by'), findsOneWidget);
      expect(find.text("Let's find a new time."), findsOneWidget);
      expectOnePrimary(tester, 'Re-plan');
      expect(find.text('A few sessions slipped by'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('today is done: the studied time and Plan tomorrow', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final at = h.instant('2026-10-13', 9);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          9,
          0,
          status: SessionStatus.completed,
          startedAt: at,
          endedAt: at.add(const Duration(minutes: 50)),
          actualMinutes: 50,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text("Today's plan is done"), findsOneWidget);
      expect(find.text('50 m studied today'), findsOneWidget);
      expectOnePrimary(tester, 'Plan tomorrow');
    }, variant: bothPlatforms);

    testWidgets('welcome back: two missed sessions are one summary', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(task, '2026-10-13', 9, 0);
        await h.addSession(task, '2026-10-13', 11, 0);
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('A few sessions slipped by'), findsOneWidget);
      expect(find.text("Let's re-plan from today."), findsOneWidget);
      expectOnePrimary(tester, 'Re-plan');
      expect(find.text('A session slipped by'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('precedence when several apply', () {
    testWidgets('a paused session beats a missed one', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(task, '2026-10-13', 9, 0);
        await h.addSession(
          task,
          '2026-10-13',
          14,
          30,
          status: SessionStatus.paused,
          startedAt: h.now.subtract(const Duration(minutes: 30)),
          accumulatedSeconds: 600,
        );
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('Paused: Essay'), findsOneWidget);
      expect(find.text('A session slipped by'), findsNothing);
      expectOnePrimary(tester, 'Resume');
    }, variant: bothPlatforms);

    testWidgets('a paused session beats a few missed ones', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(task, '2026-10-13', 9, 0);
        await h.addSession(task, '2026-10-13', 11, 0);
        await h.addSession(
          task,
          '2026-10-13',
          14,
          30,
          status: SessionStatus.paused,
          startedAt: h.now.subtract(const Duration(minutes: 30)),
          accumulatedSeconds: 600,
        );
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('Paused: Essay'), findsOneWidget);
      expect(find.text('A few sessions slipped by'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('no study times but sessions exist: the sessions lead', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h, studyTimes: false);
      await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('When can you study?'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('no study times and a missed session: set study times, not '
        'a Re-plan that cannot plan', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h, studyTimes: false);
      await seed(tester, () => h.addSession(task, '2026-10-13', 9, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('When can you study?'), findsOneWidget);
      expect(find.text('Re-plan'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a welcome back beats the next session', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(task, '2026-10-13', 9, 0);
        await h.addSession(task, '2026-10-13', 11, 0);
        await h.addSession(task, '2026-10-13', 18, 0);
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('A few sessions slipped by'), findsOneWidget);
      expect(find.text('Next: Essay'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('one missed and one upcoming: the upcoming leads and the '
        'missed one is only in the list', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(task, '2026-10-13', 9, 0);
        await h.addSession(task, '2026-10-13', 18, 0);
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('A session slipped by'), findsNothing);
      expect(find.text('Missed'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a live session beats no open task', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final started = h.now.subtract(const Duration(minutes: 5));
      await seed(tester, () async {
        await h.addSession(
          task,
          '2026-10-13',
          14,
          55,
          status: SessionStatus.active,
          startedAt: started,
          segmentStartedAt: started,
        );
        await h.tasks.complete(task);
      });
      await pumpToday(tester, h);
      expect(find.text('Studying Essay'), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
