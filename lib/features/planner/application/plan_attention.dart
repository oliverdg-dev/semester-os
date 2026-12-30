import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/recompute_service.dart';
import '../../availability/domain/availability.dart';
import '../../dashboard/domain/next_action.dart' show unresolvedMissed;
import '../../sessions/domain/study_session.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../data/attention_store.dart';
import '../domain/plan_attention.dart';
import '../domain/remaining_effort.dart';
import 'plan_providers.dart';

/// The state behind the "Your plan needs attention" banner (UX_FLOWS §6,
/// ARCHITECTURE §9). It never generates or accepts a plan.
///
/// Triggers, each raised once per event:
/// - tasks: created, deleted, completed, deadline moved, or edited in a field
///   the scheduler reads, found by comparing every emission of the task list
///   with the previous one ([taskChanges]); the first emission is the baseline;
/// - study times and busy times: any difference in what the planner reads,
///   once a plan exists (sessions still ahead);
/// - sessions: skipped, a significant effort difference and "Study now" over a
///   planned session come from `SessionService` through [raise];
/// - missed: a parked or paused session whose end passed with work left
///   ([lapsedWithWorkLeft]) as the same kind, and a planned session whose end
///   passed
///   ([evaluateMissed], run at start, on every task list emission and on every
///   recompute: resume, date or zone change, the midnight timer): every
///   unresolved one
///   of an open task ([unresolvedMissed], the rule Today uses) that no Accept
///   has answered, so those that slipped while the app was closed count.
///
/// Nothing else raises it: a theme, notification or planning-default change,
/// a task's title, a session starting or pausing, and a plan Accept do not.
///
/// The reasons are stored (`attention_reasons`), so they survive a restart.
/// Repositories record them in the transaction of the change itself; this
/// notifier reads them back at start and after Accept, and stores the one kind
/// no write causes, a missed session. Accept (and "Close" on a plan that
/// changes nothing) empties the table in its own transaction, leaves the time
/// it did, so misses answered by it stay answered, and puts back what the new
/// plan did not solve.
///
/// The app root reads [planAttentionProvider] once so the watchers run.
class PlanAttentionNotifier extends Notifier<PlanAttention>
    implements AttentionSink {
  Map<String, Task>? _tasks;
  Set<String>? _windows;
  Set<String>? _busy;

  /// Bumped on every build, Accept and clear: a read that began before is
  /// dropped.
  int _epoch = 0;

  /// Raised while an Accept is being read back, so none of them is lost.
  Set<AttentionReason>? _meanwhile;

  @override
  PlanAttention build() {
    _epoch++;
    // A reason that could not be stored still shows in this run; log why.
    ref.watch(appDatabaseProvider).onReasonNotStored = ref
        .watch(errorLogProvider)
        .record;
    _tasks = null;
    _windows = null;
    _busy = null;

    _subscribe(
      ref.watch(taskRepositoryProvider).watchAll(),
      (items) => _onTasks([for (final i in items) i.task]),
    );
    final availability = ref.watch(availabilityRepositoryProvider);
    _subscribe(availability.watchWindows(), _onWindows);
    _subscribe(availability.watchBusyTimes(), _onBusyTimes);

    _subscribe(
      ref.watch(planServiceProvider).accepted,
      (_) => unawaited(_afterAccept()),
    );
    ref.listen(
      recomputeRevisionProvider,
      (_, _) => unawaited(evaluateMissed()),
    );
    unawaited(_restore());
    return const PlanAttention();
  }

  /// Puts the stored reasons back, ahead of anything raised meanwhile.
  Future<void> _restore() async {
    final epoch = _epoch;
    try {
      final stored = await readAttention(ref.read(appDatabaseProvider));
      if (!ref.mounted || epoch != _epoch || stored.isEmpty) return;
      state = PlanAttention([
        ...{...stored, ...state.reasons},
      ]);
    } on Object catch (error, stack) {
      if (ref.mounted) ref.read(errorLogProvider).record(error, stack);
    }
  }

  /// Takes what Accept left in the table. When the read fails the banner stays
  /// as it is.
  Future<void> _afterAccept() async {
    final epoch = ++_epoch;
    final meanwhile = _meanwhile = <AttentionReason>{};
    try {
      final stored = await readAttention(ref.read(appDatabaseProvider));
      if (!ref.mounted || epoch != _epoch) return;
      state = PlanAttention([
        ...{...stored, ...meanwhile},
      ]);
    } on Object catch (error, stack) {
      if (ref.mounted) ref.read(errorLogProvider).record(error, stack);
    } finally {
      // A newer Accept's read owns the set now; leave it.
      if (identical(_meanwhile, meanwhile)) _meanwhile = null;
    }
  }

  void _subscribe<T>(Stream<T> stream, void Function(T) onData) {
    // A failing read surfaces on the screens that show the same data; the
    // banner just misses that change.
    final sub = stream.listen(onData, onError: (Object _) {});
    ref.onDispose(sub.cancel);
  }

  @override
  bool raise(AttentionKind kind, [String? subjectId]) {
    if (!ref.mounted) return false;
    final reason = AttentionReason(kind, subjectId);
    _meanwhile?.add(reason);
    if (state.reasons.contains(reason)) return false;
    state = PlanAttention([...state.reasons, reason]);
    // Every other kind was stored by the write that caused it.
    if (kind == AttentionKind.sessionMissed) unawaited(_store(reason));
    return true;
  }

  Future<void> _store(AttentionReason reason) async {
    await recordAttention(ref.read(appDatabaseProvider), [reason]);
  }

  /// Empties the banner without touching the table.
  @visibleForTesting
  void clear() {
    if (!ref.mounted) return;
    _epoch++;
    if (state.needsAttention) state = const PlanAttention();
  }

  /// Raises [AttentionKind.sessionMissed] for each planned session that slipped
  /// by (derived from the clock, ±1 minute exact): [unresolvedMissed] over the
  /// open tasks, minus what an Accept answered. Tasks are read from the
  /// database, so it does not depend on what the task stream has delivered.
  Future<void> evaluateMissed() async {
    final epoch = _epoch;
    final now = ref.read(clockProvider).now().toUtc().millisecondsSinceEpoch;
    final List<StudySession> sessions;
    final List<Task> open;
    final int? answered;
    try {
      sessions = await ref.read(studySessionRepositoryProvider).listAll();
      open = [
        for (final i in await ref.read(taskRepositoryProvider).listAll())
          if (!i.task.isCompleted) i.task,
      ];
      answered = await readAnswered(ref.read(appDatabaseProvider), now);
    } on Object catch (error, stack) {
      if (ref.mounted) ref.read(errorLogProvider).record(error, stack);
      return;
    }
    if (!ref.mounted || epoch != _epoch) return;
    for (final (s, since) in [
      for (final s in unresolvedMissed(
        sessions,
        openTaskIds: {for (final t in open) t.id},
        nowUtcMs: now,
      ))
        (s, s.plannedEnd.millisecondsSinceEpoch),
      for (final s in lapsedWithWorkLeft(open, sessions, nowUtcMs: now))
        (s, stoppedCoveringAtUtcMs(s, now)),
    ]) {
      if (answered != null && since <= answered) continue;
      raise(AttentionKind.sessionMissed, s.id);
    }
  }

  void _onTasks(List<Task> tasks) {
    final before = _tasks;
    _tasks = {for (final t in tasks) t.id: t};
    if (before != null) {
      for (final r in taskChanges(before, tasks)) {
        raise(r.kind, r.subjectId);
      }
    }
    // The first emission is the start; a later one may have reopened a task.
    unawaited(evaluateMissed());
  }

  void _onWindows(List<StudyWindow> windows) {
    final now = windowFingerprint(windows);
    final before = _windows;
    _windows = now;
    if (before != null && !setEquals(before, now)) {
      unawaited(_raiseIfPlan(AttentionKind.availabilityChanged));
    }
  }

  void _onBusyTimes(List<BusyTime> busy) {
    final now = busyFingerprint(busy);
    final before = _busy;
    _busy = now;
    if (before != null && !setEquals(before, now)) {
      unawaited(_raiseIfPlan(AttentionKind.busyTimeChanged));
    }
  }

  /// Study times and busy times only matter to a plan that exists
  /// ([planExists]): with none, there is nothing to bring up to date and the
  /// first plan will use them.
  Future<void> _raiseIfPlan(AttentionKind kind) async {
    final sessions = await ref.read(studySessionRepositoryProvider).listAll();
    if (!ref.mounted) return;
    final now = ref.read(clockProvider).now().millisecondsSinceEpoch;
    if (planExists(sessions, now)) raise(kind);
  }
}

final planAttentionProvider =
    NotifierProvider<PlanAttentionNotifier, PlanAttention>(
      PlanAttentionNotifier.new,
    );
