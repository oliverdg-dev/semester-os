import 'civil_time.dart';
import 'inputs.dart';
import 'scheduler_config.dart';
import 'value_equality.dart';
import 'zone_converter.dart';

/// Inclusive civil date range the engine plans.
final class Horizon with ValueEquality {
  const Horizon(this.start, this.end);

  final CivilDate start;
  final CivilDate end;

  /// Number of civil days, at least 1.
  int get days => end.daysSince(start) + 1;

  @override
  List<Object?> get props => [start, end];
}

/// Days after today that "Plan this week" and the minimum default horizon
/// cover (today + 6 is seven days).
const int minimumHorizonDaysAfterToday = 6;

/// Rounds [utcMs] up to the next multiple of [minutes] minutes (a value already
/// on a multiple stays). Sub-minute remainders count, so 12:00:20 becomes
/// 12:05. Rounds absolute time, which matches wall-clock multiples for every
/// zone whose offset is a multiple of [minutes].
int roundUpToMinutes(int utcMs, int minutes) {
  final step = minutes * msPerMinute;
  return ((utcMs + step - 1) ~/ step) * step;
}

/// The horizon for a run (SCHEDULING_ALGORITHM §3).
///
/// Defaults: starts today (the civil date of [nowUtcMs] in [zone]) and ends at
/// `max(latest deadline date, today + 6, latest date of an upcoming planned
/// session a plan may replace)`, capped at
/// `today + config.defaultHorizonCapDays`. The last term matters when a
/// deadline moves earlier or a task is completed: without it the old sessions
/// would sit beyond the new horizon, count as planned work and never be
/// replaced. A deadline in the past never pulls the end earlier than
/// today + 6. With no tasks and no sessions the horizon is today..today+6.
///
/// An explicit [explicitStart] or [explicitEnd] replaces that default and is
/// not capped (the caller chose it). If the end ends up before the start, the
/// end is moved to the start so the horizon is one day.
Horizon resolveHorizon({
  required ZoneConverter zone,
  required int nowUtcMs,
  required Iterable<PlanTask> tasks,
  required SchedulerConfig config,
  Iterable<ExistingSession> sessions = const [],
  CivilDate? explicitStart,
  CivilDate? explicitEnd,
}) {
  final today = zone.fromInstant(nowUtcMs).date;
  final start = explicitStart ?? today;
  var end = explicitEnd;
  if (end == null) {
    var latest = today.addDays(minimumHorizonDaysAfterToday);
    for (final t in tasks) {
      if (t.deadline.date.isAfter(latest)) latest = t.deadline.date;
    }
    for (final s in sessions) {
      if (s.status != SessionStatus.planned ||
          s.isPinned ||
          s.isAdHoc ||
          s.plannedStartUtcMs < nowUtcMs) {
        continue;
      }
      final date = zone.fromInstant(s.plannedStartUtcMs).date;
      if (date.isAfter(latest)) latest = date;
    }
    final cap = today.addDays(config.defaultHorizonCapDays);
    end = latest.isAfter(cap) ? cap : latest;
  }
  if (end.isBefore(start)) end = start;
  return Horizon(start, end);
}
