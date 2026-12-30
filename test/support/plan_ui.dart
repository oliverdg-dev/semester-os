import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/application/proposal_review.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/proposal.dart';
import 'package:semester_os/features/planner/domain/proposal_diff.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;
import 'package:semester_scheduler/semester_scheduler.dart' show TaskPriority;

import 'plan_harness.dart';
import 'pump_app.dart';
import 'today_ui.dart' show noteBackup;
import 'ui_helpers.dart';

/// Runs the engine on the calling isolate. A widget test cannot wait for
/// `Isolate.run`; the zone probe test proves production uses an isolate.
Future<sched.ScheduleResult> inlineRunner(sched.SchedulerInput input) async =>
    sched.plan(input);

/// The overrides that make the real app plan inside a test: the harness's
/// clock (which a test can move) and zone, and the inline engine runner.
List<Override> planOverrides(PlanHarness h, {SchedulerRunner? runner}) => [
  zoneConverterProvider.overrideWithValue(h.zone),
  schedulerRunnerProvider.overrideWithValue(runner ?? inlineRunner),
];

/// Study times 16:00-20:00 every day and two open tasks: "Essay" (120 min, due
/// Fri 16 Oct) and "Reading" (60 min, due Wed 14 Oct). Seeded outside the
/// fake-async zone.
Future<({String essay, String reading})> seedStudent(
  WidgetTester tester,
  PlanHarness h,
) async {
  return (await tester.runAsync(() async {
    await h.addDailyWindow(16 * 60, 20 * 60);
    final essay = await h.addTask(
      'Essay',
      estimate: 120,
      date: '2026-10-16',
      priority: TaskPriority.high,
    );
    final reading = await h.addTask(
      'Reading',
      estimate: 60,
      date: '2026-10-14',
    );
    // Backed up now, as [pumpPlan] leaves it, so a dump taken before the app
    // is pumped already holds the date.
    await BackupRepository(
      h.db,
      clock: h.clock,
    ).markExported(h.now.millisecondsSinceEpoch);
    return (essay: essay.id, reading: reading.id);
  }))!;
}

/// Pumps the real app on [h]'s database at [width] and opens the Plan tab.
Future<void> pumpPlan(
  WidgetTester tester,
  PlanHarness h, {
  double width = 400,
  double height = 900,
  SchedulerRunner? runner,
  List<Override> overrides = const [],
  bool openPlanTab = true,
}) async {
  // The fixtures stand for data the last accepted plan already covered, and
  // that was backed up today (no backup reminder). Without a task there is no
  // reminder, and nothing is written.
  await tester.runAsync(() => clearAttention(h.db));
  final tasks = await tester.runAsync(
    () => h.db.customSelect('SELECT 1 FROM tasks').get(),
  );
  if (tasks!.isNotEmpty) await noteBackup(tester, h.db, h.now);
  await pumpApp(
    tester,
    width: width,
    height: height,
    database: h.db,
    clock: h.clock,
    overrides: [
      ...planOverrides(h, runner: runner),
      ...overrides,
    ],
  );
  if (openPlanTab) await goToTab(tester, 'Plan');
}

/// The provider container of the running app.
ProviderContainer containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(SemesterOsApp)));

ProposalReviewController reviewOf(WidgetTester tester) =>
    containerOf(tester).read(proposalReviewProvider.notifier);

ProposalReviewState reviewState(WidgetTester tester) =>
    containerOf(tester).read(proposalReviewProvider);

/// Taps "Generate plan" / "Update plan" and lets the plan arrive.
Future<void> tapPlanAction(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(AppButton, label));
  await tester.pumpAndSettle();
}

/// Lets the app's own async work (database, generation) finish.
Future<void> settle(WidgetTester tester) => tester.pumpAndSettle();

