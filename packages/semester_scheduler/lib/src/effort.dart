import 'begun.dart';
import 'civil_time.dart';
import 'inputs.dart';
import 'zone_converter.dart';

/// Effort the engine still has to place for [task]
/// (SCHEDULING_ALGORITHM §2):
///
/// ```
/// max(0, remainingEffort
///        - planned minutes of its pinned sessions with plannedStart >= now
///        - planned minutes not yet studied of its running, paused and pinned
///          begun sessions ([begunCoverMinutes])
///        - planned minutes of its unpinned planned sessions outside the horizon)
/// ```
///
/// Effort already done, the time studied in a live session included, is inside
/// the app's `remainingEffort`. A running session covers the rest of its plan;
/// a paused or set-aside one only while its planned end is after [nowUtcMs]. A
/// pinned session that started before [nowUtcMs] and was never begun (missed)
/// is not subtracted, because that work was not done. An unpinned session is
/// only subtracted when it is still ahead of [nowUtcMs] and its civil start
/// date lies outside `[horizonStart, horizonEnd]`: sessions inside the horizon
/// are replaced by the proposal, and an unpinned session in the past is missed
/// work.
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
    if (s.taskKey != task.key) continue;
    final live =
        s.status == SessionStatus.active || s.status == SessionStatus.paused;
    if (!live && s.status != SessionStatus.planned) continue;
    if (live || (s.isPinned && s.hasBegun)) {
      covered += begunCoverMinutes(
        stillCovers: begunStillCovers(
          running: s.status == SessionStatus.active,
          plannedEndUtcMs: s.plannedEndUtcMs,
          nowUtcMs: nowUtcMs,
        ),
        plannedMinutes: s.plannedMinutes,
        studiedSeconds: s.studiedSecondsAt(nowUtcMs),
      );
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
