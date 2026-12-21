import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock_provider.dart';
import '../../../core/time/recompute_service.dart';
import '../../../core/time/zone_converter.dart';
import '../../availability/domain/availability.dart';
import '../../sessions/domain/session_timing.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../domain/plan_attention.dart';
import '../domain/upcoming_agenda.dart';
import 'plan_providers.dart';

/// Where the missed-session trigger starts counting (the instant after which a
/// planned session's end makes it newly missed). Null means "app start". A
/// later batch can feed the persisted time of the last app open, so sessions
/// that slipped by while the app was closed raise the banner too.
final attentionBaselineProvider = Provider<DateTime?>((ref) => null);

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
/// - missed: a planned session whose end passed since the last evaluation
///   ([evaluateMissed], run on every recompute: resume, date or zone change,
///   timer tick).
///
/// Nothing else raises it: a theme, notification or planning-default change,
/// a task's title, a session starting or pausing, and a plan Accept do not.
/// Accept clears every reason (the plan now accounts for them). The state is
/// in memory: after a restart the banner starts empty, and reasons raised
/// before it are lost (a persisted flag needs a schema change, TODOS.md).
///
/// The app root reads [planAttentionProvider] once so the watchers run.
class PlanAttentionNotifier extends Notifier<PlanAttention>
    implements AttentionSink {
  Map<String, Task>? _tasks;
  Set<String>? _windows;
  Set<String>? _busy;
  late int _missedBaselineMs;

  @override
  PlanAttention build() {
    final clock = ref.watch(clockProvider);
    _missedBaselineMs = (ref.watch(attentionBaselineProvider) ?? clock.now())
        .toUtc()
        .millisecondsSinceEpoch;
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

    _subscribe(ref.watch(planServiceProvider).accepted, (_) => clear());
    ref.listen(
      recomputeRevisionProvider,
      (_, _) => unawaited(evaluateMissed()),
    );
    return const PlanAttention();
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
    if (state.reasons.contains(reason)) return false;
    state = PlanAttention([...state.reasons, reason]);
    return true;
  }

  /// Hides the banner: the plan was accepted. Sessions missed up to now are
  /// part of that plan and do not raise it again.
  void clear() {
    if (!ref.mounted) return;
    _missedBaselineMs = ref
        .read(clockProvider)
        .now()
        .toUtc()
        .millisecondsSinceEpoch;
    if (state.needsAttention) state = const PlanAttention();
  }

  /// Raises [AttentionKind.sessionMissed] for each planned session whose end
  /// passed since the last evaluation (derived from the clock, ±1 minute
  /// exact). Run on every recompute.
  Future<void> evaluateMissed() async {
    final now = ref.read(clockProvider).now().toUtc().millisecondsSinceEpoch;
    final from = _missedBaselineMs;
    final sessions = await ref.read(studySessionRepositoryProvider).listAll();
    if (!ref.mounted) return;
    for (final s in missedSessions(sessions, now)) {
      if (s.plannedEnd.millisecondsSinceEpoch >= from) {
        raise(AttentionKind.sessionMissed, s.id);
      }
    }
    _missedBaselineMs = now;
  }

  void _onTasks(List<Task> tasks) {
    final before = _tasks;
    _tasks = {for (final t in tasks) t.id: t};
    if (before == null) return;
    for (final r in taskChanges(before, tasks)) {
      raise(r.kind, r.subjectId);
    }
  }

  void _onWindows(List<StudyWindow> windows) {
    final now = windowFingerprint(windows);
    final before = _windows;
    _windows = now;
    if (before != null && !_equal(before, now)) {
      unawaited(_raiseIfPlan(AttentionKind.availabilityChanged));
    }
  }

  void _onBusyTimes(List<BusyTime> busy) {
    final now = busyFingerprint(busy);
    final before = _busy;
    _busy = now;
    if (before != null && !_equal(before, now)) {
      unawaited(_raiseIfPlan(AttentionKind.busyTimeChanged));
    }
  }

  /// Study times and busy times only matter to a plan that exists (sessions
  /// still ahead, as the Plan screen lists them): with none, there is nothing
  /// to bring up to date and the first plan will use them.
  Future<void> _raiseIfPlan(AttentionKind kind) async {
    final sessions = await ref.read(studySessionRepositoryProvider).listAll();
    if (!ref.mounted) return;
    final ahead = upcomingAgenda(
      sessions,
      nowUtcMs: ref.read(clockProvider).now().millisecondsSinceEpoch,
      zone: ref.read(zoneConverterProvider),
    );
    if (ahead.isNotEmpty) raise(kind);
  }

  bool _equal(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}

final planAttentionProvider =
    NotifierProvider<PlanAttentionNotifier, PlanAttention>(
      PlanAttentionNotifier.new,
    );
