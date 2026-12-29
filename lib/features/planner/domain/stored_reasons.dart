import 'dart:convert';

import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../../core/time/civil_time.dart';
import '../../tasks/domain/task.dart';

/// The stored form of a session's "Why here?" reasons
/// (`study_sessions.reasons`, ARCHITECTURE §5): codes and values, never words.
///
/// `{"task": "<facts>", "r": [{"c": "deadlineSoon"}, {"c": "exam"}]}`
///
/// Only reasons that depend on the session and its own task are stored:
/// deadline, priority, importance and exam. `split`, `fits` and `highestScore`
/// describe other sessions or tasks, which change without this row being
/// written (a sibling is missed, say), so the review alone shows them.
///
/// Reasons are read later, so they keep only what cannot be derived then: day
/// counts come from the task's deadline, and `task` holds the task facts the
/// plan was made with. Once one of them changes, nothing is shown.

/// The facts of [task] the engine placed it by.
String _facts(Task task) =>
    '${task.deadline}|${task.type.name}|${task.priority.name}|'
    '${task.gradeWeightPct}|${task.estimatedMinutes}';

/// What Accept stores for a session of [task], or null when there is nothing.
String? encodeReasons(List<sched.SessionReason> reasons, Task task) {
  final kept = [for (final r in reasons) ?_encode(r)];
  return kept.isEmpty ? null : jsonEncode({'task': _facts(task), 'r': kept});
}

Map<String, Object>? _encode(sched.SessionReason reason) => switch (reason) {
  sched.OverdueReason() => {'c': 'overdue'},
  sched.DeadlineSoonReason() => {'c': 'deadlineSoon'},
  sched.HighPriorityReason() => {'c': 'highPriority'},
  sched.HighImportanceReason() => {'c': 'highImportance'},
  sched.ExamRevisionWindowReason() => {'c': 'exam'},
  sched.RevisionWindowExtendedReason() => {'c': 'examExtended'},
  sched.HighestScoreReason() ||
  sched.FitsBeforeDeadlineReason() ||
  sched.SplitLargeTaskReason() => null,
};

/// The reasons of [stored] that are still true at [now] for a session of
/// [task] that is planned on [sessionDate]. Empty for nothing stored, a task
/// that changed since, and anything unreadable (a damaged value, a code from a
/// later build). Never throws.
List<sched.SessionReason> decodeReasons(
  String? stored, {
  required Task task,
  required CivilDate sessionDate,
  required CivilDateTime now,
}) {
  if (stored == null) return const [];
  final Object? json;
  try {
    json = jsonDecode(stored);
  } on FormatException {
    return const [];
  }
  if (json case {'task': final String facts, 'r': final List<Object?> list}
      when facts == _facts(task)) {
    final deadline = task.deadline;
    final passed = deadline.compareTo(now) < 0;
    final reasons = <sched.SessionReason>[];
    for (final entry in list) {
      // Null drops a reason that is not true at [now].
      final sched.SessionReason? reason;
      switch (entry) {
        case {'c': 'overdue'}:
          // A westward zone change or a clock set back can undo it.
          reason = passed ? const sched.OverdueReason() : null;
        case {'c': 'deadlineSoon'}:
          reason = passed
              ? null
              : sched.DeadlineSoonReason(_days(now.date, deadline.date));
        case {'c': 'highPriority'}:
          reason = const sched.HighPriorityReason();
        case {'c': 'highImportance'}:
          // The number is not shown.
          reason = const sched.HighImportanceReason(1);
        case {'c': 'exam'}:
          final before = _days(sessionDate, deadline.date);
          reason = before < 0 ? null : sched.ExamRevisionWindowReason(before);
        case {'c': 'examExtended'}:
          reason = const sched.RevisionWindowExtendedReason();
        // Never written; dropped if present.
        case {'c': 'split' || 'fits' || 'highestScore'}:
          reason = null;
        default:
          return const [];
      }
      if (reason != null) reasons.add(reason);
    }
    return reasons;
  }
  return const [];
}

/// "Why here?" of a planned session nobody has begun: the [stored] reasons
/// that still hold, else when its task is due, while that is still ahead.
List<sched.SessionReason> sessionReasons(
  String? stored, {
  required Task task,
  required CivilDate sessionDate,
  required CivilDateTime now,
}) {
  final kept = decodeReasons(
    stored,
    task: task,
    sessionDate: sessionDate,
    now: now,
  );
  if (kept.isNotEmpty || task.deadline.compareTo(now) < 0) return kept;
  return [sched.DeadlineSoonReason(_days(now.date, task.deadline.date))];
}

/// [reasons] with "Due in n days" counted from [today], as session detail
/// counts it, not from the day the engine placed the session on.
List<sched.SessionReason> dueFromToday(
  List<sched.SessionReason> reasons, {
  required Task task,
  required CivilDate today,
}) => [
  for (final r in reasons)
    r is sched.DeadlineSoonReason
        ? sched.DeadlineSoonReason(_days(today, task.deadline.date))
        : r,
];

/// Civil days from [from] to [to]; daylight saving never changes the count.
int _days(CivilDate from, CivilDate to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
