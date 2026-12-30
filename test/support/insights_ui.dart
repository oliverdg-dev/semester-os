import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import 'plan_harness.dart';
import 'plan_ui.dart';
import 'pump_app.dart';

/// [words] as the screen writes them: no-break spaces inside durations.
String nb(String words) => words
    .replaceAllMapped(RegExp(r'(\d) ([hm])\b'), (m) => '${m[1]}\u00a0${m[2]}')
    .replaceAll(RegExp(r'(?<=h) (?=\d+\u00a0m)'), '\u00a0');

/// The real app on [h]'s database, on the Insights tab.
Future<void> pumpInsights(
  WidgetTester tester,
  PlanHarness h, {
  double width = 400,
  double height = 2400,
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  await tester.runAsync(() => clearAttention(h.db));
  await pumpApp(
    tester,
    width: width,
    height: height,
    database: h.db,
    clock: h.clock,
    overrides: [
      zoneConverterProvider.overrideWithValue(h.zone),
      schedulerRunnerProvider.overrideWithValue(inlineRunner),
      ...overrides,
    ],
  );
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.tap(find.text('Insights').last);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

/// A completed session of [task] on [date] at [hour]: [planned] minutes on the
/// plan, [studied] recorded.
Future<void> studiedSession(
  PlanHarness h,
  String task,
  String date, {
  int hour = 9,
  int planned = 60,
  int studied = 45,
}) async {
  final at = h.instant(date, hour);
  await h.addSession(
    task,
    date,
    hour,
    0,
    minutes: planned,
    status: SessionStatus.completed,
    startedAt: at,
    endedAt: at.add(Duration(minutes: studied)),
    actualMinutes: studied,
  );
}

/// [count] finished tasks of [type], estimated at [estimate] and studied for
/// [studied] minutes each.
Future<void> finishedTasks(
  PlanHarness h,
  int count, {
  TaskType type = TaskType.assignment,
  int estimate = 120,
  int studied = 165,
  String date = '2026-10-12',
  String? subjectId,
}) async {
  for (var i = 0; i < count; i++) {
    final t = await h.addTask(
      'Done ${type.name} $i $date',
      type: type,
      estimate: estimate,
      date: '2026-10-30',
      subjectId: subjectId,
    );
    await studiedSession(
      h,
      t.id,
      date,
      hour: 6 + i,
      planned: 60,
      studied: studied,
    );
    await h.tasks.complete(t.id);
  }
}

/// Tue 13 Oct 2026, 15:00 in Manila. Study times 16:00 to 21:00, one Biology
/// essay (120 min, due Fri 16) with 45 of 60 planned minutes studied on Monday
/// and one hour planned on Wednesday. Returns the task id.
Future<String> seedBasic(PlanHarness h, {String subject = 'Biology'}) async {
  await h.addDailyWindow(16 * 60, 21 * 60);
  final s = await h.subjects.create(SubjectInput(name: subject, colorIndex: 0));
  final task = await h.addTask('Essay', date: '2026-10-16', subjectId: s.id);
  await studiedSession(h, task.id, '2026-10-12', hour: 18);
  await h.addSession(task.id, '2026-10-14', 18, 0);
  return task.id;
}

/// Behind, on Tue 13 Oct 2026: nothing studied in the last 7 days though an
/// hour was planned, an overdue task, and more work than study time before a
/// deadline (25 h due Fri 16, an hour a day). Something studied in September
/// keeps the charts on.
Future<void> seedBehind(PlanHarness h) async {
  await h.addDailyWindow(16 * 60, 17 * 60);
  final s = await h.subjects.create(
    const SubjectInput(name: 'Biology', colorIndex: 0),
  );
  final essay = await h.addTask(
    'Essay',
    estimate: 1500,
    date: '2026-10-16',
    subjectId: s.id,
  );
  await studiedSession(h, essay.id, '2026-09-01');
  await h.addSession(essay.id, '2026-10-12', 16, 0);
  await h.addTask('Lab report', date: '2026-10-09', subjectId: s.id);
}
