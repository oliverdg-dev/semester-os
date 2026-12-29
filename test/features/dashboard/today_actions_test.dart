import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/plan_harness.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The buttons of Today change sessions through the service: start, pause,
/// resume, complete and skip, with the Complete and Skip sheets. "Now" is Tue
/// 13 Oct 2026, 15:00 in Manila.

Future<({PlanHarness h, String task})> _open(WidgetTester tester) async {
  final h = todayHarness();
  final task = await seedEssay(tester, h);
  return (h: h, task: task);
}

void main() {
  group('the lifecycle through the buttons', () {
    testWidgets('start, pause, resume, complete: each step shows and is '
        'stored, and the elapsed time follows the clock', (tester) async {
      final (:h, :task) = await _open(tester);
      final session = await seed(
        tester,
        () => h.addSession(task, '2026-10-13', 15, 30),
      );
      await pumpToday(tester, h, settle: true);

      await tapAndSettle(tester, find.text('Start now'));
      expect(find.text('Studying Essay'), findsOneWidget);
      expect(find.text('0 m of 1 h · Biology'), findsOneWidget);
      var s = await stored(tester, h, session.id);
      expect(s.status, SessionStatus.active);
      expect(s.startedAt, h.now);
      final taskRow = await tester.runAsync(() => h.tasks.find(task));
      expect(taskRow!.status, TaskStatus.inProgress);

      await elapse(tester, h, const Duration(minutes: 2));
      expect(find.text('2 m of 1 h · Biology'), findsOneWidget);

      await tapAndSettle(tester, blockText('Pause'));
      expect(find.text('Paused: Essay'), findsOneWidget);
      expect(find.text('2 m so far · Biology'), findsOneWidget);
      s = await stored(tester, h, session.id);
      expect(s.status, SessionStatus.paused);
      expect(s.accumulatedSeconds, 120);

      // A paused session does not run: ten minutes later it still reads 2:00.
      h.advance(const Duration(minutes: 10));
      await tester.pump(const Duration(minutes: 10));
      expect(find.text('2 m so far · Biology'), findsOneWidget);

      await tapAndSettle(tester, blockText('Resume'));
      expect(find.text('Studying Essay'), findsOneWidget);
      expect(find.text('2 m of 1 h · Biology'), findsOneWidget);
      await elapse(tester, h, const Duration(seconds: 30));
      expect(find.text('2 m of 1 h · Biology'), findsOneWidget);

      await tapAndSettle(tester, blockText('Complete'));
      expect(find.text('How long did you study?'), findsWidgets);
      expect(fieldText(tester), '3', reason: '150 s rounds to 3 minutes');
      await tapAndSettle(tester, saveButton());
      expect(find.text('How long did you study?'), findsNothing);
      s = await stored(tester, h, session.id);
      expect(s.status, SessionStatus.completed);
      expect(s.actualMinutes, 3);
      expect(find.text("Today's plan is done"), findsOneWidget);
      expect(find.text('3 m studied today'), findsWidgets);
    }, variant: bothPlatforms);
  });

  group('the Complete sheet', () {
    Future<(PlanHarness, String)> running(
      WidgetTester tester, {
      int minutesAgo = 25,
      int planned = 60,
    }) async {
      final (:h, :task) = await _open(tester);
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

    Future<void> openSheet(WidgetTester tester) async {
      await tapAndSettle(tester, blockText('Complete'));
      expect(find.text('How long did you study?'), findsWidgets);
    }

    testWidgets('prefilled with the elapsed minutes; Save records them', (
      tester,
    ) async {
      final (h, id) = await running(tester);
      await openSheet(tester);
      expect(fieldText(tester), '25');
      await tapAndSettle(tester, saveButton());
      final s = await stored(tester, h, id);
      expect((s.status, s.actualMinutes), (SessionStatus.completed, 25));
    }, variant: bothPlatforms);

    testWidgets('zero minutes is a valid answer', (tester) async {
      final (h, id) = await running(tester);
      await openSheet(tester);
      await typeMinutes(tester, '0');
      await tapAndSettle(tester, saveButton());
      final s = await stored(tester, h, id);
      expect((s.status, s.actualMinutes), (SessionStatus.completed, 0));
    }, variant: bothPlatforms);

    testWidgets('more than planned is kept as typed', (tester) async {
      final (h, id) = await running(tester, planned: 30);
      await openSheet(tester);
      await typeMinutes(tester, '95');
      await tapAndSettle(tester, saveButton());
      expect((await stored(tester, h, id)).actualMinutes, 95);
    }, variant: bothPlatforms);

    testWidgets('1440 minutes (the limit) saves', (tester) async {
      final (h, id) = await running(tester);
      await openSheet(tester);
      await typeMinutes(tester, '1440');
      await tapAndSettle(tester, saveButton());
      expect((await stored(tester, h, id)).actualMinutes, 1440);
    }, variant: bothPlatforms);

    testWidgets('1441 minutes is refused under the field and nothing is '
        'written', (tester) async {
      final (h, id) = await running(tester);
      await openSheet(tester);
      await typeMinutes(tester, '1441');
      await tapAndSettle(tester, saveButton());
      expect(find.text('Enter minutes from 0 to 1440.'), findsOneWidget);
      expect(find.text('How long did you study?'), findsWidgets);
      expect((await stored(tester, h, id)).status, SessionStatus.active);
      // Fixing the value saves.
      await typeMinutes(tester, '40');
      expect(find.text('Enter minutes from 0 to 1440.'), findsNothing);
      await tapAndSettle(tester, saveButton());
      expect((await stored(tester, h, id)).actualMinutes, 40);
    }, variant: bothPlatforms);

    testWidgets('empty, text and negative are refused', (tester) async {
      final (h, id) = await running(tester);
      await openSheet(tester);
      for (final bad in ['', 'abc', '-5', '1.5']) {
        await typeMinutes(tester, bad);
        await tapAndSettle(tester, saveButton());
        expect(
          find.text('Enter minutes from 0 to 1440.'),
          findsOneWidget,
          reason: 'input "$bad"',
        );
      }
      expect((await stored(tester, h, id)).status, SessionStatus.active);
    }, variant: bothPlatforms);

    testWidgets('Cancel closes the sheet and changes nothing', (tester) async {
      final (h, id) = await running(tester);
      await openSheet(tester);
      await tapAndSettle(tester, find.text('Cancel').last);
      expect(find.text('How long did you study?'), findsNothing);
      expect((await stored(tester, h, id)).status, SessionStatus.active);
      expect(find.text('Studying Essay'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a paused session completes from the same sheet', (
      tester,
    ) async {
      final (:h, :task) = await _open(tester);
      final s = await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          14,
          30,
          status: SessionStatus.paused,
          startedAt: h.now.subtract(const Duration(minutes: 30)),
          accumulatedSeconds: 1500,
        ),
      );
      await pumpToday(tester, h, settle: true);
      await tapAndSettle(tester, blockText('Complete'));
      expect(fieldText(tester), '25');
      await tapAndSettle(tester, saveButton());
      expect((await stored(tester, h, s.id)).actualMinutes, 25);
    }, variant: bothPlatforms);
  });

  group('the Skip sheet', () {
    Future<(PlanHarness, String, String)> paused(
      WidgetTester tester, {
      int studiedSeconds = 600,
    }) async {
      final (:h, :task) = await _open(tester);
      final upcoming = await seed(
        tester,
        () => h.addSession(task, '2026-10-13', 19, 0),
      );
      final s = await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          14,
          30,
          status: SessionStatus.paused,
          startedAt: h.now.subtract(const Duration(minutes: 30)),
          accumulatedSeconds: studiedSeconds,
        ),
      );
      await pumpToday(tester, h, settle: true);
      return (h, s.id, upcoming.id);
    }

    testWidgets('"Didn\'t start" skips and raises the banner; no other session '
        'changes until Accept', (tester) async {
      final (h, id, other) = await paused(tester, studiedSeconds: 0);
      expect(find.text('Your plan needs attention'), findsNothing);
      final before = await stored(tester, h, other);

      await openSkip(tester);
      expect(find.text('Skip this session?'), findsWidgets);
      expect(find.text("Didn't start"), findsOneWidget);
      expect(find.text('Studied some'), findsOneWidget);
      await tapAndSettle(tester, saveButton('Skip session'));

      final s = await stored(tester, h, id);
      expect((s.status, s.actualMinutes), (SessionStatus.skipped, 0));
      expect(find.text('Your plan needs attention'), findsOneWidget);
      expect(find.text('Update plan'), findsOneWidget);
      // The other planned session is exactly as it was.
      final after = await stored(tester, h, other);
      expect(after.plannedStart, before.plannedStart);
      expect(after.plannedEnd, before.plannedEnd);
      expect(after.status, SessionStatus.planned);
      expect(after.updatedAt, before.updatedAt);
    }, variant: bothPlatforms);

    testWidgets('"Studied some" asks for minutes, prefilled with what ran; '
        'they count as studied', (tester) async {
      final (h, id, _) = await paused(tester, studiedSeconds: 600);
      await openSkip(tester);
      // Ten minutes ran, so "Studied some" is the default with 10.
      expect(fieldText(tester), '10');
      await typeMinutes(tester, '20');
      await tapAndSettle(tester, saveButton('Skip session'));
      final s = await stored(tester, h, id);
      expect((s.status, s.actualMinutes), (SessionStatus.skipped, 20));
      expect(find.text('20 m of 1 h studied today'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('"Studied some" with 0 or 1441 minutes is refused', (
      tester,
    ) async {
      final (h, id, _) = await paused(tester, studiedSeconds: 600);
      await openSkip(tester);
      for (final bad in ['0', '1441', '']) {
        await typeMinutes(tester, bad);
        await tapAndSettle(tester, saveButton('Skip session'));
        expect(
          find.text('Enter minutes from 1 to 1440.'),
          findsOneWidget,
          reason: 'input "$bad"',
        );
      }
      expect((await stored(tester, h, id)).status, SessionStatus.paused);
      await typeMinutes(tester, '1440');
      await tapAndSettle(tester, saveButton('Skip session'));
      expect((await stored(tester, h, id)).actualMinutes, 1440);
    }, variant: bothPlatforms);

    testWidgets(
      'switching to "Didn\'t start" hides the field and skips with 0',
      (tester) async {
        final (h, id, _) = await paused(tester, studiedSeconds: 600);
        await openSkip(tester);
        await tapAndSettle(tester, find.text("Didn't start"));
        expect(find.byType(EditableText), findsNothing);
        await tapAndSettle(tester, saveButton('Skip session'));
        expect((await stored(tester, h, id)).actualMinutes, 0);
      },
      variant: bothPlatforms,
    );

    testWidgets('Cancel leaves the session paused', (tester) async {
      final (h, id, _) = await paused(tester);
      await openSkip(tester);
      await tapAndSettle(tester, find.text('Cancel').last);
      expect((await stored(tester, h, id)).status, SessionStatus.paused);
      expect(find.text('Your plan needs attention'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('a session that is already live', () {
    Future<(PlanHarness, String, String)> staleStart(
      WidgetTester tester, {
      int liveMinutesAgo = 10,
    }) async {
      final (:h, :task) = await _open(tester);
      final other = await seed(
        tester,
        () => h.addTask('Reading', estimate: 60, date: '2026-10-15'),
      );
      final next = await seed(
        tester,
        () => h.addSession(task, '2026-10-13', 18, 0),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('Start now'), findsOneWidget);
      // Another session goes live behind the screen; the tap lands on the
      // button the student still sees.
      final liveId = await tester.runAsync(() async {
        final started = h.now.subtract(Duration(minutes: liveMinutesAgo));
        return (await h.sessions.create(
          NewStudySession(
            taskId: other.id,
            plannedStart: started,
            plannedEnd: started.add(const Duration(minutes: 60)),
            status: SessionStatus.active,
            startedAt: started,
            segmentStartedAt: started,
          ),
        )).id;
      });
      await tester.tap(find.text('Start now'));
      await settleUi(tester);
      return (h, liveId!, next.id);
    }

    testWidgets('the prompt names the task and offers three choices', (
      tester,
    ) async {
      await staleStart(tester);
      expect(
        find.text(
          "You're already studying Reading. Pause it or finish it first.",
        ),
        findsOneWidget,
      );
      expect(find.text('Pause and switch'), findsOneWidget);
      expect(find.text('Finish and switch'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Cancel changes nothing', (tester) async {
      final (h, live, next) = await staleStart(tester);
      await tapAndSettle(tester, find.text('Cancel'));
      expect((await stored(tester, h, live)).status, SessionStatus.active);
      expect((await stored(tester, h, next)).status, SessionStatus.planned);
      expect(find.text('Studying Reading'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Pause and switch parks the old session and starts the new '
        'one', (tester) async {
      final (h, live, next) = await staleStart(tester);
      await tapAndSettle(tester, find.text('Pause and switch'));
      final old = await stored(tester, h, live);
      expect(old.status, SessionStatus.planned);
      expect(old.isPinned, isTrue);
      expect(old.isParked, isTrue);
      expect(old.accumulatedSeconds, 600);
      expect((await stored(tester, h, next)).status, SessionStatus.active);
      expect(find.text('Studying Essay'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Finish and switch completes the old session with its '
        'elapsed minutes', (tester) async {
      final (h, live, next) = await staleStart(tester);
      await tapAndSettle(tester, find.text('Finish and switch'));
      final old = await stored(tester, h, live);
      expect((old.status, old.actualMinutes), (SessionStatus.completed, 10));
      expect((await stored(tester, h, next)).status, SessionStatus.active);
    }, variant: bothPlatforms);

    testWidgets('Finish and switch with a session far past its plan asks for '
        'its minutes first', (tester) async {
      final (h, live, next) = await staleStart(tester, liveMinutesAgo: 130);
      await tapAndSettle(tester, find.text('Finish and switch'));
      expect(find.text('Still studying Reading?'), findsOneWidget);
      expect(fieldText(tester), '60', reason: 'the planned duration');
      await tester.tap(find.text('Save'));
      await settleUi(tester);
      final old = await stored(tester, h, live);
      expect((old.status, old.actualMinutes), (SessionStatus.completed, 60));
      expect((await stored(tester, h, next)).status, SessionStatus.active);
    }, variant: bothPlatforms);
  });

  group(
    'a parked session past its end (planned, pinned, studied time kept)',
    () {
      // 13:00 to 14:00 planned, 10 minutes studied, switched away from; it is
      // 15:00, so the end passed an hour ago.
      Future<(PlanHarness, String)> open(WidgetTester tester) async {
        final (:h, :task) = await _open(tester);
        final s = await seed(
          tester,
          () => h.addSession(
            task,
            '2026-10-13',
            13,
            0,
            pinned: true,
            startedAt: h.instant('2026-10-13', 13),
            accumulatedSeconds: 600,
          ),
        );
        await pumpToday(tester, h, settle: true);
        return (h, s.id);
      }

      testWidgets('it reads as a paused session everywhere, never Missed', (
        tester,
      ) async {
        await open(tester);
        expect(find.text('Paused: Essay'), findsOneWidget);
        expect(find.text('10 m so far · Biology'), findsOneWidget);
        expect(blockWidget(AppButtonKind.filled, 'Resume'), findsOneWidget);
        expect(blockWidget(AppButtonKind.text, 'Complete'), findsOneWidget);
        expect(blockWidget(AppButtonKind.text, 'More'), findsOneWidget);
        // The row and the progress line agree with the block.
        expect(find.text('Paused'), findsOneWidget);
        expect(find.text('Missed'), findsNothing);
        expect(find.text('A session slipped by'), findsNothing);
        // Past its end it counts by what was studied, as on the Plan.
        expect(find.text('10 m of 10 m studied today'), findsOneWidget);
      }, variant: bothPlatforms);

      testWidgets('Resume continues it: active, the studied time kept', (
        tester,
      ) async {
        final (h, id) = await open(tester);
        await tapAndSettle(tester, blockText('Resume'));
        expect(find.text('Studying Essay'), findsOneWidget);
        expect(find.text('10 m of 1 h · Biology'), findsOneWidget);
        final s = await stored(tester, h, id);
        expect(s.status, SessionStatus.active);
        expect(s.accumulatedSeconds, 600);
        await elapse(tester, h, const Duration(seconds: 30));
        expect(find.text('10 m of 1 h · Biology'), findsOneWidget);
      }, variant: bothPlatforms);

      testWidgets('Complete records the studied minutes, prefilled', (
        tester,
      ) async {
        final (h, id) = await open(tester);
        await tapAndSettle(tester, blockText('Complete'));
        expect(fieldText(tester), '10');
        await typeMinutes(tester, '12');
        await tapAndSettle(tester, saveButton());
        final s = await stored(tester, h, id);
        expect((s.status, s.actualMinutes), (SessionStatus.completed, 12));
        expect(find.text('12 m of 1 h studied today'), findsOneWidget);
      }, variant: bothPlatforms);

      testWidgets('Skip records "Studied some", prefilled, and raises the '
          'banner', (tester) async {
        final (h, id) = await open(tester);
        await openSkip(tester);
        expect(fieldText(tester), '10');
        await tapAndSettle(tester, saveButton('Skip session'));
        final s = await stored(tester, h, id);
        expect((s.status, s.actualMinutes), (SessionStatus.skipped, 10));
        // Nothing is left planned: the banner asks for a plan.
        expect(find.text('Not planned yet'), findsOneWidget);
      }, variant: bothPlatforms);

      testWidgets('with two missed sessions beside it: still the paused block, '
          'the two stay Missed', (tester) async {
        final (:h, :task) = await _open(tester);
        await seed(tester, () async {
          await h.addSession(task, '2026-10-13', 8, 0, minutes: 30);
          await h.addSession(task, '2026-10-13', 9, 0, minutes: 30);
          await h.addSession(
            task,
            '2026-10-13',
            13,
            0,
            pinned: true,
            startedAt: h.instant('2026-10-13', 13),
            accumulatedSeconds: 600,
          );
        });
        await pumpToday(tester, h, settle: true);
        expect(find.text('Paused: Essay'), findsOneWidget);
        expect(find.text('A few sessions slipped by'), findsNothing);
        expect(find.text('Missed'), findsNWidgets(2));
        expect(find.text('Paused'), findsOneWidget);
      }, variant: bothPlatforms);
    },
  );
}
