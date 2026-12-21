import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../sessions/domain/study_session.dart';

/// The sessions that start on one local day.
final class AgendaDay {
  const AgendaDay(this.date, this.sessions);

  final CivilDate date;
  final List<StudySession> sessions;
}

/// What is still ahead: planned, active and paused sessions that have not
/// ended by [nowUtcMs], grouped by the local day they start on (in [zone]),
/// days and sessions in time order. Finished, skipped and missed sessions are
/// history and are left out. Pure.
List<AgendaDay> upcomingAgenda(
  Iterable<StudySession> sessions, {
  required int nowUtcMs,
  required ZoneConverter zone,
}) {
  final ahead = [
    for (final s in sessions)
      if ((s.status == SessionStatus.planned ||
              s.status == SessionStatus.active ||
              s.status == SessionStatus.paused) &&
          s.plannedEnd.millisecondsSinceEpoch > nowUtcMs)
        s,
  ]..sort((a, b) => a.plannedStart.compareTo(b.plannedStart));
  final days = <CivilDate, List<StudySession>>{};
  for (final s in ahead) {
    final date = zone.fromInstant(s.plannedStart.millisecondsSinceEpoch).date;
    (days[date] ??= []).add(s);
  }
  return [for (final e in days.entries) AgendaDay(e.key, e.value)];
}
