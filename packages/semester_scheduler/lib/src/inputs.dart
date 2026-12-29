import 'civil_time.dart';
import 'scheduler_config.dart';
import 'task_kind.dart';
import 'value_equality.dart';
import 'zone_converter.dart';

const int _msPerSecond = 1000;

/// Lifecycle state of an existing study session (ARCHITECTURE §7).
enum SessionStatus { planned, active, paused, completed, skipped }

/// An incomplete, non-deleted task. Referenced by the caller's opaque [key];
/// the engine never invents ids (SCHEDULING_ALGORITHM §1).
final class PlanTask with ValueEquality {
  PlanTask({
    required this.key,
    required this.type,
    required this.priority,
    required this.deadline,
    required this.remainingEffortMinutes,
    required this.createdAtUtcMs,
    this.gradeWeightPct,
  }) {
    if (key.isEmpty) throw ArgumentError.value(key, 'key', 'must not be empty');
    if (remainingEffortMinutes < 0) {
      throw ArgumentError.value(
        remainingEffortMinutes,
        'remainingEffortMinutes',
        'must not be negative',
      );
    }
    final pct = gradeWeightPct;
    if (pct != null && (pct < 0 || pct > 100)) {
      throw ArgumentError.value(pct, 'gradeWeightPct', 'must be 0..100');
    }
  }

  final String key;
  final TaskType type;
  final TaskPriority priority;

  /// Share of the final grade, 0..100, or null when the student did not say.
  final int? gradeWeightPct;

  /// Civil deadline; a date-only deadline is 23:59 of that date.
  final CivilDateTime deadline;

  /// Effort not yet done, computed by the app (SCHEDULING_ALGORITHM §2).
  final int remainingEffortMinutes;

  /// UTC epoch milliseconds; breaks score ties (earlier first).
  final int createdAtUtcMs;

  @override
  List<Object?> get props => [
    key,
    type,
    priority,
    gradeWeightPct,
    deadline,
    remainingEffortMinutes,
    createdAtUtcMs,
  ];
}

/// An existing, non-deleted study session.
final class ExistingSession with ValueEquality {
  ExistingSession({
    required this.key,
    required this.taskKey,
    required this.plannedStartUtcMs,
    required this.plannedEndUtcMs,
    required this.status,
    this.isPinned = false,
    this.isAdHoc = false,
    this.segmentStartedAtUtcMs,
    this.accumulatedSeconds = 0,
    this.startedAtUtcMs,
    this.endedAtUtcMs,
    this.studiedMinutes,
  }) {
    if (key.isEmpty) throw ArgumentError.value(key, 'key', 'must not be empty');
    if (plannedEndUtcMs < plannedStartUtcMs) {
      throw ArgumentError.value(
        plannedEndUtcMs,
        'plannedEndUtcMs',
        'must not be before the start',
      );
    }
    if (accumulatedSeconds < 0) {
      throw ArgumentError.value(
        accumulatedSeconds,
        'accumulatedSeconds',
        'must not be negative',
      );
    }
    final studied = studiedMinutes;
    if (studied != null && studied < 0) {
      throw ArgumentError.value(
        studied,
        'studiedMinutes',
        'must not be negative',
      );
    }
    final started = startedAtUtcMs;
    final ended = endedAtUtcMs;
    if (started != null && ended != null && ended < started) {
      throw ArgumentError.value(
        ended,
        'endedAtUtcMs',
        'must not be before startedAtUtcMs',
      );
    }
  }

  /// The caller's opaque id for this session; echoed in warnings.
  final String key;
  final String taskKey;
  final int plannedStartUtcMs;
  final int plannedEndUtcMs;
  final SessionStatus status;
  final bool isPinned;
  final bool isAdHoc;
  final int? segmentStartedAtUtcMs;
  final int accumulatedSeconds;

  /// When the student really started and finished (completed or skipped
  /// sessions). When both are present they, not the planned times, are the busy
  /// interval of the session (SCHEDULING_ALGORITHM §4 step 4).
  final int? startedAtUtcMs;
  final int? endedAtUtcMs;

  /// The minutes the student recorded as studied, or null when none were. A
  /// completed session counts these toward its day, not the clock time it was
  /// open (SCHEDULING_ALGORITHM §4).
  final int? studiedMinutes;

  /// Seconds studied at [nowUtcMs]: the finished segments plus the running one.
  int studiedSecondsAt(int nowUtcMs) {
    final segment = segmentStartedAtUtcMs;
    final running = segment != null && nowUtcMs > segment
        ? (nowUtcMs - segment) ~/ _msPerSecond
        : 0;
    return accumulatedSeconds + running;
  }

  /// Studied in part: a planned one like this was set aside.
  bool get hasBegun => startedAtUtcMs != null || accumulatedSeconds > 0;

  /// Real planned minutes (whole minutes, never negative).
  int get plannedMinutes =>
      (plannedEndUtcMs - plannedStartUtcMs) ~/ msPerMinute;

  @override
  List<Object?> get props => [
    key,
    taskKey,
    plannedStartUtcMs,
    plannedEndUtcMs,
    status,
    isPinned,
    isAdHoc,
    segmentStartedAtUtcMs,
    accumulatedSeconds,
    startedAtUtcMs,
    endedAtUtcMs,
    studiedMinutes,
  ];
}

