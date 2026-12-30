import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../sessions/domain/session_day.dart';
import '../../sessions/domain/study_session.dart';
import 'plan_attention.dart';

/// The sessions of one local day ([sessionDay]).
final class AgendaDay {
  const AgendaDay(this.date, this.sessions);

  final CivilDate date;
  final List<StudySession> sessions;
}

/// What is still ahead: planned, active and paused sessions that have not
/// ended by [nowUtcMs], grouped by their [sessionDay] (in [zone]), days and
/// sessions in [sessionSpan] order. Finished, skipped and missed sessions are
/// history and are left out. Pure.
List<AgendaDay> upcomingAgenda(
  Iterable<StudySession> sessions, {
  required int nowUtcMs,
  required ZoneConverter zone,
}) {
  final ahead = [
    for (final s in sessions)
      if (isInPlan(s, nowUtcMs)) s,
  ]..sort(compareSessionStarts);
  final days = <CivilDate, List<StudySession>>{};
  for (final s in ahead) {
    (days[sessionDay(s, zone)] ??= []).add(s);
  }
  return [for (final e in days.entries) AgendaDay(e.key, e.value)];
}
