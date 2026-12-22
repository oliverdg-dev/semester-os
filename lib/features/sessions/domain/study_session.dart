import '../../../core/domain/statuses.dart';
import '../../../core/domain/validation.dart';

/// A block of study time for a task (ARCHITECTURE §5, §7): planned by the
/// scheduler, pinned or placed by the student, ad-hoc ("Study now"), or live.
/// Instants are UTC. This entity only carries the stored columns; what a
/// session may do next is `SessionStateMachine`, and how long it ran is
/// `elapsedSeconds` (session_timing.dart).
final class StudySession {
  const StudySession({
    required this.id,
    required this.taskId,
    required this.plannedStart,
    required this.plannedEnd,
    required this.status,
    required this.isPinned,
    required this.isAdHoc,
    required this.startedAt,
    required this.endedAt,
    required this.segmentStartedAt,
    required this.accumulatedSeconds,
    required this.actualMinutes,
    required this.createdAt,
    required this.updatedAt,
    this.reasons,
  });

  /// Why the accepted plan chose this slot, as stored (read it with
  /// `decodeReasons`); null for a slot the planner did not choose, and for one
  /// whose only reasons were split, fits or highestScore, which are not stored.
  final String? reasons;

  final String id;
  final String taskId;
  final DateTime plannedStart;
  final DateTime plannedEnd;
  final SessionStatus status;
  final bool isPinned;
  final bool isAdHoc;

  /// When the student really started and (for completed or skipped sessions)
  /// finished.
  final DateTime? startedAt;
  final DateTime? endedAt;

  /// Start of the running segment; set exactly while [status] is active.
  final DateTime? segmentStartedAt;

  /// Seconds studied in earlier, finished segments.
  final int accumulatedSeconds;

  /// Minutes the student recorded on completing or skipping.
  final int? actualMinutes;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Whole planned minutes (never negative).
  int get plannedMinutes => plannedEnd.difference(plannedStart).inMinutes;

  /// Active or paused: the session the `one_live_session` index guards.
  bool get isLive =>
      status == SessionStatus.active || status == SessionStatus.paused;

  /// The student has started it, however little was studied.
  bool get hasBegun => startedAt != null || accumulatedSeconds > 0;

  /// The one rule for what an accepted plan may delete and replace: a planned
  /// session nobody pinned, started or created with "Study now". The pin alone
  /// does not protect studied time (installed databases hold unpinned parked
  /// rows). `StudySessionRepository.plannedFrom` repeats it in SQL.
  bool get planMayReplace =>
      status == SessionStatus.planned && !isPinned && !isAdHoc && !hasBegun;

  /// A planned session the student studied part of and switched away from
  /// ("Pause and switch", ARCHITECTURE §7): back to planned with its first
  /// `startedAt` and the studied `accumulatedSeconds` kept, so starting it
  /// again continues. It is never shown as Missed.
  bool get isParked => status == SessionStatus.planned && hasBegun;
}

/// What a session row is created from. Used by the planner (accepted
/// proposals), "Study now" and the session service later; tests use it to put
/// a session in any state.
final class NewStudySession {
  const NewStudySession({
    required this.taskId,
    required this.plannedStart,
    required this.plannedEnd,
    this.status = SessionStatus.planned,
    this.isPinned = false,
    this.isAdHoc = false,
    this.startedAt,
    this.endedAt,
    this.segmentStartedAt,
    this.accumulatedSeconds = 0,
    this.actualMinutes,
    this.reasons,
  });

  final String? reasons;

  static const plannedEndField = 'plannedEnd';
  static const segmentStartedAtField = 'segmentStartedAt';
  static const accumulatedSecondsField = 'accumulatedSeconds';
  static const actualMinutesField = 'actualMinutes';
  static const endedAtField = 'endedAt';

  final String taskId;
  final DateTime plannedStart;
  final DateTime plannedEnd;
  final SessionStatus status;
  final bool isPinned;
  final bool isAdHoc;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final DateTime? segmentStartedAt;
  final int accumulatedSeconds;
  final int? actualMinutes;

  /// Every problem with this input (the schema's CHECK constraints, refused
  /// before SQLite sees them).
  List<FieldIssue> validate() => [
    if (!plannedEnd.isAfter(plannedStart))
      const FieldIssue(plannedEndField, IssueKind.outOfRange),
    if ((status == SessionStatus.active) != (segmentStartedAt != null))
      const FieldIssue(segmentStartedAtField, IssueKind.invalid),
    if (accumulatedSeconds < 0)
      const FieldIssue(accumulatedSecondsField, IssueKind.outOfRange),
    if (actualMinutes != null && actualMinutes! < 0)
      const FieldIssue(actualMinutesField, IssueKind.outOfRange),
    if (startedAt != null && endedAt != null && endedAt!.isBefore(startedAt!))
      const FieldIssue(endedAtField, IssueKind.outOfRange),
  ];
}