/// A weekly study window. Bounds are civil minutes of the day; [endMinute] may
/// be 1440 (the next midnight). A zero-length window is accepted and ignored.
final class AvailabilityWindow with ValueEquality {
  AvailabilityWindow({
    required this.dayOfWeek,
    required this.startMinute,
    required this.endMinute,
    this.enabled = true,
  }) {
    if (dayOfWeek < 1 || dayOfWeek > 7) {
      throw ArgumentError.value(dayOfWeek, 'dayOfWeek', 'must be 1..7');
    }
    _checkWindow(startMinute, endMinute);
  }

  /// ISO weekday: 1 = Monday ... 7 = Sunday.
  final int dayOfWeek;
  final int startMinute;
  final int endMinute;
  final bool enabled;

  @override
  List<Object?> get props => [dayOfWeek, startMinute, endMinute, enabled];
}

/// A one-off busy window on a date (subtracted from availability).
final class AvailabilityException with ValueEquality {
  AvailabilityException({
    required this.date,
    required this.startMinute,
    required this.endMinute,
  }) {
    _checkWindow(startMinute, endMinute);
  }

  final CivilDate date;
  final int startMinute;
  final int endMinute;

  @override
  List<Object?> get props => [date, startMinute, endMinute];
}

void _checkWindow(int startMinute, int endMinute) {
  if (startMinute < 0 || startMinute > minutesPerDay) {
    throw ArgumentError.value(startMinute, 'startMinute', 'must be 0..1440');
  }
  if (endMinute < startMinute || endMinute > minutesPerDay) {
    throw ArgumentError.value(
      endMinute,
      'endMinute',
      'must be between the start and 1440',
    );
  }
}

/// The user settings that feed the engine.
final class SchedulerSettings with ValueEquality {
  SchedulerSettings({
    required this.preferredSessionMinutes,
    required this.breakMinutes,
    required this.dailyLimitMinutes,
    required this.examRevisionDays,
  }) {
    if (preferredSessionMinutes < 1) {
      throw ArgumentError.value(
        preferredSessionMinutes,
        'preferredSessionMinutes',
        'must be positive',
      );
    }
    if (breakMinutes < 0) {
      throw ArgumentError.value(
        breakMinutes,
        'breakMinutes',
        'must not be negative',
      );
    }
    if (dailyLimitMinutes < 1) {
      throw ArgumentError.value(
        dailyLimitMinutes,
        'dailyLimitMinutes',
        'must be positive',
      );
    }
    if (examRevisionDays < 0) {
      throw ArgumentError.value(
        examRevisionDays,
        'examRevisionDays',
        'must not be negative',
      );
    }
  }

  final int preferredSessionMinutes;
  final int breakMinutes;
  final int dailyLimitMinutes;
  final int examRevisionDays;

  @override
  List<Object?> get props => [
    preferredSessionMinutes,
    breakMinutes,
    dailyLimitMinutes,
    examRevisionDays,
  ];
}

/// Everything `plan()` reads. Plain immutable data (collections are copied and
/// unmodifiable) so it can be sent to `Isolate.run`; the engine never reads the
/// clock, so [nowUtcMs] and [zone] are part of the input.
final class SchedulerInput {
  SchedulerInput({
    required this.nowUtcMs,
    required this.zone,
    required Iterable<PlanTask> tasks,
    required this.settings,
    this.horizonStart,
    this.horizonEnd,
    Iterable<ExistingSession> sessions = const [],
    Iterable<AvailabilityWindow> availability = const [],
    Iterable<AvailabilityException> exceptions = const [],
    this.config = const SchedulerConfig(),
  }) : tasks = List.unmodifiable(tasks),
       sessions = List.unmodifiable(sessions),
       availability = List.unmodifiable(availability),
       exceptions = List.unmodifiable(exceptions) {
    final start = horizonStart;
    final end = horizonEnd;
    if (start != null && end != null && end.isBefore(start)) {
      throw ArgumentError.value(
        end,
        'horizonEnd',
        'must not be before horizonStart',
      );
    }
    _requireUnique(this.tasks.map((t) => t.key));
    _requireUnique(this.sessions.map((s) => s.key));
  }

  /// Current instant, UTC epoch milliseconds.
  final int nowUtcMs;
  final ZoneConverter zone;

  /// Inclusive civil horizon. Null means the default of
  /// SCHEDULING_ALGORITHM §3 ("Generate plan"); "Plan this week" passes
  /// today..today+6 explicitly.
  final CivilDate? horizonStart;
  final CivilDate? horizonEnd;

  final List<PlanTask> tasks;
  final List<ExistingSession> sessions;
  final List<AvailabilityWindow> availability;
  final List<AvailabilityException> exceptions;
  final SchedulerSettings settings;
  final SchedulerConfig config;
}

void _requireUnique(Iterable<String> keys) {
  final seen = <String>{};
  for (final key in keys) {
    if (!seen.add(key)) {
      throw ArgumentError.value(key, 'key', 'keys must be unique');
    }
  }
}
