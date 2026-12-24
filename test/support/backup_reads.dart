import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_format.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_document.dart';
import 'package:semester_os/features/dashboard/domain/next_action.dart';
import 'package:semester_os/features/dashboard/domain/today_summary.dart';
import 'package:semester_os/features/insights/data/calibration_repository.dart';
import 'package:semester_os/features/insights/domain/estimate_calibration.dart';
import 'package:semester_os/features/insights/domain/insights_figures.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_days.dart';
import 'package:semester_os/features/planner/domain/proposal_view.dart'
    hide weekStartOf;
import 'package:semester_os/features/planner/domain/remaining_effort.dart';
import 'package:semester_os/features/planner/domain/stored_reasons.dart';
import 'package:semester_os/features/planner/domain/upcoming_agenda.dart';
import 'package:semester_os/features/sessions/domain/session_timing.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import 'backup_support.dart';
import 'plan_harness.dart';
import 'session_support.dart';

/// Everything the app derives from what is stored, as text: two databases that
/// show the same give the same map. [h.now] is "now".
Future<Map<String, String>> appViews(PlanHarness h) async {
  final zone = h.zone;
  final nowMs = h.now.millisecondsSinceEpoch;
  final today = zone.fromInstant(nowMs).date;
  final items = await h.tasks.listAll();
  final tasks = [for (final i in items) i.task];
  final open = [
    for (final t in tasks)
      if (!t.isCompleted) t,
  ];
  final openIds = {for (final t in open) t.id};
  final sessions = await h.sessions.listAll();
  final windows = await h.availability.windows();
  final busy = await h.availability.busyTimes();
  final defaults = await h.settings.planningDefaults();
  final scheduling = await h.scheduling.read();
  final answered = await readAnswered(h.db, nowMs);
  final calibration = CalibrationRepository(
    h.db,
    clock: h.clock,
    tasks: h.tasks,
    settings: h.settings,
  );
  String ids(Iterable<dynamic> rows) => [for (final r in rows) r.id].join(',');

  final details = [
    for (final t in tasks)
      if (await h.tasks.findDetail(t.id) case final d?)
        '${t.id} ${t.title} ${formatDue(t.deadline)} ${d.trackedMinutes} '
            '${d.milestones.map((m) => '${m.title}:${m.isCompleted}').join(',')} '
            '${(await h.tasks.deletionImpact(t.id)).trackedMinutes}',
  ];
  final next = chooseNextAction(
    sessions: sessions,
    openTasks: open,
    hasStudyTimes: windows.any((w) => w.isEnabled),
    nowUtcMs: nowMs,
    zone: zone,
  );
  final progress = todayProgress(
    sessions,
    today: today,
    zone: zone,
    nowUtcMs: nowMs,
  );
  final week = daysFrom(weekStartOf(today, defaults.weekStartDay), 7);
  final slices = [for (final d in week) ...daySlices(sessions, d, zone)];
  gridHourRange(slices, minVisibleMinutes: 30);
  assignLanes(slices, minVisibleMinutes: 30);
  final figures = insightsFigures(
    items,
    sessions,
    today: today,
    nowUtcMs: nowMs,
    zone: zone,
    weekStartDay: defaults.weekStartDay,
  );
  final review = weeklyReview(
    tasks,
    sessions,
    today: today,
    nowUtcMs: nowMs,
    zone: zone,
    weekStartDay: defaults.weekStartDay,
  );
  final suggestions = calibrationSuggestions(
    items,
    defaults: defaults,
    states: await calibration.watch().first,
  );
  final capacity = await h.service.capacity();
  final proposal = await h.service.generate();
  final view = buildProposalView(
    proposal,
    zone: zone,
    weekStartDay: defaults.weekStartDay,
  );
  nextFiguresChangeUtcMs(sessions, nowUtcMs: nowMs, zone: zone);
  for (final s in sessions) {
    final task = tasks.firstWhere((t) => t.id == s.taskId);
    decodeReasons(
      s.reasons,
      task: task,
      sessionDate: zone.fromInstant(s.plannedStart.millisecondsSinceEpoch).date,
      now: zone.fromInstant(nowMs),
    );
    elapsedSeconds(s, nowMs);
    longRunningGuard(s, nowMs);
  }
  expect(capacity, isNotNull, reason: 'the engine failed');

  return {
    'tasks': [
      for (final i in items)
        '${i.task.id} ${i.task.subjectId} ${i.task.status} '
            '${i.trackedMinutes} ${i.milestonesDone}/${i.milestonesTotal}',
    ].join(';'),
    'details': details.join(';'),
    'subjects': [
      for (final s in await h.subjects.summaries())
        '${s.subject.name} ${s.taskCount} ${s.openTaskCount} ${s.nextDeadline}',
    ].join(';'),
    'sessions': [
      for (final s in sessions)
        '${s.id} ${s.status} ${s.plannedStart} ${s.plannedEnd} ${s.isPinned} '
            '${s.accumulatedSeconds} ${s.actualMinutes} ${s.reasons}',
    ].join(';'),
    'windows': [
      for (final w in windows)
        '${w.dayOfWeek} ${w.startMinute}-${w.endMinute} ${w.isEnabled}',
    ].join(';'),
    'busy': [
      for (final b in busy)
        '${b.date} ${b.startMinute}-${b.endMinute} ${b.note}',
    ].join(';'),
    'next':
        '${next.runtimeType} ${switch (next) {
          UpcomingNext(:final session) => session.id,
          PausedNext(:final session) => session.id,
          ActiveNext(:final session) => session.id,
          WelcomeBackNext(:final missed) => '$missed',
          _ => '',
        }}',
    'progress': '${progress.studiedMinutes}/${progress.plannedMinutes}',
    'overdue': ids(
      overdueNeedingPlan(review.overdue, sessions, nowUtcMs: nowMs),
    ),
    'wake': '${nextWakeUtcMs(sessions, nowUtcMs: nowMs, zone: zone)}',
    'agenda': [
      for (final d in upcomingAgenda(sessions, nowUtcMs: nowMs, zone: zone))
        '${d.date} ${ids(d.sessions)}',
    ].join(';'),
    'loads': [
      for (final d in week)
        '${dayLoadMinutes(sessions, d, zone, nowUtcMs: nowMs)}',
    ].join(','),
    'overLimit': overLimitDays(
      sessions,
      today,
      zone,
      nowUtcMs: nowMs,
      dailyLimitMinutes: scheduling.dailyLimitMinutes,
    ).join(','),
    'missed': ids(missedHistory(sessions, nowMs, openTaskIds: openIds)),
    // What the missed-session check would still raise (plan_attention.dart).
    'unanswered': ids([
      for (final s in unresolvedMissed(
        sessions,
        openTaskIds: openIds,
        nowUtcMs: nowMs,
      ))
        if (answered == null || s.plannedEnd.millisecondsSinceEpoch > answered)
          s,
    ]),
    'insights':
        '${figures.hasStudied} '
        '${figures.lastSevenDays.plannedMinutes}/'
        '${figures.lastSevenDays.studiedMinutes} '
        '${figures.unscheduledMinutes} '
        '${figures.workload.map((w) => w.totalMinutes).join(',')} '
        '${figures.deadlines.weeks.map((w) => w.count).join(',')} '
        '${figures.deadlines.overdue.length} '
        '${figures.estimates.map((e) => e.differenceMinutes).join(',')}',
    'review': '${ids(review.comingUp)}|${ids(review.overdue)}',
    'calibration': [
      for (final c in suggestions) '${c.type} ${c.suggestedMinutes}',
    ].join(';'),
    'unplanned': [
      for (final w in unscheduledWork(tasks, sessions, nowUtcMs: nowMs))
        '${w.task.id} ${w.minutes}',
    ].join(';'),
    'capacity': '${capacity!.availableMinutes}/${capacity.requiredMinutes}',
    'plan': [
      for (final p in proposal.sessions)
        '${p.taskKey} ${p.startUtcMs}-${p.endUtcMs}',
    ].join(';'),
    'planView': '${view.runtimeType}',
  };
}

