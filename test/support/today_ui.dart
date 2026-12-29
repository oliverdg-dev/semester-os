import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/dashboard/presentation/widgets/next_action_block.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import 'plan_harness.dart';
import 'plan_ui.dart';
import 'pump_app.dart';
import 'ui_helpers.dart';

/// Tue 13 Oct 2026, 15:00 in Manila (07:00 UTC): "now" for the Today tests.
PlanHarness todayHarness({String now = '2026-10-13 07:00'}) =>
    PlanHarness(now: now);

/// Study times every day 16:00-21:00 and one task "Essay" (due Fri 16 Oct)
/// with a "Biology" subject. Returns the task id.
Future<String> seedEssay(
  WidgetTester tester,
  PlanHarness h, {
  bool studyTimes = true,
  String title = 'Essay',
}) async {
  return (await tester.runAsync(() async {
    if (studyTimes) await h.addDailyWindow(16 * 60, 21 * 60);
    final subject = await h.subjects.create(
      const SubjectInput(name: 'Biology', colorIndex: 0),
    );
    final task = await h.addTask(
      title,
      estimate: 120,
      date: '2026-10-16',
      subjectId: subject.id,
    );
    return task.id;
  }))!;
}

/// Runs [body] outside the fake-async zone (database writes), then lets the
/// widgets catch up for one second of fake time.
Future<T> seed<T>(WidgetTester tester, Future<T> Function() body) async {
  final result = await tester.runAsync(body);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  return result as T;
}

/// Pumps the real app on [h]'s database showing Today. A running session ticks
/// each second, so the frame loop is pumped, not settled.
Future<void> pumpToday(
  WidgetTester tester,
  PlanHarness h, {
  double width = 400,
  double height = 900,
  bool settle = false,
  ZoneConverter? zone,
  Clock? clock,
  SchedulerRunner? runner,
  List<Override> overrides = const [],
  bool backedUp = true,
}) async {
  // The fixtures stand for data the last accepted plan already covered.
  await tester.runAsync(() => clearAttention(h.db));
  // And that was backed up today, so no backup reminder (its own tests ask
  // for it with [backedUp] false).
  if (backedUp) {
    await noteBackup(tester, h.db, (clock ?? h.clock).now());
  } else {
    // A test of the reminder is past its first week.
    await tester.runAsync(
      () => h.db.customStatement(
        'UPDATE tasks SET created_at = created_at - ?',
        [const Duration(days: 7).inMilliseconds],
      ),
    );
  }
  await pumpApp(
    tester,
    width: width,
    height: height,
    database: h.db,
    clock: clock ?? h.clock,
    overrides: [
      zoneConverterProvider.overrideWithValue(zone ?? h.zone),
      schedulerRunnerProvider.overrideWithValue(runner ?? inlineRunner),
      ...overrides,
    ],
    settle: settle,
  );
  // Unmount before the database closes (teardowns run last-in first): a failing
  // assertion with a query still in flight would otherwise wait on the closing
  // database for ever instead of reporting at once.
  addTearDown(() => tester.pumpWidget(const SizedBox()));
}

/// Notes on [db] that a backup was saved at [at].
Future<void> noteBackup(WidgetTester tester, AppDatabase db, DateTime at) =>
    tester.runAsync(
      () => BackupRepository(
        db,
        clock: Clock.fixed(at),
      ).markExported(at.toUtc().millisecondsSinceEpoch),
    );

/// Moves the harness clock by [by] and lets Today catch up with one timer
/// firing, as a real clock would.
Future<void> elapse(
  WidgetTester tester,
  PlanHarness h,
  Duration by, {
  Duration step = const Duration(seconds: 1),
}) async {
  h.advance(by);
  await tester.pump(step);
}

/// Every sort of text on screen, for failure messages.
List<String> texts(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.byType(Text)))
    if (t.data != null) t.data!,
];

/// The stored session [id].
Future<StudySession> stored(
  WidgetTester tester,
  PlanHarness h,
  String id,
) async => (await tester.runAsync(() => h.sessions.find(id)))!;

Future<SessionStatus> statusOf(
  WidgetTester tester,
  PlanHarness h,
  String id,
) async => (await stored(tester, h, id)).status;

ProviderContainer appContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(SemesterOsApp)));

/// Lets sheets, dialogs and database answers finish while a session ticks
/// (`pumpAndSettle` never ends then): [ms] of fake time in 100 ms frames.
Future<void> settleUi(WidgetTester tester, {int ms = 800}) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Taps [finder] and lets the result show.
Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await settleUi(tester);
}

/// Types [text] into the first text field on screen (a sheet or a dialog).
Future<void> typeMinutes(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText).first, text);
  await tester.pump();
}

/// The text now in the first text field.
String fieldText(WidgetTester tester) => tester
    .widget<EditableText>(find.byType(EditableText).first)
    .controller
    .text;

/// The sheet's Save (a bar button on iOS, a filled button on Android).
Finder saveButton([String label = 'Save']) => find.text(label).last;

/// A session running since [minutesAgo] minutes before the harness clock.
Future<String> runningSession(
  WidgetTester tester,
  PlanHarness h,
  String task, {
  int minutesAgo = 5,
  int minutes = 60,
  bool adHoc = false,
}) async {
  final started = h.now.subtract(Duration(minutes: minutesAgo));
  final session = await seed(
    tester,
    () => h.sessions.create(
      NewStudySession(
        taskId: task,
        plannedStart: started,
        plannedEnd: started.add(Duration(minutes: minutes)),
        status: SessionStatus.active,
        isAdHoc: adHoc,
        startedAt: started,
        segmentStartedAt: started,
      ),
    ),
  );
  return session.id;
}

/// A button label inside Today's next-action block. The mini session bar
/// carries Pause, Resume and Complete too while a session is in progress, so a
/// bare `find.text` would find both.
Finder blockText(String label) => find.descendant(
  of: find.byType(NextActionBlock),
  matching: find.text(label),
);

/// Today's "More" then "Skip": the way to the Skip sheet.
Future<void> openSkip(WidgetTester tester) async {
  await tapAndSettle(tester, blockText('More'));
  await tapAndSettle(tester, find.text('Skip').last);
}

/// A button of [type] with [label] inside the next-action block.
Finder blockWidget(AppButtonKind kind, String label) => find.descendant(
  of: find.byType(NextActionBlock),
  matching: appButton(kind, label),
);
