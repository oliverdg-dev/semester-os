import 'package:semester_scheduler/semester_scheduler.dart'
    as sched
    show ProposedSession;

import '../../sessions/domain/study_session.dart';

/// An existing planned session a proposal would replace, as the diff sees it:
/// the id plus where it sits. Only unpinned, non-ad-hoc planned sessions that
/// begin at or after the proposal's `generatedAt` inside its horizon are
/// replaced (ARCHITECTURE §9).
final class PlannedSlot {
  const PlannedSlot({
    required this.sessionId,
    required this.taskId,
    required this.startUtcMs,
    required this.endUtcMs,
  });

  factory PlannedSlot.of(StudySession session) => PlannedSlot(
    sessionId: session.id,
    taskId: session.taskId,
    startUtcMs: session.plannedStart.millisecondsSinceEpoch,
    endUtcMs: session.plannedEnd.millisecondsSinceEpoch,
  );

  final String sessionId;
  final String taskId;
  final int startUtcMs;
  final int endUtcMs;

  @override
  bool operator ==(Object other) =>
      other is PlannedSlot &&
      other.sessionId == sessionId &&
      other.taskId == taskId &&
      other.startUtcMs == startUtcMs &&
      other.endUtcMs == endUtcMs;

  @override
  int get hashCode => Object.hash(sessionId, taskId, startUtcMs, endUtcMs);

  @override
  String toString() =>
      'PlannedSlot($sessionId, $taskId, $startUtcMs-$endUtcMs)';
}

/// A proposed session that has no counterpart among the replaced sessions.
final class AddedSession {
  const AddedSession(this.proposed);
  final sched.ProposedSession proposed;
}

/// A replaced session and the proposed session of the same task nearest to it
/// whose start or end differs.
final class MovedSession {
  const MovedSession(this.before, this.after);
  final PlannedSlot before;
  final sched.ProposedSession after;
}

/// A replaced session with no proposed counterpart: the plan no longer has it.
final class RemovedSession {
  const RemovedSession(this.before);
  final PlannedSlot before;
}

/// A replaced session the proposal puts back at exactly the same time.
final class UnchangedSession {
  const UnchangedSession(this.before, this.after);
  final PlannedSlot before;
  final sched.ProposedSession after;
}

/// What accepting a proposal changes compared with what is planned now
/// (UX_FLOWS §6: added / moved / removed). Every list is in a fixed order, so
/// the same two plans always diff the same way.
final class ProposalDiff {
  const ProposalDiff({
    this.added = const [],
    this.moved = const [],
    this.removed = const [],
    this.unchanged = const [],
  });

  final List<AddedSession> added;
  final List<MovedSession> moved;
  final List<RemovedSession> removed;
  final List<UnchangedSession> unchanged;

  bool get hasChanges =>
      added.isNotEmpty || moved.isNotEmpty || removed.isNotEmpty;

  /// Ids of every existing session the proposal replaces, whether it is put
  /// back unchanged, moved or removed.
  List<String> get replacedSessionIds => [
    for (final u in unchanged) u.before.sessionId,
    for (final m in moved) m.before.sessionId,
    for (final r in removed) r.before.sessionId,
  ];
}

/// Compares the sessions an accepted [proposed] plan would replace ([existing])
/// with the proposed ones.
///
/// Sessions are matched per task, nearest start first: every same-task pair is
/// ranked by `|start difference|`, then the earlier existing start, then the
/// earlier proposed start, then the position in the (sorted) existing list,
/// and the best pair still free is taken until no pair is left. An exact
/// match therefore always wins over a near one, two sessions of the same task
/// on the same day pair up in order, and ties never depend on input order.
/// Matched pairs with the same start and end are [UnchangedSession]; with a
/// different start or end [MovedSession]. What is left is [RemovedSession]
/// (existing) or [AddedSession] (proposed), including a task that is no longer
/// in the plan at all.
ProposalDiff diffProposal({
  required Iterable<PlannedSlot> existing,
  required Iterable<sched.ProposedSession> proposed,
}) {
  final olds = [...existing]..sort(_byExisting);
  final news = [...proposed]..sort(_byProposed);

  final proposedByTask = <String, List<int>>{};
  for (var i = 0; i < news.length; i++) {
    (proposedByTask[news[i].taskKey] ??= []).add(i);
  }

  final pairs = <_Pair>[];
  for (var i = 0; i < olds.length; i++) {
    for (final j in proposedByTask[olds[i].taskId] ?? const <int>[]) {
      pairs.add(
        _Pair(
          distance: (olds[i].startUtcMs - news[j].startUtcMs).abs(),
          oldIndex: i,
          newIndex: j,
        ),
      );
    }
  }
  // Indexes follow the sorted lists (start, end, id / task), so comparing
  // them is comparing starts, then ends, then ids.
  pairs.sort((a, b) {
    final byDistance = a.distance.compareTo(b.distance);
    if (byDistance != 0) return byDistance;
    final byOld = a.oldIndex.compareTo(b.oldIndex);
    return byOld != 0 ? byOld : a.newIndex.compareTo(b.newIndex);
  });

  final oldTaken = List.filled(olds.length, false);
  final newTaken = List.filled(news.length, false);
  final unchanged = <UnchangedSession>[];
  final moved = <MovedSession>[];
  for (final p in pairs) {
    if (oldTaken[p.oldIndex] || newTaken[p.newIndex]) continue;
    oldTaken[p.oldIndex] = true;
    newTaken[p.newIndex] = true;
    final before = olds[p.oldIndex];
    final after = news[p.newIndex];
    if (before.startUtcMs == after.startUtcMs &&
        before.endUtcMs == after.endUtcMs) {
      unchanged.add(UnchangedSession(before, after));
    } else {
      moved.add(MovedSession(before, after));
    }
  }

  unchanged.sort((a, b) => _byExisting(a.before, b.before));
  moved.sort((a, b) => _byExisting(a.before, b.before));
  return ProposalDiff(
    added: [
      for (var j = 0; j < news.length; j++)
        if (!newTaken[j]) AddedSession(news[j]),
    ],
    moved: moved,
    removed: [
      for (var i = 0; i < olds.length; i++)
        if (!oldTaken[i]) RemovedSession(olds[i]),
    ],
    unchanged: unchanged,
  );
}

final class _Pair {
  const _Pair({
    required this.distance,
    required this.oldIndex,
    required this.newIndex,
  });
  final int distance;
  final int oldIndex;
  final int newIndex;
}

int _byExisting(PlannedSlot a, PlannedSlot b) {
  final byStart = a.startUtcMs.compareTo(b.startUtcMs);
  if (byStart != 0) return byStart;
  final byEnd = a.endUtcMs.compareTo(b.endUtcMs);
  if (byEnd != 0) return byEnd;
  final byTask = a.taskId.compareTo(b.taskId);
  return byTask != 0 ? byTask : a.sessionId.compareTo(b.sessionId);
}

int _byProposed(sched.ProposedSession a, sched.ProposedSession b) {
  final byStart = a.startUtcMs.compareTo(b.startUtcMs);
  if (byStart != 0) return byStart;
  final byEnd = a.endUtcMs.compareTo(b.endUtcMs);
  return byEnd != 0 ? byEnd : a.taskKey.compareTo(b.taskKey);
}
