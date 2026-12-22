import 'civil_time.dart';
import 'inputs.dart';
import 'zone_converter.dart';

const int _secondsPerMinute = 60;

/// Effort the engine still has to place for [task]
/// (SCHEDULING_ALGORITHM §2):
///
/// ```
/// max(0, remainingEffort
///        - planned minutes of its pinned sessions with plannedStart >= now
///        - planned minutes not yet studied of its pinned, begun sessions
///          with plannedEnd > now
///        - planned minutes of its unpinned planned sessions outside the horizon)
/// ```
///
/// Only sessions in status `planned` count: effort already done is inside the
/// app's `remainingEffort`, and an active or paused session's elapsed time is
/// subtracted there too. A pinned session that started before [nowUtcMs]
/// (missed) is not subtracted, because that work was not done. The exception is
/// one with study behind it (`startedAtUtcMs` or `accumulatedSeconds`, "Pause
/// and switch") whose planned end is still after [nowUtcMs]: it covers the
/// planned minutes not yet studied. Once it has ended it covers nothing; the
/// studied minutes are already gone from `remainingEffort`. An unpinned
/// session is only subtracted when it is still ahead of [nowUtcMs] and its
/// civil start date lies outside `[horizonStart, horizonEnd]`: sessions inside
/// the horizon are replaced by the proposal, and an unpinned session in the
/// past is missed work.
///
/// The result is never negative, however much is already planned.
int effortToSchedule({
  required PlanTask task,
  required Iterable<ExistingSession> sessions,
  required int nowUtcMs,
  required CivilDate horizonStart,
  required CivilDate horizonEnd,
  required ZoneConverter zone,
}) {
  var covered = 0;
  for (final s in sessions) {
    if (s.taskKey != task.key || s.status != SessionStatus.planned) continue;
    final begun = s.startedAtUtcMs != null || s.accumulatedSeconds > 0;
    if (s.isPinned && begun) {
      if (s.plannedEndUtcMs <= nowUtcMs) continue;
      final left = s.plannedMinutes - s.accumulatedSeconds ~/ _secondsPerMinute;
      if (left > 0) covered += left;
      continue;
    }
    if (s.plannedStartUtcMs < nowUtcMs) continue;
    if (s.isPinned) {
      covered += s.plannedMinutes;
    } else {
      final startDate = zone.fromInstant(s.plannedStartUtcMs).date;
      if (startDate.isBefore(horizonStart) || startDate.isAfter(horizonEnd)) {
        covered += s.plannedMinutes;
      }
    }
  }
  final left = task.remainingEffortMinutes - covered;
  return left > 0 ? left : 0;
}
