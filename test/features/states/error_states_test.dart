import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/session_ui.dart';
import '../../support/state_support.dart';
import '../../support/ui_helpers.dart';

/// Every read a screen depends on can fail. The screen then says what
/// happened with the documented code, offers Retry (and "Go to Today" away
/// from Today, ERRORS.md SEM-APP-001), asks the database exactly once more
/// when Retry is tapped, and shows its content again when that works. Never a
/// blank page, never a spinner that does not end.
void main() {
  final retry = appButton(AppButtonKind.filled, 'Retry');
  final goToday = appButton(AppButtonKind.secondary, 'Go to Today');

  /// Fails -> error with code -> Retry asks once more -> [recovered] shows.
  Future<void> failThenRecover(
    WidgetTester tester,
    Flaky flaky, {
    required Finder recovered,
    bool offersToday = true,
    int callsAtStart = 2,
  }) async {
    // A database read opts in to one automatic retry after 200 ms
    // (`databaseReadRetry`); give it time to run and fail again.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(genericMessage), findsOneWidget);
    expect(find.text(genericCode), findsOneWidget);
    expect(retry, findsOneWidget);
    expect(goToday.evaluate().isNotEmpty, offersToday);
    expect(recovered, findsNothing);
    expect(
      flaky.calls,
      callsAtStart,
      reason: 'the first read and its one automatic retry',
    );
    expect(tester.takeException(), isNull);

    flaky.heal();
    await tester.tap(retry);
    await tester.pumpAndSettle();

    expect(flaky.calls, callsAtStart + 1, reason: 'Retry asks exactly once');
    expect(find.text(genericMessage), findsNothing);
    expect(recovered, findsWidgets);
    expect(tester.takeException(), isNull);
  }

  Future<PlanHarness> student(WidgetTester tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await seedStudent(tester, h);
    return h;
  }

  Future<void> pumpWith(
    WidgetTester tester,
    PlanHarness h,
    List<Override> overrides, {
    double width = 400,
    double height = 900,
  }) => pumpApp(
    tester,
    width: width,
    height: height,
    database: h.db,
    clock: h.clock,
    overrides: [...planOverrides(h), ...overrides],
  );

  testWidgets('Today: tasks fail, the error shows its code, Retry recovers', (
    tester,
  ) async {
    final h = await student(tester);
    final flaky = Flaky();
    await pumpWith(tester, h, [flakyTasks(flaky)]);
    // Today never offers to go to Today.
    await failThenRecover(
      tester,
      flaky,
      recovered: find.text('Next deadlines'),
      offersToday: false,
    );
  }, variant: bothPlatforms);

  testWidgets(
    'Today: a failing study-times read is an error too, not a blank page',
    (tester) async {
      final h = await student(tester);
      final flaky = Flaky();
      await pumpWith(tester, h, [flakyWindows(flaky)]);
      await failThenRecover(
        tester,
        flaky,
        recovered: find.text('Next deadlines'),
        offersToday: false,
      );
    },
    variant: bothPlatforms,
  );

  testWidgets('Plan: the error, Retry once, then the page', (tester) async {
    final h = await student(tester);
    final flaky = Flaky();
    await pumpWith(tester, h, [flakyWindows(flaky)]);
    await goToTab(tester, 'Plan');
    // Today (kept alive below the shell) read the windows first.
    await failThenRecover(tester, flaky, recovered: find.text('Generate plan'));
  }, variant: bothPlatforms);

  testWidgets('Plan: "Go to Today" leaves the error for Today', (tester) async {
    final h = await student(tester);
    await pumpWith(tester, h, [flakyTasks(Flaky())]);
    await goToTab(tester, 'Plan');
    await tester.tap(goToday);
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsWidgets);
    expect(find.text(genericMessage), findsOneWidget);
    expect(goToday, findsNothing, reason: 'Today does not offer itself');
  }, variant: bothPlatforms);

  testWidgets('Tasks: the task list fails and recovers', (tester) async {
    final h = await student(tester);
    final flaky = Flaky();
    await pumpWith(tester, h, [flakyTasks(flaky)]);
    await goToTab(tester, 'Tasks');
    await failThenRecover(tester, flaky, recovered: find.text('Essay'));
  }, variant: bothPlatforms);

  testWidgets('Tasks: the subject list fails and recovers', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    final flaky = Flaky(const DatabaseRuntimeCorruptFailure());
    await pumpWith(tester, h, [flakySubjects(flaky)]);
    await goToTab(tester, 'Tasks');
    await tester.tap(find.text('Subjects'));
    await tester.pumpAndSettle();
    // A coded failure shows its own words and code.
    expect(find.text("SemesterOS couldn't read your data safely."), findsOne);
    expect(find.text('Error code SEM-DB-004'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(flaky.calls, 2);
    flaky.heal();
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(flaky.calls, 3);
    expect(find.text('No subjects yet'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('Tasks: "Go to Today" opens Today', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await pumpWith(tester, h, [flakySubjects(Flaky())]);
    await goToTab(tester, 'Tasks');
    await tester.tap(find.text('Subjects'));
    await tester.pumpAndSettle();
    await tester.tap(goToday);
    await tester.pumpAndSettle();
    expect(find.text('Add your first deadline'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('Planning defaults: error with Retry', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    final flaky = Flaky();
    await pumpWith(tester, h, [flakyDefaults(flaky)]);
    await pushRoute(tester, Routes.planningDefaults('today'));
    await failThenRecover(
      tester,
      flaky,
      recovered: find.text('Estimates by type (minutes)'),
    );
  }, variant: bothPlatforms);

  testWidgets('Study times: error with Retry', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    final flaky = Flaky();
    await pumpWith(tester, h, [flakyBusy(flaky)]);
    await pushRoute(tester, Routes.studyTimes('today'));
    await failThenRecover(
      tester,
      flaky,
      recovered: find.text('One-off busy times'),
    );
  }, variant: bothPlatforms);

  group('on a session', () {
    late PlanHarness h;
    late String sessionId;

    Future<void> seedSession(WidgetTester tester) async {
      h = await student(tester);
      final ids = await tester.runAsync(
        () => h.tasks.listAll().then((t) => t.first.task.id),
      );
      final s = await tester.runAsync(
        () => h.addSession(ids!, '2026-10-13', 17, 0),
      );
      sessionId = s!.id;
    }

    testWidgets('detail: sessions fail, Retry recovers', (tester) async {
      await seedSession(tester);
      final flaky = Flaky();
      await pumpWith(tester, h, [flakySessions(flaky)]);
      await pushRoute(
        tester,
        Routes.sessionDetail('today'),
        params: {'id': sessionId},
      );
      await failThenRecover(tester, flaky, recovered: find.text('Start now'));
    }, variant: bothPlatforms);

    testWidgets('detail: a failing task list is an error, not a spinner', (
      tester,
    ) async {
      await seedSession(tester);
      final flaky = Flaky();
      await pumpWith(tester, h, [flakyTasks(flaky)]);
      await pushRoute(
        tester,
        Routes.sessionDetail('today'),
        params: {'id': sessionId},
      );
      await failThenRecover(tester, flaky, recovered: find.text('Start now'));
    }, variant: bothPlatforms);

    testWidgets('edit time: sessions fail, Retry recovers', (tester) async {
      await seedSession(tester);
      final flaky = Flaky();
      await pumpWith(tester, h, [flakySessions(flaky)]);
      await pushRoute(
        tester,
        Routes.sessionEdit('today'),
        params: {'id': sessionId},
      );
      await failThenRecover(tester, flaky, recovered: find.text('Starts'));
    }, variant: bothPlatforms);

    testWidgets('timer: sessions fail, Retry recovers', (tester) async {
      await seedSession(tester);
      final flaky = Flaky();
      await pumpWith(tester, h, [flakySessions(flaky)]);
      await pushRoute(tester, Routes.timer('today'));
      await failThenRecover(
        tester,
        flaky,
        recovered: find.text('No session is running'),
      );
    }, variant: bothPlatforms);
  });

  testWidgets('task edit form: error with Retry, then the form', (
    tester,
  ) async {
    final h = await student(tester);
    final id = (await tester.runAsync(
      () => h.tasks.listAll().then((t) => t.first.task.id),
    ))!;
    final flaky = Flaky();
    await pumpWith(tester, h, [flakyTask(flaky)]);
    await pushRoute(tester, Routes.todayTaskEdit, params: {'id': id});
    await failThenRecover(tester, flaky, recovered: find.text('Title'));
  }, variant: bothPlatforms);

  testWidgets('subject edit form: error with Retry, then the form', (
    tester,
  ) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    final id = (await tester.runAsync(
      () =>
          h.subjects.create(const SubjectInput(name: 'Biology', colorIndex: 0)),
    ))!.id;
    final flaky = Flaky();
    await pumpWith(tester, h, [flakySubject(flaky)]);
    await goToTab(tester, 'Tasks');
    await pushRoute(tester, Routes.subjectEdit, params: {'id': id});
    await failThenRecover(tester, flaky, recovered: find.text('Name'));
  }, variant: bothPlatforms);

  testWidgets('a deleted task or subject says it no longer exists, '
      'with no Retry that could not help', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await pumpWith(tester, h, []);
    await pushRoute(tester, Routes.todayTaskEdit, params: {'id': 'gone'});
    expect(find.text('That item no longer exists.'), findsOneWidget);
    expect(find.text('Error code SEM-DATA-002'), findsOneWidget);
    expect(retry, findsNothing);
  }, variant: bothPlatforms);

  testWidgets('error states hold at 360 wide and text 2.0, light and dark', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = await student(tester);
    await pumpWith(tester, h, [flakyTasks(Flaky())], width: 360, height: 640);
    await goToTab(tester, 'Plan');
    expect(find.text(genericMessage), findsOneWidget);
    expect(tester.takeException(), isNull);
    expectNoTruncation(tester);
    expect(retry, findsOneWidget);
    expect(tester.getRect(retry).right, lessThanOrEqualTo(360));
    expect(tester.getRect(goToday).right, lessThanOrEqualTo(360));
  }, variant: bothPlatforms);
}
