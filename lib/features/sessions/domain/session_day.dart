import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import 'study_session.dart';

/// When a session sits on the clock: a session that has begun, from when it
/// really began ([StudySession.startedAt]) for its planned length; one that has
/// not, as planned. Every place that shows a session's clock time or orders by
/// it uses this, so a slot planned for tomorrow and started tonight never reads
/// as today's 18:00.
({DateTime start, DateTime end}) sessionSpan(StudySession session) {
  final start = session.startedAt ?? session.plannedStart;
  return (
    start: start,
    end: start.add(session.plannedEnd.difference(session.plannedStart)),
  );
}

/// Time order by [sessionSpan], then id.
int compareSessionStarts(StudySession a, StudySession b) {
  final byStart = sessionSpan(a).start.compareTo(sessionSpan(b).start);
  return byStart != 0 ? byStart : a.id.compareTo(b.id);
}

/// The local day a session belongs to: the day it really started, else the day
/// it was planned to start (ARCHITECTURE §7, Insights attribution). A session
/// that runs past midnight therefore counts on the day it began. Today, the
/// Plan agenda and the progress line all use this one definition.
CivilDate sessionDay(StudySession session, ZoneConverter zone) =>
    zone.fromInstant(sessionSpan(session).start.millisecondsSinceEpoch).date;

/// The sessions whose [sessionDay] is [day], in time order (finished, skipped
/// and missed ones included, so the day reads as a whole).
List<StudySession> sessionsOnDay(
  Iterable<StudySession> sessions,
  CivilDate day,
  ZoneConverter zone,
) => [
  for (final s in sessions)
    if (sessionDay(s, zone) == day) s,
]..sort(compareSessionStarts);
