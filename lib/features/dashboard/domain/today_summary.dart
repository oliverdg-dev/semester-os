import 'dart:math' as math;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../planner/domain/remaining_effort.dart';
import '../../sessions/domain/session_timing.dart';
import '../../sessions/domain/study_session.dart';
import '../../tasks/domain/task.dart';
import 'next_action.dart';

// The parts of Today besides the next-action block: the day's sessions, the
// progress line and which banner shows. Pure Dart.

/// The overdue tasks among [overdue] that still have effort nobody planned:
/// remaining effort ([remainingEffortMinutes]) above the minutes of their
/// planned sessions that have not ended (a missed one covers nothing, a
/// skipped one is not planned; a parked one covers what is left of it). Only
/// these get the overdue banner: advice to plan time for a task whose effort
/// is already planned would be false.
List<Task> overdueNeedingPlan(
  Iterable<Task> overdue,
  Iterable<StudySession> sessions, {
  required int nowUtcMs,
}) {
  final all = sessions.toList();
  bool needsPlan(Task t) {
    final mine = [
      for (final s in all)
        if (s.taskId == t.id) s,
    ];
    var planned = 0;
    for (final s in mine) {
      final left = math.max(
        0,
        s.plannedMinutes - elapsedSeconds(s, nowUtcMs) ~/ 60,
      );
      switch (s.status) {
        // Running or paused: what is left of its planned length.
        case SessionStatus.active || SessionStatus.paused:
          planned += left;
        // Parked: what is left of it, whenever its end falls. A plain planned
        // session counts only while it has not ended (a missed one is no plan).
        case SessionStatus.planned:
          if (s.isParked || s.plannedEnd.millisecondsSinceEpoch >= nowUtcMs) {
            planned += left;
          }
        case SessionStatus.completed || SessionStatus.skipped:
          break;
      }
    }
    final remaining = remainingEffortMinutes(
      estimatedMinutes: t.estimatedMinutes,
      sessions: mine,
      nowUtcMs: nowUtcMs,
    );
    return remaining > planned;
  }

  return [
    for (final t in overdue)
      if (needsPlan(t)) t,
  ];
}

/// Today's sessions in time order: those whose [sessionDay] is [today]
/// (finished, skipped and missed ones included, so the day reads as a whole).
List<StudySession> sessionsOnDay(
  Iterable<StudySession> sessions,
  CivilDate today,
  ZoneConverter zone,
) =>
    [
      for (final s in sessions)
        if (sessionDay(s, zone) == today) s,
    ]..sort((a, b) {
      final byStart = (a.startedAt ?? a.plannedStart).compareTo(
        b.startedAt ?? b.plannedStart,
      );
      return byStart != 0 ? byStart : a.id.compareTo(b.id);
    });

/// "1 h 40 m of 3 h studied today": minutes recorded on today's finished
/// sessions against the minutes today's plan holds.
final class TodayProgress {
  const TodayProgress({
    required this.studiedMinutes,
    required this.plannedMinutes,
  });

  /// Minutes recorded on completed and skipped sessions (a skip with "Studied
  /// some" counts what was studied). A running session counts once finished.
  final int studiedMinutes;

  /// Planned minutes of today's planned sessions: ad-hoc sessions, skipped
  /// ones and missed ones are not part of the goal.
  final int plannedMinutes;

  /// Nothing planned: the line says only what was studied, with no bar.
  bool get hasPlan => plannedMinutes > 0;

  /// Nothing planned and nothing studied: the section stays out.
  bool get isEmpty => plannedMinutes == 0 && studiedMinutes == 0;

  /// 0 to 1, never more.
  double get fraction => !hasPlan || studiedMinutes <= 0
      ? 0
      : (studiedMinutes / plannedMinutes).clamp(0.0, 1.0);
}

TodayProgress todayProgress(
  Iterable<StudySession> sessions, {
  required CivilDate today,
  required ZoneConverter zone,
  required int nowUtcMs,
}) {
  var studied = 0;
  var planned = 0;
  for (final s in sessions) {
    if (sessionDay(s, zone) != today) continue;
    final finished =
        s.status == SessionStatus.completed ||
        s.status == SessionStatus.skipped;
    if (finished) studied += s.actualMinutes ?? 0;
    if (!s.isAdHoc &&
        s.status != SessionStatus.skipped &&
        !isMissed(s, nowUtcMs)) {
      planned += s.plannedMinutes;
    }
  }
  return TodayProgress(studiedMinutes: studied, plannedMinutes: planned);
}

/// The attention banners Today can show, in priority order (UX_FLOWS §3):
/// plan needs attention, term overload, overdue, backup reminder. Term
/// overload needs a generated plan and the backup reminder arrives with
/// backups (Phase 7); until then they are never active.
enum TodayBanner { planAttention, termOverload, overdue, backupReminder }

/// One banner at most: the first of [active] in priority order. The others
/// are [notices] (the Notices page, not built yet).
({TodayBanner? shown, List<TodayBanner> notices}) chooseBanner(
  Set<TodayBanner> active,
) {
  final ordered = [
    for (final b in TodayBanner.values)
      if (active.contains(b)) b,
  ];
  return (
    shown: ordered.isEmpty ? null : ordered.first,
    notices: ordered.length > 1 ? ordered.sublist(1) : const [],
  );
}

/// The instant Today next needs to look again, as UTC epoch milliseconds: the
/// next local midnight, the end of the next planned session (when it becomes
/// missed) or the moment a running session crosses the long-running guard,
/// whichever is first. Between those instants nothing on Today changes without
/// a database change.
int nextWakeUtcMs(
  Iterable<StudySession> sessions, {
  required int nowUtcMs,
  required ZoneConverter zone,
}) {
  final today = zone.fromInstant(nowUtcMs).date;
  var wake = zone.toInstant(CivilDateTime(today.addDays(1), 0));
  void consider(int at) {
    if (at > nowUtcMs && at < wake) wake = at;
  }

  final missed = nextMissedAtUtcMs(sessions, nowUtcMs);
  // A session is missed strictly after its end, so wake one millisecond later.
  if (missed != null) consider(missed + 1);
  // A parked session reads as paused from just after its end.
  final parked = nextParkedPastEndUtcMs(sessions, nowUtcMs);
  if (parked != null) consider(parked);
  for (final s in sessions) {
    final segment = s.segmentStartedAt;
    if (s.status != SessionStatus.active || segment == null) continue;
    final limitSeconds =
        (s.plannedMinutes + AppLimits.longSessionGuardMinutes) * 60;
    // The guard applies when the segment is strictly longer than the limit.
    consider(segment.millisecondsSinceEpoch + (limitSeconds + 1) * 1000);
  }
  return wake;
}