/// A proposal built by hand: [added] sessions at [starts] (UTC ms, 60 min
/// each) for [taskKey], plus whatever diff and warnings a test needs.
Proposal handmadeProposal({
  String id = 'handmade',
  required ZoneConverter zone,
  List<(String task, int startMs, int minutes)> added = const [],
  List<(String task, int fromMs, int toMs, int minutes)> moved = const [],
  List<(String task, int startMs, int minutes)> removed = const [],
  List<(String task, int startMs, int minutes)> unchanged = const [],
  List<sched.UnscheduledItem> unscheduled = const [],
  List<sched.PlanWarning> warnings = const [],
  List<sched.SessionReason> reasons = const [
    sched.DeadlineSoonReason(2),
    sched.HighPriorityReason(),
  ],
  int dataVersion = 0,
  int generatedAtUtcMs = 0,
  // What the moved sessions lasted before, when not the same as now.
  int? movedFromMinutes,
}) {
  sched.ProposedSession ps(String task, int start, int minutes) =>
      sched.ProposedSession(
        taskKey: task,
        startUtcMs: start,
        endUtcMs: start + minutes * 60000,
        reasons: reasons,
      );
  PlannedSlot slot(String task, int start, int minutes) => PlannedSlot(
    sessionId: 'old-$task-$start',
    taskId: task,
    startUtcMs: start,
    endUtcMs: start + minutes * 60000,
  );
  final proposed = [
    for (final a in added) ps(a.$1, a.$2, a.$3),
    for (final m in moved) ps(m.$1, m.$3, m.$4),
    for (final u in unchanged) ps(u.$1, u.$2, u.$3),
  ];
  final starts = [for (final p in proposed) p.startUtcMs]..sort();
  CivilDate day(int ms) => zone.fromInstant(ms).date;
  final first = starts.isEmpty ? generatedAtUtcMs : starts.first;
  final last = starts.isEmpty ? generatedAtUtcMs : starts.last;
  final h0 = day(first);
  final h1 = day(last);
  sched.CivilDate s(CivilDate d) => sched.CivilDate(d.year, d.month, d.day);
  return Proposal(
    id: id,
    generatedAtUtcMs: generatedAtUtcMs,
    dataVersion: dataVersion,
    horizonStart: h0,
    horizonEnd: h1,
    windowStartUtcMs: zone.toInstant(CivilDateTime(h0, 0)),
    windowEndUtcMs: zone.toInstant(CivilDateTime(h1.addDays(1), 0)),
    startGraceMs: 5 * 60000,
    result: sched.ScheduleResult(
      horizonStart: s(h0),
      horizonEnd: s(h1),
      earliestStartUtcMs: first,
      sessions: proposed,
      unscheduled: unscheduled,
      warnings: warnings,
      capacity: const sched.CapacitySummary(
        availableMinutes: 0,
        requiredMinutes: 0,
      ),
    ),
    diff: ProposalDiff(
      added: [for (final a in added) AddedSession(ps(a.$1, a.$2, a.$3))],
      moved: [
        for (final m in moved)
          MovedSession(
            slot(m.$1, m.$2, movedFromMinutes ?? m.$4),
            ps(m.$1, m.$3, m.$4),
          ),
      ],
      removed: [
        for (final r in removed) RemovedSession(slot(r.$1, r.$2, r.$3)),
      ],
      unchanged: [
        for (final u in unchanged)
          UnchangedSession(slot(u.$1, u.$2, u.$3), ps(u.$1, u.$2, u.$3)),
      ],
    ),
  );
}

/// Opens [proposal] in the review (as if a generation just produced it).
Future<void> presentProposal(
  WidgetTester tester,
  Proposal proposal, {
  bool firstPlan = false,
}) async {
  reviewOf(tester).present(proposal, firstPlan: firstPlan);
  await tester.pumpAndSettle();
}

/// A stand-in for a test that waits on [release] inside a repository.
class Gate {
  final reached = Completer<void>();
  final release = Completer<void>();
}

const longTitle =
    'Comparative analysis of the long-term economic effects of tariffs on '
    'rural households';

/// Opens a review that shows everything: added, moved and removed sessions, a
/// task that does not fit (with a long title) and two capacity warnings.
Future<void> presentRichReview(
  WidgetTester tester,
  PlanHarness h,
  ({String essay, String reading}) ids,
) async {
  final long = (await tester.runAsync(
    () => h.addTask(longTitle, estimate: 300, date: '2026-10-15'),
  ))!;
  await presentProposal(
    tester,
    handmadeProposal(
      zone: h.zone,
      generatedAtUtcMs: h.now.millisecondsSinceEpoch,
      added: [
        (ids.essay, h.ms('2026-10-13', 16), 60),
        (long.id, h.ms('2026-10-13', 18), 90),
        (ids.essay, h.ms('2026-10-20', 16), 60),
      ],
      moved: [
        (ids.reading, h.ms('2026-10-14', 16), h.ms('2026-10-14', 17), 60),
      ],
      removed: [(ids.reading, h.ms('2026-10-15', 17), 60)],
      unscheduled: [
        sched.UnscheduledItem(
          taskKey: long.id,
          minutes: 120,
          reason: sched.UnscheduledReason.notEnoughTime,
        ),
      ],
      warnings: [
        const sched.TermOverload(90),
        sched.OverloadedDay(sched.CivilDate(2026, 10, 14), 30),
      ],
    ),
  );
}
