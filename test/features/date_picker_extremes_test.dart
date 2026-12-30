import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/availability/presentation/busy_time_form_screen.dart';
import 'package:semester_os/features/availability/presentation/study_times_copy.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/tasks/presentation/widgets/deadline_fields.dart';

import '../support/fake_zones.dart';
import '../support/plan_harness.dart';
import '../support/pump_app.dart';
import '../support/scripted_dates.dart';
import '../support/ui_helpers.dart';

/// A restored file may hold dates far outside the pickers' usual 2000 to 2100.
/// The platform pickers assert on an initial date they cannot offer, so these
/// open the real ones on the real forms, at both ends a backup accepts.
void main() {
  const dates = {
    'the first year a backup takes': '0002-01-01',
    'the last': '9998-12-31',
  };
  assert(AppLimits.backupMinYear == 2 && AppLimits.backupMaxYear == 9998);

  Future<void> openAndConfirm(WidgetTester tester, String label) async {
    final field = find.widgetWithText(PickerField, label);
    await tester.ensureVisible(field.first);
    await tester.pumpAndSettle();
    await tester.tap(field.first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byType(isIos ? CupertinoDatePicker : DatePickerDialog),
      findsOneWidget,
    );
    await tester.tap(find.text(isIos ? 'Done' : 'OK'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('Edit time says no to a time past what a backup holds', (
    tester,
  ) async {
    final h = PlanHarness(
      now: '2026-10-12 01:00',
      zone: fixedOffset(Duration.zero),
    );
    final id = (await tester.runAsync(() async {
      final task = await h.addTask('Essay');
      await h.addDailyWindow(22 * 60, 24 * 60);
      return (await h.addSession(task.id, '9998-12-31', 22, 0)).id;
    }))!;
    final times = ScriptedMinutes([at(23), at(0)]);
    await pumpApp(
      tester,
      database: h.db,
      clock: h.clock,
      overrides: [
        zoneConverterProvider.overrideWithValue(h.zone),
        times.override,
      ],
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
    unawaited(
      router.pushNamed(
        Routes.sessionEdit(Routes.today),
        pathParameters: {'id': id},
      ),
    );
    await tester.pumpAndSettle();
    for (final label in [SessionCopy.starts, SessionCopy.ends]) {
      await tester.tap(find.widgetWithText(PickerField, label));
      await tester.pumpAndSettle();
    }
    await tapSave(tester);
    expect(find.textContaining('(SEM-DATA-001)'), findsOneWidget);
    final file = await tester.runAsync(
      () => BackupRepository(h.db, clock: h.clock).export(),
    );
    expect(
      decodeBackup(file!).sessions.single.plannedEnd,
      DateTime.utc(9998, 12, 31, 23).millisecondsSinceEpoch,
    );
  }, variant: bothPlatforms);

  for (final MapEntry(key: name, value: date) in dates.entries) {
    Future<({PlanHarness h, String task, String session})> open(
      WidgetTester tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      final ids = (await tester.runAsync(() async {
        final task = await h.addTask('Essay');
        final session = await h.addSession(task.id, '2026-10-13', 10, 0);
        final start = DateTime.parse('${date}T10:00:00Z')
            .millisecondsSinceEpoch;
        await h.db.customUpdate(
          'UPDATE tasks SET deadline_date = ?',
          variables: [Variable.withString(date)],
          updates: {h.db.tasks},
        );
        await h.db.customUpdate(
          'UPDATE study_sessions SET planned_start = ?, planned_end = ?',
          variables: [
            Variable.withInt(start),
            Variable.withInt(start + 3600000),
          ],
          updates: {h.db.studySessions},
        );
        return (task: task.id, session: session.id);
      }))!;
      await pumpApp(tester, database: h.db, clock: h.clock);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      return (h: h, task: ids.task, session: ids.session);
    }

    Future<void> push(WidgetTester tester, String route, String id) async {
      final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
      unawaited(router.pushNamed(route, pathParameters: {'id': id}));
      await tester.pumpAndSettle();
    }

    testWidgets('Edit task opens its date picker at $name', (tester) async {
      final ids = await open(tester);
      await push(tester, Routes.todayTaskEdit, ids.task);
      await openAndConfirm(tester, DeadlineCopy.dateLabel);
    }, variant: bothPlatforms);

    testWidgets('Edit time opens its date picker at $name', (tester) async {
      final ids = await open(tester);
      await push(tester, Routes.sessionEdit(Routes.today), ids.session);
      await openAndConfirm(tester, SessionCopy.date);
    }, variant: bothPlatforms);

    testWidgets('busy time opens its date picker at $name', (tester) async {
      await open(tester);
      final navigator = Navigator.of(
        tester.element(find.byType(Scaffold).first),
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => BusyTimeFormScreen(
              busy: BusyTime(
                id: 'b',
                date: CivilDate.parse(date),
                startMinute: 600,
                endMinute: 660,
                note: null,
                createdAt: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026),
              ),
              today: CivilDate(2026, 10, 12),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openAndConfirm(tester, StudyTimesCopy.date);
    }, variant: bothPlatforms);
  }
}
