import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/unsaved_changes_guard.dart';
import 'package:semester_os/features/dashboard/presentation/today_copy.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/settings/presentation/planning_defaults_screen.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';

import '../support/plan_harness.dart';
import '../support/plan_ui.dart';
import '../support/pump_app.dart';
import '../support/state_support.dart';
import '../support/ui_helpers.dart';

/// A button that jumps to a tab's root removes the pages above it without
/// popping them. With unsaved edits on one of them it must ask first.

class _Jump {
  const _Jump(
    this.name, {
    required this.target,
    required this.seed,
    required this.button,
    this.reach,
    this.from,
    this.runner,
    this.flakyFigures = false,
  });

  final String name;

  /// The tab the button goes to: the one the dirty form is on.
  final String target;

  /// Returns the id of a task, for the form on Today.
  final Future<String> Function(WidgetTester tester, PlanHarness h) seed;

  /// Brings the button on screen.
  final Future<void> Function(WidgetTester tester)? reach;
  final String? from;
  final Finder Function() button;
  final Future<Never> Function(Object?)? runner;
  final bool flakyFigures;
}

Future<String> _task(WidgetTester tester, PlanHarness h) async =>
    (await tester.runAsync(() async => (await h.addTask('Essay')).id))!;

Future<Never> _boom(Object? _) async => throw StateError('engine bug');

final _jumps = [
  _Jump(
    'Insights, Open Plan',
    target: 'Plan',
    seed: (t, h) async => (await t.runAsync(() async {
      final task = await h.addTask('Essay');
      await h.addSession(
        task.id,
        '2026-10-12',
        7,
        0,
        status: SessionStatus.completed,
        startedAt: h.instant('2026-10-12', 7),
        actualMinutes: 30,
      );
      return task.id;
    }))!,
    from: 'Insights',
    button: () => find.text('Open Plan'),
  ),
  _Jump(
    'Insights empty state, Go to Today',
    target: 'Today',
    seed: _task,
    from: 'Insights',
    button: () => find.text('Go to Today'),
  ),
  _Jump(
    'error state, Go to Today',
    target: 'Today',
    seed: _task,
    from: 'Insights',
    button: () => find.text('Go to Today'),
    flakyFigures: true,
  ),
  _Jump(
    'plan that cannot be built, Go to Today',
    target: 'Today',
    seed: (t, h) async => (await seedStudent(t, h)).essay,
    from: 'Plan',
    reach: (t) => tapPlanAction(t, PlanCopy.generatePlan),
    button: () => find.text('Go to Today'),
    runner: _boom,
  ),
  _Jump(
    'nothing planned on Today, Open plan',
    target: 'Plan',
    seed: (t, h) async => (await seedStudent(t, h)).essay,
    from: 'Today',
    button: () => find.text(TodayCopy.openPlan),
  ),
  _Jump(
    'all done on Today, Open plan',
    target: 'Plan',
    seed: (t, h) async => (await t.runAsync(() async {
      await h.addDailyWindow(16 * 60, 20 * 60);
      final task = await h.addTask('Essay');
      await h.addSession(
        task.id,
        '2026-10-12',
        7,
        0,
        status: SessionStatus.completed,
        startedAt: h.instant('2026-10-12', 7),
        actualMinutes: 30,
      );
      await h.addSession(task.id, '2026-10-14', 18, 0);
      return task.id;
    }))!,
    from: 'Today',
    button: () => find.text(TodayCopy.openPlan),
  ),
  _Jump(
    'Schedule it now?',
    target: 'Plan',
    seed: (t, h) async => (await seedStudent(t, h)).essay,
    from: 'Tasks',
    reach: (t) async {
      await openQuickAdd(t);
      await typeInto(t, 0, 'Lab report');
      await t.tap(find.text('Today').last);
      await t.pumpAndSettle();
      await tapSave(t);
    },
    button: () => find.widgetWithText(SnackBarAction, 'Schedule'),
  ),
];

Future<void> _pump(WidgetTester tester, PlanHarness h, _Jump jump) async {
  await tester.runAsync(() => clearAttention(h.db));
  await pumpApp(
    tester,
    height: 1600,
    database: h.db,
    clock: h.clock,
    overrides: [
      ...planOverrides(h, runner: jump.runner),
      if (jump.flakyFigures) flakySessions(Flaky()),
    ],
  );
  addTearDown(() => tester.pumpWidget(const SizedBox()));
}

