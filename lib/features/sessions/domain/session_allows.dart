import '../../../core/domain/statuses.dart';
import 'session_timing.dart';
import 'study_session.dart';

/// What the student may do with a session right now (UX_FLOWS §6 "Session
/// detail", §7). One definition for the detail screen; the state machine still
/// refuses anything else, so a stale screen cannot write an illegal change.
///
/// - Upcoming (planned, never started, not yet ended): start, pin or unpin,
///   edit time, skip, remove.
/// - Missed (planned, never started, ended): the same, minus pin (a pin on a
///   slot that already passed protects nothing).
/// - Parked (studied in part, then switched away from): start again (resume),
///   complete or skip. Its time and studied minutes stay, so no edit or remove.
/// - Active: pause, complete, skip. Paused: resume, complete, skip.
/// - A begun session of a completed task is only finished: no start or resume.
/// - Completed and skipped: nothing; the screen only reports.
final class SessionAllows {
  const SessionAllows({
    this.start = false,
    this.pause = false,
    this.resume = false,
    this.complete = false,
    this.skip = false,
    this.pin = false,
    this.editTime = false,
    this.remove = false,
  });

  final bool start;
  final bool pause;
  final bool resume;
  final bool complete;
  final bool skip;

  /// Pin or unpin.
  final bool pin;
  final bool editTime;
  final bool remove;

  /// A finished session: nothing to do.
  bool get isEmpty =>
      !(start ||
          pause ||
          resume ||
          complete ||
          skip ||
          pin ||
          editTime ||
          remove);

  /// What [session] allows at [nowUtcMs].
  factory SessionAllows.of(
    StudySession session,
    int nowUtcMs, {
    bool taskCompleted = false,
  }) {
    switch (session.status) {
      case SessionStatus.completed:
      case SessionStatus.skipped:
        return const SessionAllows();
      case SessionStatus.active:
        return const SessionAllows(pause: true, complete: true, skip: true);
      case SessionStatus.paused:
        return SessionAllows(
          resume: !taskCompleted,
          complete: true,
          skip: true,
        );
      case SessionStatus.planned:
        if (session.isParked) {
          return SessionAllows(
            start: !taskCompleted,
            complete: true,
            skip: true,
          );
        }
        final missed = isMissed(session, nowUtcMs);
        return SessionAllows(
          start: true,
          skip: true,
          pin: !missed,
          editTime: true,
          remove: true,
        );
    }
  }
}
