import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../sessions/domain/session_timing.dart';
import '../../sessions/domain/study_session.dart';
import '../../tasks/domain/task.dart';

// What Today's next-action block says (UX_FLOWS §3). One pure function picks
// the state, so the precedence is written down once and tested without a
// widget. Pure Dart: "now" and the zone come in as arguments.

/// The local day a session belongs to: the day it really started, else the day
/// it was planned to start (ARCHITECTURE §7, Insights attribution). A session
/// that runs past midnight therefore counts on the day it began.
CivilDate sessionDay(StudySession session, ZoneConverter zone) => zone
    .fromInstant(
      (session.startedAt ?? session.plannedStart).millisecondsSinceEpoch,
    )
    .date;

/// The state of the next-action block.
sealed class NextAction {
  const NextAction();
}

/// A session is running: "Studying {task}", Pause, Complete.
final class ActiveNext extends NextAction {
  const ActiveNext(this.session);
  final StudySession session;
}

/// A session is paused: "Paused: {task}", Resume, Complete, Skip.
final class PausedNext extends NextAction {
  const PausedNext(this.session);
  final StudySession session;
}

/// The earliest planned session that has not ended: "Next: {task}", Start now.
final class UpcomingNext extends NextAction {
  const UpcomingNext(this.session);
  final StudySession session;
}

/// Two or more sessions slipped by: one summary, Re-plan, and Study now on
/// [task] (the most urgent open task) so a re-plan that places nothing is
/// never a loop.
final class WelcomeBackNext extends NextAction {
  const WelcomeBackNext(this.missed, this.task);
  final int missed;
  final Task task;
}

/// One session slipped by and nothing is upcoming: "A session slipped by".
final class SlippedNext extends NextAction {
  const SlippedNext();
}

/// Tasks are open and nothing is planned: Study now, Open Plan. [task] is the
/// most urgent open task (earliest deadline).
final class NoSessionsNext extends NextAction {
  const NoSessionsNext(this.task);
  final Task task;
}

/// No open task: Quick add.
final class NoTasksNext extends NextAction {
  const NoTasksNext();
}

/// Work to plan but no study times: Set study times.
final class NoStudyTimesNext extends NextAction {
  const NoStudyTimesNext();
}

/// Today's planned sessions are all finished: Plan tomorrow, or Open Plan
/// when [next] (a planned session on a later day) exists.
final class AllDoneNext extends NextAction {
  const AllDoneNext([this.next]);
  final StudySession? next;
}

/// The sessions that slipped by and have not been dealt with: planned sessions
/// of [openTaskIds] whose end passed ([isMissed]), minus those a later plan
/// accepted since. A plan accepted after a session was missed created
/// non-ad-hoc sessions after it (`createdAt` strictly later than the missed
/// session's own and not before its end), so the miss is part of history and
/// Today stops asking about it. The list is by planned start.
List<StudySession> unresolvedMissed(
  Iterable<StudySession> sessions, {
  required Set<String> openTaskIds,
  required int nowUtcMs,
}) {
  final all = sessions.toList();
  return [
    for (final m in missedSessions(all, nowUtcMs))
      if (openTaskIds.contains(m.taskId) &&
          !all.any(
            (s) =>
                s.id != m.id &&
                !s.isAdHoc &&
                s.createdAt.isAfter(m.createdAt) &&
                !s.createdAt.isBefore(m.plannedEnd),
          ))
        m,
  ];
}

/// Chooses the state of the next-action block. Precedence, first match wins:
///
/// 1. a running session ([ActiveNext]), then a paused one ([PausedNext]),
///    which includes a parked session whose end has passed: what the student
///    is doing now, or left half done, outranks everything;
/// 2. no open task ([NoTasksNext]);
/// 3. a planned session whose time includes this instant ([UpcomingNext]):
///    it leads even over a welcome back;
/// 4. two or more unresolved missed sessions, when there are study times to
///    plan with ([WelcomeBackNext]): one summary instead of an alarm each;
/// 5. a planned session later today ([UpcomingNext]);
/// 6. today's plan is done and a session is planned on a later day
///    ([AllDoneNext] with that session);
/// 7. a planned session on a later day ([UpcomingNext]): sessions that exist
///    beat "set study times", so a student who switched every study time off
///    still sees their plan;
/// 8. no study times ([NoStudyTimesNext]): nothing below it can be planned;
/// 9. one unresolved missed session ([SlippedNext]);
/// 10. a planned session finished today ([AllDoneNext]);
/// 11. otherwise ([NoSessionsNext]).
///
/// A planned session that has not ended, or ends this very instant, is
/// upcoming (it is missed only strictly after its end, so there is no gap).
/// Sessions of completed tasks never lead the block.
NextAction chooseNextAction({
  required Iterable<StudySession> sessions,
  required List<Task> openTasks,
  required bool hasStudyTimes,
  required int nowUtcMs,
  required ZoneConverter zone,
}) {
  final all = sessions.toList();
  for (final s in all) {
    if (s.status == SessionStatus.active) return ActiveNext(s);
  }
  final open = {for (final t in openTasks) t.id};
  for (final s in all) {
    if (s.status == SessionStatus.paused) return PausedNext(s);
  }
  // A parked session past its end waits to be resumed, finished or skipped:
  // it is a paused session in all but its stored status (never "missed").
  for (final s in all) {
    if (open.contains(s.taskId) && isParkedPastEnd(s, nowUtcMs)) {
      return PausedNext(s);
    }
  }
  if (openTasks.isEmpty) return const NoTasksNext();

  final upcoming = [
    for (final s in all)
      if (s.status == SessionStatus.planned &&
          open.contains(s.taskId) &&
          s.plannedEnd.millisecondsSinceEpoch >= nowUtcMs)
        s,
  ]..sort((a, b) => a.plannedStart.compareTo(b.plannedStart));
  final today = zone.fromInstant(nowUtcMs).date;

  if (upcoming.isNotEmpty &&
      upcoming.first.plannedStart.millisecondsSinceEpoch <= nowUtcMs) {
    return UpcomingNext(upcoming.first);
  }

  final missed = unresolvedMissed(all, openTaskIds: open, nowUtcMs: nowUtcMs);
  if (hasStudyTimes && missed.length >= 2) {
    return WelcomeBackNext(missed.length, openTasks.first);
  }

  bool laterDay(StudySession s) => sessionDay(s, zone) != today;
  if (upcoming.isNotEmpty && !laterDay(upcoming.first)) {
    return UpcomingNext(upcoming.first);
  }

  final doneToday = all.any(
    (s) =>
        !s.isAdHoc &&
        (s.status == SessionStatus.completed ||
            s.status == SessionStatus.skipped) &&
        sessionDay(s, zone) == today,
  );
  if (upcoming.isNotEmpty) {
    return doneToday
        ? AllDoneNext(upcoming.first)
        : UpcomingNext(upcoming.first);
  }

  if (!hasStudyTimes) return const NoStudyTimesNext();
  if (missed.length == 1) return const SlippedNext();
  return doneToday ? const AllDoneNext() : NoSessionsNext(openTasks.first);
}