/// Opens the guarded form of [target]'s stack, from that tab.
Future<Type> _openForm(WidgetTester tester, String target, String task) async {
  await goToTab(tester, target);
  final router = GoRouter.of(tester.element(find.byType(AdaptiveShell)));
  if (target == 'Plan') {
    router.pushNamed<void>(Routes.planningDefaults(Routes.plan)).ignore();
  } else {
    router
        .pushNamed<void>(Routes.todayTaskEdit, pathParameters: {'id': task})
        .ignore();
  }
  await tester.pumpAndSettle();
  final form = target == 'Plan' ? PlanningDefaultsScreen : TaskFormScreen;
  expect(find.byType(form), findsOneWidget);
  return form;
}

Future<void> _edit(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText).first, text);
  await tester.pumpAndSettle();
}

int _tab(WidgetTester tester) =>
    tester.widget<AdaptiveShell>(find.byType(AdaptiveShell)).selectedIndex;

const _tabs = ['Today', 'Plan', 'Tasks', 'Insights'];

void main() {
  final ask = find.text(DiscardChangesCopy.title);

  for (final jump in _jumps) {
    Future<({Type form, Finder button})> arrive(
      WidgetTester tester, {
      required bool edited,
    }) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      final task = await jump.seed(tester, h);
      await _pump(tester, h, jump);
      final form = await _openForm(tester, jump.target, task);
      if (edited) await _edit(tester, '7');
      await goToTab(tester, jump.from!);
      await jump.reach?.call(tester);
      final button = jump.button();
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      return (form: form, button: button);
    }

    testWidgets('${jump.name}: no edits, no question', (tester) async {
      final at = await arrive(tester, edited: false);
      expect(ask, findsNothing);
      expect(_tab(tester), _tabs.indexOf(jump.target));
      expect(find.byType(at.form), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    testWidgets('${jump.name}: keep editing, then discard', (tester) async {
      final at = await arrive(tester, edited: true);
      expect(ask, findsOneWidget);
      await tapDialogButton(tester, DiscardChangesCopy.keepEditing);
      // Still where the button was tapped, and the form is still in its tab.
      expect(_tab(tester), _tabs.indexOf(jump.from!));
      if (jump.name != 'Schedule it now?') {
        expect(at.button, findsOneWidget);
      }
      await goToTab(tester, jump.target);
      expect(find.byType(at.form), findsOneWidget);

      await goToTab(tester, jump.from!);
      // The snackbar's action is used up; the task and the form remain.
      if (jump.name == 'Schedule it now?') await jump.reach!(tester);
      await tester.tap(at.button);
      await tester.pumpAndSettle();
      expect(ask, findsOneWidget);
      await tapDialogButton(tester, DiscardChangesCopy.discard);
      expect(_tab(tester), _tabs.indexOf(jump.target));
      expect(find.byType(at.form), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  }

  testWidgets('keep editing builds no plan and keeps the failure', (
    tester,
  ) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    final jump = _jumps.last;
    final task = await jump.seed(tester, h);
    await _pump(tester, h, jump);
    await _openForm(tester, 'Plan', task);
    await _edit(tester, '7');
    await goToTab(tester, 'Tasks');
    await jump.reach!(tester);
    await tester.tap(jump.button());
    await tester.pumpAndSettle();
    await tapDialogButton(tester, DiscardChangesCopy.keepEditing);
    expect(reviewState(tester).proposal, isNull);
  }, variant: bothPlatforms);

  testWidgets('a form just saved is not asked about', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await seedStudent(tester, h);
    await _pump(tester, h, _jumps.last);
    await goToTab(tester, 'Tasks');
    await openNewTaskForm(tester);
    await typeInto(tester, 0, 'Lab report');
    await tester.tap(find.text('Choose a date'));
    await tester.pumpAndSettle();
    await confirmDatePicker(tester);
    await tapSave(tester);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Schedule'));
    await tester.pumpAndSettle();
    expect(ask, findsNothing);
    expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
  }, variant: bothPlatforms);
}
