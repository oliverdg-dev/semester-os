import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';
import 'package:semester_os/features/sessions/domain/study_now.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/plan_harness.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// Counts writes and can fail them, so a double tap and a failing action show
/// in what the repository was asked to do.
class _Spy extends StudySessionRepository {
  _Spy(super.db, {required super.clock});

  final calls = <String>[];
  bool failPause = false;
  bool failStart = false;
  bool failResume = false;
  bool failComplete = false;
  bool failSkip = false;
  bool failStudyNow = false;

  @override
  Future<StudySession> start(
    String id, {
    SwitchMode? switchMode,
    int? finishedMinutes,
    EffortJudged? onEffort,
  }) {
    calls.add('start');
    if (failStart) throw const DatabaseWriteFailure();
    return super.start(
      id,
      switchMode: switchMode,
      finishedMinutes: finishedMinutes,
      onEffort: onEffort,
    );
  }

  @override
  Future<StudySession> pause(String id) {
    calls.add('pause');
    if (failPause) throw const DatabaseWriteFailure();
    return super.pause(id);
  }

  @override
  Future<StudySession> resume(String id) {
    calls.add('resume');
    if (failResume) throw const DatabaseWriteFailure();
    return super.resume(id);
  }

  @override
  Future<StudySession> complete(
    String id, {
    int? actualMinutes,
    EffortJudged? onEffort,
  }) {
    calls.add('complete');
    if (failComplete) throw const DatabaseWriteFailure();
    return super.complete(id, actualMinutes: actualMinutes, onEffort: onEffort);
  }

  @override
  Future<StudySession> skip(
    String id, {
    int actualMinutes = 0,
    EffortJudged? onEffort,
  }) {
    calls.add('skip');
    if (failSkip) throw const DatabaseWriteFailure();
    return super.skip(id, actualMinutes: actualMinutes, onEffort: onEffort);
  }

  @override
  Future<StudyNowResult> studyNow({
    required String taskId,
    required DateTime start,
    required DateTime end,
    SwitchMode? switchMode,
    int? finishedMinutes,
    EffortJudged? onEffort,
  }) {
    calls.add('studyNow');
    if (failStudyNow) throw const DatabaseWriteFailure();
    return super.studyNow(
      taskId: taskId,
      start: start,
      end: end,
      switchMode: switchMode,
      finishedMinutes: finishedMinutes,
      onEffort: onEffort,
    );
  }
}

Future<_Spy> _pump(
  WidgetTester tester,
  PlanHarness h, {
  bool settle = true,
}) async {
  final spy = _Spy(h.db, clock: h.clock);
  await pumpToday(
    tester,
    h,
    settle: settle,
    overrides: [studySessionRepositoryProvider.overrideWithValue(spy)],
  );
  return spy;
}

