import 'dart:math' as math;

import 'package:semester_scheduler/semester_scheduler.dart'
    show begunStillCovers;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/statuses.dart';
import 'study_session.dart';

// The session clock (ARCHITECTURE §7). Pure Dart: every function takes "now"
// as UTC epoch milliseconds, so tests move the clock by hand and nothing here
// reads the real one. Nothing is written per tick: elapsed time is derived
// from the stored columns every time it is shown.

const _msPerSecond = Duration.millisecondsPerSecond;
const _secondsPerMinute = Duration.secondsPerMinute;

/// Seconds the running segment of [session] has lasted at [nowUtcMs], or 0 when
/// no segment runs. Never negative: a clock moved back (so now is before the
/// segment start) reads 0 instead of a negative duration, and time resumes
/// counting once the clock passes the segment start again.
int segmentSeconds(StudySession session, int nowUtcMs) {
  final segment = session.segmentStartedAt;
  if (segment == null) return 0;
  return math.max(0, nowUtcMs - segment.millisecondsSinceEpoch) ~/ _msPerSecond;
}

/// Seconds studied in [session] at [nowUtcMs] (ARCHITECTURE §7): the finished
/// segments plus the running one, never negative.
int elapsedSeconds(StudySession session, int nowUtcMs) =>
    session.accumulatedSeconds + segmentSeconds(session, nowUtcMs);

/// Whether a running, paused or parked [session] still covers its planned
/// minutes at [nowUtcMs] ([begunStillCovers], the scheduler's rule).
bool stillCovers(StudySession session, int nowUtcMs) => begunStillCovers(
  running: session.status == SessionStatus.active,
  plannedEndUtcMs: session.plannedEnd.millisecondsSinceEpoch,
  nowUtcMs: nowUtcMs,
);

/// The minutes the Complete sheet starts with: elapsed time rounded to the
/// nearest minute, halves up (89 s is 1, 90 s is 2).
int defaultActualMinutes(int elapsedSeconds) =>
    (elapsedSeconds + _secondsPerMinute ~/ 2) ~/ _secondsPerMinute;

/// Why the app must ask before recording a running session (ARCHITECTURE §7,
/// UX_FLOWS §7 "Long-session dialog"): the timer was probably left on.
final class LongRunningGuard {
  const LongRunningGuard({
    required this.segmentSeconds,
    required this.plannedMinutes,
  });

  /// How long the running segment has lasted.
  final int segmentSeconds;
  final int plannedMinutes;

  /// What the dialog pre-fills: the planned duration, never the elapsed time.
  int get prefillMinutes => plannedMinutes;

  @override
  bool operator ==(Object other) =>
      other is LongRunningGuard &&
      other.segmentSeconds == segmentSeconds &&
      other.plannedMinutes == plannedMinutes;

  @override
  int get hashCode => Object.hash(segmentSeconds, plannedMinutes);

  @override
  String toString() =>
      'LongRunningGuard(segment ${segmentSeconds}s, planned $plannedMinutes)';
}

/// The guard for [session] at [nowUtcMs], or null. It applies to an active
/// session whose running segment lasted longer than the planned minutes plus
/// [AppLimits.longSessionGuardMinutes] (strictly longer: exactly +60 minutes
/// is still fine). The decision is derived from the stored `segmentStartedAt`,
/// so it holds after a restart too. A paused session runs no segment: the
/// student paused on purpose, so there is nothing to confirm.
LongRunningGuard? longRunningGuard(StudySession session, int nowUtcMs) {
  if (session.status != SessionStatus.active) return null;
  final running = segmentSeconds(session, nowUtcMs);
  final limit =
      (session.plannedMinutes + AppLimits.longSessionGuardMinutes) *
      _secondsPerMinute;
  if (running <= limit) return null;
  return LongRunningGuard(
    segmentSeconds: running,
    plannedMinutes: session.plannedMinutes,
  );
}

