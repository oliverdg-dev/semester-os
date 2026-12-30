import 'dart:math' as math;

import '../../../core/domain/statuses.dart';
import 'session_timing.dart';
import 'study_session.dart';

/// What can be done to a session (ARCHITECTURE §7).
enum SessionCommand {
  /// planned -> active.
  start,

  /// active -> paused.
  pause,

  /// paused -> active.
  resume,

  /// active or paused -> completed.
  complete,

  /// planned, active or paused -> skipped.
  skip,

  /// active or paused -> planned, keeping the studied time: "Pause and
  /// switch". The one live session slot (`one_live_session`) covers paused
  /// sessions too, so switching to another session cannot leave this one
  /// paused; it waits as a planned, pinned session and continues when started
  /// again.
  park,
}

/// What happens to the live session when another one starts (UX_FLOWS §7).
enum SwitchMode {
  /// "Pause and switch": [SessionCommand.park] the current session.
  park,

  /// "Finish and switch": [SessionCommand.complete] the current session.
  finish,
}

/// A command the session's state does not allow (completed -> anything,
/// skipped -> active, resume a running session...).
final class InvalidSessionTransition implements Exception {
  const InvalidSessionTransition(this.from, this.command);

  final SessionStatus from;
  final SessionCommand command;

  @override
  String toString() =>
      'InvalidSessionTransition(${from.name} -> ${command.name})';
}

/// The columns a transition writes. Everything that is not listed is left as
/// stored.
final class SessionPatch {
  const SessionPatch({
    required this.status,
    required this.startedAt,
    required this.endedAt,
    required this.segmentStartedAt,
    required this.accumulatedSeconds,
    required this.actualMinutes,
    this.isPinned,
  });

  final SessionStatus status;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final DateTime? segmentStartedAt;
  final int accumulatedSeconds;
  final int? actualMinutes;

  /// Non-null: also set `isPinned` (parking pins the session).
  final bool? isPinned;
}

/// The session state machine (ARCHITECTURE §7). Pure: [apply] turns a stored
/// session, a command and "now" into the columns to write, or throws
/// [InvalidSessionTransition]. The repository transaction and the
/// `one_live_session` index are the other two guards against an invalid state.
///
/// ```
/// planned --start--> active --pause--> paused --resume--> active
/// active|paused --complete--> completed
/// planned|active|paused --skip--> skipped
/// (a parked session, planned with studied time, can also be completed)
/// active|paused --park--> planned (pinned, studied time kept)
/// ```
abstract final class SessionStateMachine {
  /// Statuses [command] can run from.
  static Set<SessionStatus> sourcesOf(SessionCommand command) =>
      switch (command) {
        SessionCommand.start => const {SessionStatus.planned},
        SessionCommand.pause => const {SessionStatus.active},
        SessionCommand.resume => const {SessionStatus.paused},
        SessionCommand.complete || SessionCommand.park => const {
          SessionStatus.active,
          SessionStatus.paused,
        },
        SessionCommand.skip => const {
          SessionStatus.planned,
          SessionStatus.active,
          SessionStatus.paused,
        },
      };

  static bool canApply(SessionStatus from, SessionCommand command) =>
      sourcesOf(command).contains(from);

  /// The columns after [command] runs on [session] at [now].
  ///
  /// [actualMinutes] is what the student recorded: for complete the default is
  /// the elapsed time rounded to the nearest minute, for skip the default is 0
  /// ("Didn't start"; "Studied some" passes its value). The caller validates
  /// the range.
  static SessionPatch apply(
    StudySession session,
    SessionCommand command, {
    required DateTime now,
    int? actualMinutes,
  }) {
    // A parked session is a paused one for the student: it can be completed.
    final from = command == SessionCommand.complete && session.isParked
        ? SessionStatus.paused
        : session.status;
    if (!canApply(from, command)) {
      throw InvalidSessionTransition(session.status, command);
    }
    final nowMs = now.millisecondsSinceEpoch;
    // The running segment folded into the finished ones (0 when none runs).
    final folded = elapsedSeconds(session, nowMs);
    return switch (command) {
      SessionCommand.start => SessionPatch(
        status: SessionStatus.active,
        startedAt: session.startedAt ?? now,
        endedAt: null,
        segmentStartedAt: now,
        accumulatedSeconds: session.accumulatedSeconds,
        actualMinutes: null,
      ),
      SessionCommand.pause => SessionPatch(
        status: SessionStatus.paused,
        startedAt: session.startedAt,
        endedAt: null,
        segmentStartedAt: null,
        accumulatedSeconds: folded,
        actualMinutes: null,
      ),
      SessionCommand.resume => SessionPatch(
        status: SessionStatus.active,
        startedAt: session.startedAt,
        endedAt: null,
        segmentStartedAt: now,
        accumulatedSeconds: session.accumulatedSeconds,
        actualMinutes: null,
      ),
      SessionCommand.complete => SessionPatch(
        status: SessionStatus.completed,
        startedAt: session.startedAt,
        endedAt: _endedAt(session, now),
        segmentStartedAt: null,
        accumulatedSeconds: folded,
        actualMinutes: actualMinutes ?? defaultActualMinutes(folded),
      ),
      SessionCommand.skip => SessionPatch(
        status: SessionStatus.skipped,
        startedAt: session.startedAt,
        endedAt: _endedAt(session, now),
        segmentStartedAt: null,
        accumulatedSeconds: folded,
        actualMinutes: actualMinutes ?? 0,
      ),
      SessionCommand.park => SessionPatch(
        status: SessionStatus.planned,
        startedAt: session.startedAt,
        endedAt: null,
        segmentStartedAt: null,
        accumulatedSeconds: folded,
        actualMinutes: null,
        isPinned: true,
      ),
    };
  }

  /// `endedAt` never precedes `startedAt`, even when the clock moved back.
  static DateTime _endedAt(StudySession session, DateTime now) {
    final started = session.startedAt;
    if (started == null) return now;
    return DateTime.fromMillisecondsSinceEpoch(
      math.max(now.millisecondsSinceEpoch, started.millisecondsSinceEpoch),
      isUtc: true,
    );
  }
}
