import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/core/widgets/unsaved_changes_guard.dart';
import 'package:semester_os/features/availability/presentation/busy_time_form_screen.dart';
import 'package:semester_os/features/availability/presentation/study_time_form_screen.dart';
import 'package:semester_os/features/availability/presentation/study_times_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_edit_time_screen.dart';
import 'package:semester_os/features/settings/presentation/planning_defaults_screen.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/subjects/presentation/subject_form_screen.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';

import '../support/plan_harness.dart';
import '../support/pump_app.dart';
import '../support/scripted_dates.dart';
import '../support/ui_helpers.dart';

/// Tapping the open tab again goes to its root. With unsaved edits on a form
/// it must ask first, as Back does.

typedef _Form = ({
  String name,
  String tab,
  Type screen,
  Future<void> Function(WidgetTester tester, _Ids ids) open,
  Future<void> Function(WidgetTester tester) edit,
});

typedef _Ids = ({String task, String subject, String session});

Future<void> _push(
  WidgetTester tester,
  String route, [
  Map<String, String> ids = const {},
]) async {
  final context = tester.element(find.byType(Scrollable).hitTestable().first);
  GoRouter.of(context).pushNamed<void>(route, pathParameters: ids).ignore();
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester) async {
  await tester.enterText(find.byType(EditableText).first, '7');
  await tester.pumpAndSettle();
}

/// Opens the picker of the field labelled [label].
Future<void> _pick(WidgetTester tester, String label) async {
  final field = find.widgetWithText(PickerField, label).first;
  await tester.tap(
    isIos
        ? find.text(label).first
        : find.descendant(of: field, matching: find.byType(InkWell)),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).first);
  await tester.pumpAndSettle();
}

final List<_Form> _forms = [
  (
    name: 'new task',
    tab: 'Tasks',
    screen: TaskFormScreen,
    open: (t, _) => _push(t, Routes.taskNew),
    edit: _type,
  ),
  (
    name: 'edit task',
    tab: 'Tasks',
    screen: TaskFormScreen,
    open: (t, ids) => _push(t, Routes.taskEdit, {'id': ids.task}),
    edit: _type,
  ),
  (
    name: 'edit task from Today',
    tab: 'Today',
    screen: TaskFormScreen,
    open: (t, ids) => _push(t, Routes.todayTaskEdit, {'id': ids.task}),
    edit: _type,
  ),
  (
    name: 'edit task from Insights',
    tab: 'Insights',
    screen: TaskFormScreen,
    open: (t, ids) => _push(t, Routes.insightsTaskEdit, {'id': ids.task}),
    edit: _type,
  ),
  (
    name: 'new subject',
    tab: 'Tasks',
    screen: SubjectFormScreen,
    open: (t, _) => _push(t, Routes.subjectNew),
    edit: _type,
  ),
  (
    name: 'edit subject',
    tab: 'Tasks',
    screen: SubjectFormScreen,
    open: (t, ids) => _push(t, Routes.subjectEdit, {'id': ids.subject}),
    edit: _type,
  ),
  (
    name: 'planning defaults',
    tab: 'Plan',
    screen: PlanningDefaultsScreen,
    open: (t, _) => _push(t, Routes.planningDefaults(Routes.plan)),
    edit: _type,
  ),
  (
    name: 'edit session time',
    tab: 'Plan',
    screen: SessionEditTimeScreen,
    open: (t, ids) =>
        _push(t, Routes.sessionEdit(Routes.plan), {'id': ids.session}),
    edit: (t) => _pick(t, SessionCopy.starts),
  ),
  (
    name: 'study time',
    tab: 'Plan',
    screen: StudyTimeFormScreen,
    open: (t, _) async {
      await _push(t, Routes.studyTimes(Routes.plan));
      final add = find.bySemanticsLabel(StudyTimesCopy.addLabel(1));
      await t.tap(add.first);
      await t.pumpAndSettle();
    },
    edit: (t) => _pick(t, StudyTimesCopy.start),
  ),
  (
    name: 'busy time',
    tab: 'Plan',
    screen: BusyTimeFormScreen,
    open: (t, _) async {
      await _push(t, Routes.studyTimes(Routes.plan));
      await t.ensureVisible(find.text(StudyTimesCopy.addBusy));
      await _tapText(t, StudyTimesCopy.addBusy);
    },
    edit: _type,
  ),
];

void main() {
  for (final (platform, width) in [
    (TargetPlatform.android, 400.0),
    (TargetPlatform.android, 700.0),
    (TargetPlatform.android, 1100.0),
    (TargetPlatform.iOS, 400.0),
    (TargetPlatform.iOS, 1100.0),
  ]) {
    for (final form in _forms) {
      testWidgets('re-tap asks on ${form.name}, $width', (tester) async {
        final h = PlanHarness();
        late _Ids ids;
        await tester.runAsync(() async {
          final s = await h.subjects.create(
            const SubjectInput(name: 'Biology', colorIndex: 0),
          );
          final task = await h.addTask('Essay', subjectId: s.id);
          final session = await h.addSession(task.id, '2026-10-14', 18, 0);
          ids = (task: task.id, subject: s.id, session: session.id);
        });
        await pumpApp(
          tester,
          width: width,
          height: 1000,
          database: h.db,
          clock: h.clock,
          overrides: [
            ScriptedMinutes([at(7, 15)]).override,
          ],
        );
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        final ask = find.text(DiscardChangesCopy.title);
        Future<void> openForm() async {
          await form.open(tester, ids);
          expect(find.byType(form.screen), findsOneWidget);
        }

        if (form.tab != 'Today') await goToTab(tester, form.tab);

        // Without edits it goes straight to the root.
        await openForm();
        await goToTab(tester, form.tab);
        expect(ask, findsNothing);
        expect(find.byType(form.screen), findsNothing);

        await openForm();
        await form.edit(tester);
        await goToTab(tester, form.tab);
        expect(ask, findsOneWidget);
        await tapDialogButton(tester, DiscardChangesCopy.keepEditing);
        expect(ask, findsNothing);
        expect(find.byType(form.screen), findsOneWidget);
        // The edit is still there: asking again proves it.
        await goToTab(tester, form.tab);
        expect(ask, findsOneWidget);
        await tapDialogButton(tester, DiscardChangesCopy.discard);
        expect(find.byType(form.screen), findsNothing);
        expect(tester.takeException(), isNull);

        // At the root a re-tap asks nothing.
        await goToTab(tester, form.tab);
        expect(ask, findsNothing);
      }, variant: TargetPlatformVariant.only(platform));
    }
  }

  testWidgets('a dirty form on another tab is not asked about', (tester) async {
    await pumpApp(tester);
    await goToTab(tester, 'Tasks');
    await _push(tester, Routes.taskNew);
    await _type(tester);
    await goToTab(tester, 'Plan');
    await goToTab(tester, 'Plan');
    expect(find.text(DiscardChangesCopy.title), findsNothing);
    await goToTab(tester, 'Tasks');
    expect(find.byType(TaskFormScreen), findsOneWidget);
  });
}
