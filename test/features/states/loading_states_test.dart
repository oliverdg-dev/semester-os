import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/widgets/async_value_view.dart';
import 'package:semester_os/features/availability/presentation/study_times_screen.dart';
import 'package:semester_os/features/dashboard/presentation/today_screen.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/presentation/plan_screen.dart';
import 'package:semester_os/features/sessions/application/session_providers.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';
import 'package:semester_os/features/sessions/presentation/session_edit_time_screen.dart';
import 'package:semester_os/features/sessions/presentation/session_timer_screen.dart';
import 'package:semester_os/features/settings/application/settings_providers.dart';
import 'package:semester_os/features/settings/presentation/planning_defaults_screen.dart';
import 'package:semester_os/features/subjects/application/subject_providers.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/subjects/presentation/subject_form_screen.dart';
import 'package:semester_os/features/tasks/application/task_providers.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';
import 'package:semester_os/features/tasks/presentation/tasks_screen.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/session_ui.dart';
import '../../support/state_support.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// DESIGN_SYSTEM §11: no spinner under ~150 ms, then a progress indicator that
/// is announced once and does not move the layout; never a forever blank or a
/// forever spinner without the screen having said it is loading.
void main() {
  final spinner = find.byType(CircularProgressIndicator);

  group('the loading treatment itself', () {
    testWidgets('invisible for 150 ms, then one spinner of the same size', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: DelayedProgress())),
      );
      final before = tester.getSize(find.byType(DelayedProgress));
      final box = tester.getSize(find.byType(SizedBox).last);
      await tester.pump(const Duration(milliseconds: 149));
      expect(spinner, findsNothing, reason: 'quick reads never flash it');
      await tester.pump(const Duration(milliseconds: 2));
      expect(spinner, findsOneWidget);
      expect(tester.getSize(find.byType(DelayedProgress)), before);
      expect(tester.getSize(find.byType(SizedBox).last), box);
    });

    testWidgets('a screen reader hears "Loading" once, as a live region', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: DelayedProgress())),
      );
      expect(find.bySemanticsLabel('Loading'), findsNothing);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Loading'))
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      handle.dispose();
    });
  });

  Future<PlanHarness> harness(WidgetTester tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await seedStudent(tester, h);
    return h;
  }

  Future<void> pumpWith(
    WidgetTester tester,
    PlanHarness h,
    List<Override> overrides, {
    double width = 360,
    double height = 800,
  }) => pumpApp(
    tester,
    width: width,
    height: height,
    database: h.db,
    clock: h.clock,
    settle: false,
    overrides: [...planOverrides(h), ...overrides],
  );

  /// One spinner, announced once, no error, no empty state, no overflow.
  void expectLoading(WidgetTester tester) {
    expect(spinner, findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    expect(find.text(genericMessage), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  }

  final never = <String, (Type, Future<void> Function(WidgetTester))>{
    'Today': (
      TodayScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          taskListProvider.overrideWith((ref) => neverStream()),
        ]);
      },
    ),
    'Plan': (
      PlanScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          studySessionsProvider.overrideWith((ref) => neverStream()),
        ]);
        await tester.tap(find.text('Plan').last);
        await settleUi(tester);
      },
    ),
    'Tasks': (
      TasksScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          taskListProvider.overrideWith((ref) => neverStream()),
        ]);
        await tester.tap(find.text('Tasks').last);
        await settleUi(tester);
      },
    ),
    'Subjects': (
      TasksScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          subjectSummariesProvider.overrideWith((ref) => neverStream()),
        ]);
        await tester.tap(find.text('Tasks').last);
        await settleUi(tester);
        await tester.tap(find.text('Subjects'));
        await settleUi(tester);
      },
    ),
    'Planning defaults': (
      PlanningDefaultsScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          planningDefaultsProvider.overrideWith((ref) => neverStream()),
        ]);
        await pushRoute(tester, Routes.planningDefaults('today'));
      },
    ),
    'Study times': (
      StudyTimesScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          busyTimesProvider.overrideWith((ref) => neverStream()),
        ]);
        await pushRoute(tester, Routes.studyTimes('today'));
      },
    ),
    'Session detail': (
      SessionDetailScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          studySessionsProvider.overrideWith((ref) => neverStream()),
        ]);
        await pushRoute(
          tester,
          Routes.sessionDetail('today'),
          params: {'id': 'any'},
        );
      },
    ),
    'Edit time': (
      SessionEditTimeScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          studySessionsProvider.overrideWith((ref) => neverStream()),
        ]);
        await pushRoute(
          tester,
          Routes.sessionEdit('today'),
          params: {'id': 'any'},
        );
      },
    ),
    'Timer': (
      SessionTimerScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          studySessionsProvider.overrideWith((ref) => neverStream()),
        ]);
        await pushRoute(tester, Routes.timer('today'));
      },
    ),
    'Task form': (
      TaskFormScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          taskProvider.overrideWith(
            (ref, id) => Completer<TaskDetail?>().future,
          ),
        ]);
        await pushRoute(tester, Routes.todayTaskEdit, params: {'id': 'any'});
      },
    ),
    'Subject form': (
      SubjectFormScreen,
      (tester) async {
        final h = await harness(tester);
        await pumpWith(tester, h, [
          subjectProvider.overrideWith(
            (ref, id) => Completer<Subject?>().future,
          ),
        ]);
        await goToTab(tester, 'Tasks');
        await pushRoute(tester, Routes.subjectEdit, params: {'id': 'any'});
      },
    ),
  };

  for (final entry in never.entries) {
    testWidgets('${entry.key}: a read that never answers shows one spinner, '
        'announced once, at 360 wide and text 2.0', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final handle = tester.ensureSemantics();
      await entry.value.$2(tester);
      expect(find.byType(entry.value.$1), findsOneWidget);
      expectLoading(tester);
      expectNoTruncation(tester);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      handle.dispose();
    }, variant: bothPlatforms);
  }

  testWidgets('Today: a slow read shows the spinner, then the content, with '
      'the page heading where it was', (tester) async {
    final h = await harness(tester);
    final task = await tester.runAsync(() => h.tasks.watchAll().first);
    await pumpWith(tester, h, [
      taskListProvider.overrideWith(
        (ref) => slowStream(const Duration(seconds: 2), task!),
      ),
    ]);
    expectLoading(tester);
    final heading = tester.getTopLeft(find.text('Today').first);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    expect(spinner, findsNothing);
    expect(find.text('Next deadlines'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Today').first), heading);
  }, variant: bothPlatforms);
}
