/// The one rule for a begun session (running, paused, or set aside: planned
/// with study behind it), shared by the app and the engine
/// (SCHEDULING_ALGORITHM §2 "Begun sessions").
///
/// A running one, and a paused or set-aside one whose planned end is still
/// ahead, covers its planned minutes not yet studied and counts its planned
/// minutes, or what it studied when that is more, toward its day. From its
/// planned end on, a paused or set-aside one covers nothing and counts only the
/// minutes studied.
library;

const int _secondsPerMinute = 60;

bool begunStillCovers({
  required bool running,
  required int plannedEndUtcMs,
  required int nowUtcMs,
}) => running || plannedEndUtcMs > nowUtcMs;

/// Minutes of effort the session still covers, never below 0. Studied time
/// counts in whole minutes.
int begunCoverMinutes({
  required bool stillCovers,
  required int plannedMinutes,
  required int studiedSeconds,
}) {
  final left = plannedMinutes - studiedSeconds ~/ _secondsPerMinute;
  return stillCovers && left > 0 ? left : 0;
}

/// Minutes the session counts toward its day's limit.
int begunDayMinutes({
  required bool stillCovers,
  required int plannedMinutes,
  required int studiedSeconds,
}) {
  final studied = studiedSeconds ~/ _secondsPerMinute;
  return stillCovers && plannedMinutes > studied ? plannedMinutes : studied;
}