PlanHarness readsHarness(ZoneConverter zone) =>
    PlanHarness(zone: zone, runner: (input) async => sched.plan(input));

/// Restores [document] into an empty database, then does what the app does
/// with it: every view, every session action, a plan accepted and a backup
/// made again. Nothing may throw or take over 2 seconds.
Future<void> runAppReads(BackupDocument document, ZoneConverter zone) async {
  final watch = Stopwatch()..start();
  void timed(String what) {
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)), reason: what);
    watch.reset();
  }

  final h = readsHarness(zone);
  await importBackup(h.db, document);
  timed('restore');
  await appViews(h);
  timed('views');

  final service = sessionServiceFor(h, RecordingAttention());
  // The app refuses an action the state does not allow; that is fine. Anything
  // else it throws is not.
  Future<void> act(String what, Future<Object?> Function() action) async {
    try {
      await action();
    } on DatabaseWriteFailure {
      fail('$what could not be written');
    } on Failure catch (failure) {
      expect(failure.code, startsWith('SEM-SESSION-'), reason: what);
    }
    timed(what);
  }

  for (final s in await h.sessions.listAll()) {
    switch (s.status) {
      case SessionStatus.paused:
        await act('resume', () => service.resume(s.id));
        await act('pause', () => service.pause(s.id));
        await act('resume again', () => service.resume(s.id));
        await act('complete', () => service.complete(s.id));
      case SessionStatus.planned when s.isParked:
        await act('start parked', () => service.start(s.id));
        await act('skip', () => service.skip(s.id, studiedMinutes: 5));
      case SessionStatus.planned:
        await act(
          'edit time',
          () => service.checkEditTime(
            s.id,
            h.now.add(const Duration(days: 1)),
            h.now.add(const Duration(days: 1, hours: 1)),
          ),
        );
        await act('start', () => service.start(s.id));
        await act(
          'complete it',
          () => service.complete(s.id, actualMinutes: 9),
        );
      case SessionStatus.active:
      case SessionStatus.completed:
      case SessionStatus.skipped:
        break;
    }
  }
  final open = [
    for (final i in await h.tasks.listAll())
      if (!i.task.isCompleted) i.task.id,
  ];
  await act('study now', () => service.studyNow(open.first));
  await appViews(h);
  timed('views afterwards');
  await h.service.accept(await h.service.generate());
  timed('accept');
  await appViews(h);
  timed('views after accept');
  await BackupRepository(h.db, clock: h.clock).export();
  timed('export again');
}
