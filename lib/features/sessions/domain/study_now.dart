import '../../../core/config/app_limits.dart';
import '../../../core/domain/statuses.dart';
import 'study_session.dart';

/// What "Study now" does to a planned session its time overlaps (ARCHITECTURE
/// §7): the planned session is shortened to what is left on either side, or
/// superseded when nothing worth keeping is left. The student never loses
/// planned time silently: the plan-needs-attention banner is raised.
sealed class OverlapAction {
  const OverlapAction(this.sessionId);

  final String sessionId;
}

/// Keep the part before the new session: `plannedEnd` becomes [newEnd].
final class ShortenEnd extends OverlapAction {
  const ShortenEnd(super.sessionId, this.newEnd);
  final DateTime newEnd;
}

/// Keep the part after the new session: `plannedStart` becomes [newStart].
final class ShortenStart extends OverlapAction {
  const ShortenStart(super.sessionId, this.newStart);
  final DateTime newStart;
}

/// The new session sits inside it: keep both the part before ([headEnd]) and a
/// new planned session for the part after ([tailStart] to [tailEnd]).
final class SplitAround extends OverlapAction {
  const SplitAround(
    super.sessionId, {
    required this.headEnd,
    required this.tailStart,
    required this.tailEnd,
  });
  final DateTime headEnd;
  final DateTime tailStart;
  final DateTime tailEnd;
}

/// Nothing worth keeping is left: the planned session is soft-deleted.
final class Supersede extends OverlapAction {
  const Supersede(super.sessionId);
}

/// The actions for a new ad-hoc session over `[start, end)` against the
/// planned sessions among [sessions] (only planned ones that overlap it by more
/// than touching; parked ones, which hold studied time, are left alone). A
/// piece shorter than [AppLimits.shortenedSessionMinMinutes] is dropped.
/// Ordered by planned start.
List<OverlapAction> planOverlapActions({
  required DateTime start,
  required DateTime end,
  required Iterable<StudySession> sessions,
}) {
  final minMs =
      AppLimits.shortenedSessionMinMinutes * Duration.millisecondsPerMinute;
  final a = start.millisecondsSinceEpoch;
  final b = end.millisecondsSinceEpoch;
  final overlapped = [
    for (final s in sessions)
      if (s.status == SessionStatus.planned &&
          !s.isParked &&
          s.plannedStart.millisecondsSinceEpoch < b &&
          s.plannedEnd.millisecondsSinceEpoch > a)
        s,
  ]..sort((x, y) => x.plannedStart.compareTo(y.plannedStart));

  return [
    for (final s in overlapped)
      () {
        final headMs = a - s.plannedStart.millisecondsSinceEpoch;
        final tailMs = s.plannedEnd.millisecondsSinceEpoch - b;
        final keepHead = headMs >= minMs;
        final keepTail = tailMs >= minMs;
        if (keepHead && keepTail) {
          return SplitAround(
            s.id,
            headEnd: start,
            tailStart: end,
            tailEnd: s.plannedEnd,
          );
        }
        if (keepHead) return ShortenEnd(s.id, start);
        if (keepTail) return ShortenStart(s.id, end);
        return Supersede(s.id);
      }(),
  ];
}

/// What "Study now" produced: the running ad-hoc session and what it did to
/// the planned sessions it overlapped (empty: nothing was overlapped, so the
/// plan does not need attention because of it).
final class StudyNowResult {
  const StudyNowResult({required this.session, required this.actions});

  final StudySession session;
  final List<OverlapAction> actions;

  bool get overlappedPlan => actions.isNotEmpty;
}