/// Missed is derived, never stored (ARCHITECTURE §7): a planned session whose
/// planned end is strictly before [nowUtcMs]. A parked session (studied in
/// part, then switched away from) is not missed: it is waiting to continue.
bool isMissed(StudySession session, int nowUtcMs) =>
    session.status == SessionStatus.planned &&
    !session.isParked &&
    session.plannedEnd.millisecondsSinceEpoch < nowUtcMs;

/// A parked session (studied in part, then switched away from) whose planned
/// end has passed. It is not missed: Today shows it as a paused session, with
/// Resume, Complete and Skip, because the studied time is still owed an answer.
bool isParkedPastEnd(StudySession session, int nowUtcMs) =>
    session.isParked && session.plannedEnd.millisecondsSinceEpoch < nowUtcMs;

/// The missed sessions among [sessions] at [nowUtcMs], by planned start, then
/// planned end, then id.
List<StudySession> missedSessions(
  Iterable<StudySession> sessions,
  int nowUtcMs,
) =>
    [
      for (final s in sessions)
        if (isMissed(s, nowUtcMs)) s,
    ]..sort((a, b) {
      final byStart = a.plannedStart.compareTo(b.plannedStart);
      if (byStart != 0) return byStart;
      final byEnd = a.plannedEnd.compareTo(b.plannedEnd);
      return byEnd != 0 ? byEnd : a.id.compareTo(b.id);
    });

/// The earliest instant after which a planned session that is not missed yet
/// becomes missed (its planned end), or null when none will. A screen that
/// wants to update the moment a session slips schedules a timer for it.
int? nextMissedAtUtcMs(Iterable<StudySession> sessions, int nowUtcMs) {
  int? next;
  for (final s in sessions) {
    if (s.status != SessionStatus.planned || s.isParked) continue;
    final end = s.plannedEnd.millisecondsSinceEpoch;
    if (end < nowUtcMs) continue;
    if (next == null || end < next) next = end;
  }
  return next;
}

/// The session the student is working on: the running one, else the paused
/// one, else a parked session whose end has passed (shown as paused, never as
/// missed). One definition for Today's next-action block and the mini session
/// bar. A parked session counts only for a task in [openTaskIds] (a finished
/// task's leftovers lead nothing); null means every task counts.
StudySession? workingSession(
  Iterable<StudySession> sessions,
  int nowUtcMs, {
  Set<String>? openTaskIds,
}) {
  final all = sessions.toList();
  for (final status in [SessionStatus.active, SessionStatus.paused]) {
    for (final s in all) {
      if (s.status == status) return s;
    }
  }
  for (final s in all) {
    if ((openTaskIds?.contains(s.taskId) ?? true) &&
        isParkedPastEnd(s, nowUtcMs)) {
      return s;
    }
  }
  return null;
}

/// The first instant after a parked or paused session's planned end (a parked
/// one then starts reading as paused, and neither covers any work), later than
/// [nowUtcMs], or null when none will.
int? nextParkedPastEndUtcMs(Iterable<StudySession> sessions, int nowUtcMs) {
  int? next;
  for (final s in sessions) {
    if (!s.isParked && s.status != SessionStatus.paused) continue;
    final at = s.plannedEnd.millisecondsSinceEpoch + 1;
    if (at <= nowUtcMs) continue;
    if (next == null || at < next) next = at;
  }
  return next;
}

/// True once the studied time has reached the planned duration (the timer then
/// says so; it keeps counting).
bool plannedTimeReached(StudySession session, int nowUtcMs) =>
    elapsedSeconds(session, nowUtcMs) >=
    session.plannedMinutes * _secondsPerMinute;

/// Seconds studied beyond the planned duration, never negative.
int secondsOverPlanned(StudySession session, int nowUtcMs) => math.max(
  0,
  elapsedSeconds(session, nowUtcMs) -
      session.plannedMinutes * _secondsPerMinute,
);