void main() {
  group('a double tap writes once', () {
    testWidgets('Start now', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
      final spy = await _pump(tester, h);
      final button = find.text('Start now');
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await settleUi(tester);
      expect(spy.calls, ['start']);
    }, variant: bothPlatforms);

    testWidgets('Study now', (tester) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      final spy = await _pump(tester, h);
      final button = find.text('Study now');
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await settleUi(tester);
      expect(spy.calls, ['studyNow']);
    }, variant: bothPlatforms);

    testWidgets('Pause, then Resume', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      final spy = await _pump(tester, h, settle: false);
      await tester.tap(blockText('Pause'));
      await tester.tap(blockText('Pause'), warnIfMissed: false);
      await settleUi(tester);
      expect(spy.calls, ['pause']);
      await tester.tap(blockText('Resume'));
      await tester.tap(blockText('Resume'), warnIfMissed: false);
      await settleUi(tester);
      expect(spy.calls, ['pause', 'resume']);
    }, variant: bothPlatforms);

    testWidgets('Complete saves once even when Save is tapped twice', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      final spy = await _pump(tester, h, settle: false);
      await tapAndSettle(tester, blockText('Complete'));
      await tester.tap(saveButton());
      await tester.tap(saveButton(), warnIfMissed: false);
      await settleUi(tester);
      expect(spy.calls, ['complete']);
    }, variant: bothPlatforms);

    testWidgets('Skip saves once even when Skip session is tapped twice', (
      tester,
    ) async {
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
          startedAt: h.now,
          accumulatedSeconds: 0,
        ),
      );
      final spy = await _pump(tester, h);
      await openSkip(tester);
      await tester.tap(saveButton('Skip session'));
      await tester.tap(saveButton('Skip session'), warnIfMissed: false);
      await settleUi(tester);
      expect(spy.calls, ['skip']);
    }, variant: bothPlatforms);
  });

  group('a failing action', () {
    testWidgets('Pause: the message carries its code and the session keeps '
        'running', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await runningSession(tester, h, task);
      final spy = await _pump(tester, h, settle: false);
      spy.failPause = true;
      await tapAndSettle(tester, blockText('Pause'));
      expect(
        find.text("Couldn't save. Nothing was changed. (SEM-DB-003)"),
        findsOneWidget,
      );
      expect(find.text('Studying Essay'), findsOneWidget);
      expect((await stored(tester, h, id)).status, SessionStatus.active);
      // The button works again once the cause is gone.
      spy.failPause = false;
      await tapAndSettle(tester, blockText('Pause'));
      expect((await stored(tester, h, id)).status, SessionStatus.paused);
    }, variant: bothPlatforms);
  });

  group('a failing action keeps everything and shows its code', () {
    const message = "Couldn't save. Nothing was changed. (SEM-DB-003)";

    testWidgets('Start now: the session stays planned', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final s = await seed(
        tester,
        () => h.addSession(task, '2026-10-13', 18, 0),
      );
      final spy = await _pump(tester, h);
      spy.failStart = true;
      await tapAndSettle(tester, find.text('Start now'));
      expect(find.text(message), findsOneWidget);
      expect((await stored(tester, h, s.id)).status, SessionStatus.planned);
      expect(find.text('Next: Essay'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Study now: nothing is created', (tester) async {
      final h = todayHarness();
      await seedEssay(tester, h);
      final spy = await _pump(tester, h);
      spy.failStudyNow = true;
      await tapAndSettle(tester, find.text('Study now'));
      expect(find.text(message), findsOneWidget);
      expect(await tester.runAsync(() => h.sessions.listAll()), isEmpty);
      expect(find.text('No sessions planned yet'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Resume: the session stays paused', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final s = await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          14,
          30,
          status: SessionStatus.paused,
          startedAt: h.now,
          accumulatedSeconds: 120,
        ),
      );
      final spy = await _pump(tester, h);
      spy.failResume = true;
      await tapAndSettle(tester, blockText('Resume'));
      expect(find.text(message), findsOneWidget);
      expect((await stored(tester, h, s.id)).status, SessionStatus.paused);
      expect(find.text('Paused: Essay'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the Complete sheet: code inside the sheet, typed minutes '
        'kept, nothing written, Save works again', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await runningSession(tester, h, task);
      final spy = await _pump(tester, h, settle: false);
      spy.failComplete = true;
      await tapAndSettle(tester, blockText('Complete'));
      await typeMinutes(tester, '37');
      await tapAndSettle(tester, saveButton());
      expect(find.text(message), findsOneWidget);
      expect(find.text('How long did you study?'), findsWidgets);
      expect(fieldText(tester), '37');
      expect((await stored(tester, h, id)).status, SessionStatus.active);
      spy.failComplete = false;
      await tapAndSettle(tester, saveButton());
      final done = await stored(tester, h, id);
      expect((done.status, done.actualMinutes), (SessionStatus.completed, 37));
    }, variant: bothPlatforms);

    testWidgets('the Skip sheet: code inside the sheet, typed minutes kept, '
        'nothing written', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final s = await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          14,
          30,
          status: SessionStatus.paused,
          startedAt: h.now,
          accumulatedSeconds: 600,
        ),
      );
      final spy = await _pump(tester, h);
      spy.failSkip = true;
      await openSkip(tester);
      await typeMinutes(tester, '12');
      await tapAndSettle(tester, saveButton('Skip session'));
      expect(find.text(message), findsOneWidget);
      expect(find.text('Skip this session?'), findsWidgets);
      expect(fieldText(tester), '12');
      expect((await stored(tester, h, s.id)).status, SessionStatus.paused);
      expect(find.text('Your plan needs attention'), findsNothing);
    }, variant: bothPlatforms);
  });

  group('a live session whose task changed under it', () {
    testWidgets('the task is completed: the session still shows by name and '
        'can be finished', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await runningSession(tester, h, task, minutesAgo: 10);
      await _pump(tester, h, settle: false);
      await seed(tester, () => h.tasks.complete(task));
      expect(find.text('Studying Essay'), findsOneWidget);
      expect(find.text('10 m of 1 h · Biology'), findsOneWidget);
      expect(find.text('Add your first deadline'), findsNothing);
      await tapAndSettle(tester, blockText('Complete'));
      expect(fieldText(tester), '10');
      await tapAndSettle(tester, saveButton());
      expect((await stored(tester, h, id)).status, SessionStatus.completed);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    testWidgets('the task is deleted: refused while the session is live; '
        'after it is finished the task and its sessions leave Today', (
      tester,
    ) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = await runningSession(tester, h, task, minutesAgo: 10);
      await _pump(tester, h, settle: false);
      // The repository refuses (SEM-SESSION-002) and Today does not change.
      final refused = await tester.runAsync(() async {
        try {
          await h.tasks.delete(task);
          return null;
        } on Object catch (e) {
          return e;
        }
      });
      expect(refused, isA<TaskHasLiveSessionFailure>());
      await settleUi(tester);
      expect(find.text('Studying Essay'), findsOneWidget);

      await tapAndSettle(tester, blockText('Complete'));
      await tapAndSettle(tester, saveButton());
      expect((await stored(tester, h, id)).status, SessionStatus.completed);
      await seed(tester, () => h.tasks.delete(task));
      await settleUi(tester);
      expect(find.text('Add your first deadline'), findsOneWidget);
      expect(find.text("Today's sessions"), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  });

  group('the sheets name their task', () {
    const long =
        'Comparative analysis of cellular respiration in photosynthetic '
        'organisms under prolonged environmental stress';

    testWidgets('Complete and Skip show the title, wrapped when long', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = todayHarness();
      final task = await seedEssay(tester, h, title: long);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          14,
          30,
          status: SessionStatus.paused,
          startedAt: h.now,
          accumulatedSeconds: 600,
        ),
      );
      await _pump(tester, h);
      for (final (button, sheet) in [
        ('Complete', 'How long did you study?'),
        ('More', 'Skip this session?'),
      ]) {
        final before = find.text(long).evaluate().length;
        final target = blockWidget(AppButtonKind.text, button);
        await tester.ensureVisible(target);
        await settleUi(tester);
        await tapAndSettle(tester, target);
        if (button == 'More') {
          await tapAndSettle(tester, find.text('Skip').last);
        }
        expect(find.text(sheet), findsWidgets);
        expect(
          find.text(long).evaluate().length,
          before + 1,
          reason: 'the sheet names its task',
        );
        expect(tester.takeException(), isNull);
        expectNoTruncation(tester);
        await tapAndSettle(tester, find.text('Cancel').last);
      }
    }, variant: bothPlatforms);
  });

  group('Study now', () {
    testWidgets('with nothing planned starts an ad-hoc session that counts as '
        'studied, with no goal', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await _pump(tester, h);
      await tapAndSettle(tester, find.text('Study now'));
      expect(find.text('Studying Essay'), findsOneWidget);
      final live = (await tester.runAsync(() => h.sessions.listAll()))!.single;
      expect(live.taskId, task);
      expect(live.isAdHoc, isTrue);
      expect(live.status, SessionStatus.active);
      expect(live.startedAt, h.now);
      expect(find.text('Your plan needs attention'), findsNothing);
      // Finish it with 25 minutes: studied, but "of 0" is never shown.
      await tapAndSettle(tester, blockText('Complete'));
      await typeMinutes(tester, '25');
      await tapAndSettle(tester, saveButton());
      expect(find.text('25 m studied today'), findsWidgets);
      expect(find.textContaining('of 0'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('over a planned session that appeared meanwhile: that session '
        'is replaced and the plan banner appears', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await _pump(tester, h);
      expect(find.text('Study now'), findsOneWidget);
      // The plan changes behind the screen: a session starts right now.
      final planned = (await tester.runAsync(
        () => h.addSession(task, '2026-10-13', 15, 0),
      ))!;
      await tester.tap(find.text('Study now'));
      await settleUi(tester);
      expect(find.text('Studying Essay'), findsOneWidget);
      expect(find.text('Your plan needs attention'), findsOneWidget);
      final old = await stored(tester, h, planned.id);
      final liveEnd = (await tester.runAsync(() => h.sessions.listAll()))!
          .firstWhere((x) => x.status == SessionStatus.active)
          .plannedEnd;
      // Still planned, but moved clear of the new session.
      expect(old.plannedStart.isBefore(liveEnd), isFalse);
    }, variant: bothPlatforms);

    testWidgets('only overdue tasks: Study now still leads', (tester) async {
      final h = todayHarness(now: '2026-10-20 07:00');
      await seedEssay(tester, h);
      await _pump(tester, h);
      expect(find.text('Study now'), findsOneWidget);
      expect(find.text('1 task is overdue'), findsOneWidget);
      await tapAndSettle(tester, find.text('Study now'));
      expect(find.text('Studying Essay'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('no open tasks: there is nothing to study now', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.tasks.complete(task));
      await _pump(tester, h);
      expect(find.text('Study now'), findsNothing);
      expect(find.text('Add your first deadline'), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
