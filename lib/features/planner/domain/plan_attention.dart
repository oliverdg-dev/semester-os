import '../../../core/domain/statuses.dart';
import '../../availability/domain/availability.dart';
import '../../sessions/domain/study_session.dart';
import '../../tasks/domain/task.dart';

/// Why "Your plan needs attention" shows (UX_FLOWS §6 "Triggers",
/// ARCHITECTURE §9). The banner is non-modal and the app never moves sessions
/// without Accept.
enum AttentionKind {
  /// A session was skipped.
  sessionSkipped,

  /// A planned session's end passed without it being started (derived from
  /// the clock).
  sessionMissed,

  /// A task was added.
  taskCreated,

  /// A task changed in a way the scheduler reads: type, estimate, priority,
  /// grade weight, or a completed task reopened. Title, description, subject
  /// and checklist edits do not count.
  taskEdited,

  /// A task was deleted.
  taskDeleted,

  /// A task was completed.
  taskCompleted,

  /// A task's deadline moved.
  deadlineChanged,

  /// A weekly study time was added, changed, switched on or off, or removed.
  availabilityChanged,

  /// A one-off busy time was added, changed or removed.
  busyTimeChanged,

  /// The time studied differs a lot from the time planned (Settings >
  /// Planning defaults), evaluated when a session completes or is skipped.
  effortDifference,

  /// "Study now" shortened or superseded a planned session.
  studyNow,

  /// A planned session was removed (session detail, or a conflict in the
  /// review): the plan no longer covers that time.
  sessionRemoved,

  /// A stored kind this build does not know.
  unknown,
}

/// One raised reason. [subjectId] is the task or session it is about; two
/// reasons of the same kind about different rows are different reasons.
final class AttentionReason {
  const AttentionReason(this.kind, [this.subjectId]);

  final AttentionKind kind;
  final String? subjectId;

  @override
  bool operator ==(Object other) =>
      other is AttentionReason &&
      other.kind == kind &&
      other.subjectId == subjectId;

  @override
  int get hashCode => Object.hash(kind, subjectId);

  @override
  String toString() => 'AttentionReason(${kind.name}, $subjectId)';
}

/// The state behind the banner: every reason raised since the plan was last
/// accepted, in the order they were raised, each once.
final class PlanAttention {
  const PlanAttention([this.reasons = const []]);

  final List<AttentionReason> reasons;

  /// There is something to answer; whether the banner shows is
  /// [planBannerShows].
  bool get needsAttention => reasons.isNotEmpty;

  bool has(AttentionKind kind) => reasons.any((r) => r.kind == kind);

  @override
  bool operator ==(Object other) =>
      other is PlanAttention && _sameReasons(other.reasons, reasons);

  @override
  int get hashCode => Object.hashAll(reasons);

  @override
  String toString() => 'PlanAttention($reasons)';
}

bool _sameReasons(List<AttentionReason> a, List<AttentionReason> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Whether [s] is part of the plan at [nowUtcMs]: running, paused or parked
/// (even past its planned end), or planned and not yet ended.
bool isInPlan(StudySession s, int nowUtcMs) =>
    s.status == SessionStatus.active ||
    s.status == SessionStatus.paused ||
    (s.status == SessionStatus.planned &&
        (s.isParked || s.plannedEnd.millisecondsSinceEpoch > nowUtcMs));

/// Whether there is a plan at all. The one definition the Plan screen, the
/// banner and the study-time triggers share.
bool planExists(Iterable<StudySession> sessions, int nowUtcMs) =>
    sessions.any((s) => isInPlan(s, nowUtcMs));

/// Whether the "Your plan needs attention" banner draws anything: there is a
/// reason, and either a plan to bring up to date or, where a first one is
/// offered ([firstPlan]), an open task to put in it. The one definition the
/// banner and Today's choice of banner share: a reason alone can stay for
/// months with nothing to show.
bool planBannerShows(
  PlanAttention attention, {
  required Iterable<StudySession> sessions,
  required Iterable<Task> tasks,
  required int nowUtcMs,
  bool firstPlan = true,
}) =>
    attention.needsAttention &&
    (planExists(sessions, nowUtcMs) ||
        (firstPlan && tasks.any((t) => !t.isCompleted)));

/// Where a service reports a trigger. The notifier behind the banner
/// implements it; tests pass a recording fake.
abstract interface class AttentionSink {
  /// Adds the reason unless it is already there. Returns true when it was new.
  bool raise(AttentionKind kind, [String? subjectId]);
}

/// The reasons that follow from tasks going from [before] to [after] (keyed by
/// task id). Created, deleted, completed, deadline moved and edited are told
/// apart; a change the scheduler does not read (title, description, subject,
/// In progress after a session starts) produces nothing.
List<AttentionReason> taskChanges(
  Map<String, Task> before,
  Iterable<Task> after,
) {
  final reasons = <AttentionReason>[];
  final seen = <String>{};
  for (final task in after) {
    seen.add(task.id);
    final old = before[task.id];
    if (old == null) {
      reasons.add(AttentionReason(AttentionKind.taskCreated, task.id));
      continue;
    }
    if (old.deadline != task.deadline) {
      reasons.add(AttentionReason(AttentionKind.deadlineChanged, task.id));
    }
    if (!old.isCompleted && task.isCompleted) {
      reasons.add(AttentionReason(AttentionKind.taskCompleted, task.id));
    } else if (old.isCompleted != task.isCompleted ||
        old.type != task.type ||
        old.estimatedMinutes != task.estimatedMinutes ||
        old.priority != task.priority ||
        old.gradeWeightPct != task.gradeWeightPct) {
      reasons.add(AttentionReason(AttentionKind.taskEdited, task.id));
    }
  }
  for (final id in before.keys) {
    if (!seen.contains(id)) {
      reasons.add(AttentionReason(AttentionKind.taskDeleted, id));
    }
  }
  return reasons;
}

/// A comparable fingerprint of the study windows (everything the planner reads
/// from them), so a stream that re-emits the same rows raises nothing.
Set<String> windowFingerprint(Iterable<StudyWindow> windows) => {
  for (final w in windows)
    '${w.id}|${w.dayOfWeek}|${w.startMinute}|${w.endMinute}|${w.isEnabled}',
};

/// The same for busy times.
Set<String> busyFingerprint(Iterable<BusyTime> busyTimes) => {
  for (final b in busyTimes)
    '${b.id}|${b.date.toIso()}|${b.startMinute}|${b.endMinute}',
};

/// Whether [actualMinutes] studied differs significantly from [plannedMinutes]
/// (Settings > Planning defaults, UX_FLOWS §4): the difference,
/// up or down, is at least [pct] percent of the planned minutes AND at least
/// [minutes] minutes. Both bounds are inclusive: 25 % of 120 is exactly 30, and
/// 30 minutes is exactly the minimum.
bool isSignificantDifference({
  required int plannedMinutes,
  required int actualMinutes,
  required int pct,
  required int minutes,
}) {
  final diff = (actualMinutes - plannedMinutes).abs();
  if (diff < minutes) return false;
  if (plannedMinutes <= 0) return true;
  return diff * 100 >= pct * plannedMinutes;
}
