import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import 'study_session.dart';

/// The local day a session belongs to: the day it really started, else the day
/// it was planned to start (ARCHITECTURE §7, Insights attribution). A session
/// that runs past midnight therefore counts on the day it began. Today, the
/// Plan agenda and the progress line all use this one definition.
CivilDate sessionDay(StudySession session, ZoneConverter zone) => zone
    .fromInstant(
      (session.startedAt ?? session.plannedStart).millisecondsSinceEpoch,
    )
    .date;

/// The sessions whose [sessionDay] is [day], in time order (finished, skipped
/// and missed ones included, so the day reads as a whole).
List<StudySession> sessionsOnDay(
  Iterable<StudySession> sessions,
  CivilDate day,
  ZoneConverter zone,
) =>
    [
      for (final s in sessions)
        if (sessionDay(s, zone) == day) s,
    ]..sort((a, b) {
      final byStart = (a.startedAt ?? a.plannedStart).compareTo(
        b.startedAt ?? b.plannedStart,
      );
      return byStart != 0 ? byStart : a.id.compareTo(b.id);
    });
