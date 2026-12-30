import 'begun.dart';
import 'civil_time.dart';
import 'inputs.dart';
import 'slots.dart';
import 'value_equality.dart';
import 'zone_converter.dart';

const int _msPerSecond = 1000;

/// A stretch of real time that generated sessions must stay out of:
/// `[startUtcMs, endUtcMs)`. [ownerKey] is the key of the session it comes
/// from, so a pinned session is never reported as overlapping itself.
final class BusyInterval with ValueEquality {
  const BusyInterval({
    required this.startUtcMs,
    required this.endUtcMs,
    this.ownerKey,
  });

  final int startUtcMs;
  final int endUtcMs;
  final String? ownerKey;

  @override
  List<Object?> get props => [startUtcMs, endUtcMs, ownerKey];
}

/// The part of one existing session that counts toward one civil day's study
/// total (a session across midnight gives one entry per day).
final class CountedSession with ValueEquality {
  const CountedSession({
    required this.date,
    required this.startUtcMs,
    required this.minutes,
    required this.sessionKey,
    required this.taskKey,
    required this.isPinned,
  });

  final CivilDate date;
  final int startUtcMs;
  final int minutes;
  final String sessionKey;
  final String taskKey;
  final bool isPinned;

  @override
  List<Object?> get props => [
    date,
    startUtcMs,
    minutes,
    sessionKey,
    taskKey,
    isPinned,
  ];
}

/// Everything the existing sessions take away from a run
/// (SCHEDULING_ALGORITHM §4 step 4 and the allocation day budget).
final class BusyTime {
  BusyTime({
    required Iterable<BusyInterval> blocks,
    required this.countedMinutes,
    required this.sessionsByTaskByDay,
    required Iterable<CountedSession> counted,
  }) : blocks = List.unmodifiable(blocks),
       counted = List.unmodifiable(counted);

  /// Raw (unpadded) blocking intervals, sorted by start then end.
  final List<BusyInterval> blocks;

  /// Study minutes per civil day already spent or committed (completed,
  /// active, and upcoming pinned/ad-hoc/out-of-horizon sessions).
  final Map<CivilDate, int> countedMinutes;

  /// How many of those sessions each task already has on each day (counts
  /// toward the max sessions per task per day).
  final Map<CivilDate, Map<String, int>> sessionsByTaskByDay;

  /// The entries behind [countedMinutes], sorted by start then session key.
  final List<CountedSession> counted;
}

/// Collects busy time from [sessions] (SCHEDULING_ALGORITHM §4 step 4).
///
/// Per status:
/// - `planned`: blocks when pinned or ad-hoc (always), or when it starts at or
///   after [nowUtcMs] and its start date lies outside `[horizonStart,
///   horizonEnd]` (it stays, the proposal does not replace it). An unpinned
///   planned session inside the horizon, or one already missed, blocks
///   nothing. One never begun counts toward the day total only when it starts
///   at or after now; a set-aside one counts by the begun rule
///   ([begunDayMinutes]), run on from its real start;
/// - `active`, and `paused` with its planned end after now: blocks
///   `[now, max(plannedEnd, now + remaining)]` where remaining is the planned
///   time minus the elapsed time (accumulated plus the running segment, never
///   negative); counts `max(planned, elapsed)` minutes on today. A paused one
///   past its planned end is a set-aside one;
/// - `completed`: blocks its real interval `[startedAt, endedAt]` when both are
///   known, else its planned interval, and counts its studied minutes (else its
///   planned minutes), however long it was open: they run on from the real
///   start, split at civil midnights, and never pass the day the interval ends
///   or the day the planned length, run from that start, ends;
/// - `skipped`: blocks like `completed` and counts its studied minutes by the
///   same rule (none recorded: nothing).
BusyTime collectBusyTime({
  required Iterable<ExistingSession> sessions,
  required int nowUtcMs,
  required CivilDate horizonStart,
  required CivilDate horizonEnd,
  required ZoneConverter zone,
}) {
  final blocks = <BusyInterval>[];
  final countedMinutes = <CivilDate, int>{};
  final perTaskPerDay = <CivilDate, Map<String, int>>{};
  final counted = <CountedSession>[];

  void bumpTask(CivilDate date, String taskKey) {
    final tasks = perTaskPerDay.putIfAbsent(date, () => {});
    tasks[taskKey] = (tasks[taskKey] ?? 0) + 1;
  }

  void addMinutes(ExistingSession s, CivilDate date, int start, int minutes) {
    countedMinutes[date] = (countedMinutes[date] ?? 0) + minutes;
    counted.add(
      CountedSession(
        date: date,
        startUtcMs: start,
        minutes: minutes,
        sessionKey: s.key,
        taskKey: s.taskKey,
        isPinned: s.isPinned,
      ),
    );
  }

  // The app's `dayLoadMinutes` rule; keep them equal.
  void countStudied(ExistingSession s, int studied) {
    final start = s.startedAtUtcMs ?? s.plannedStartUtcMs;
    var end = start + (s.plannedEndUtcMs - s.plannedStartUtcMs);
    final ended = s.endedAtUtcMs;
    if (ended != null && ended < end) end = ended;
    final last = zone.fromInstant(end > start ? end - 1 : start).date;
    var done = 0;
    for (
      var date = zone.fromInstant(start).date;
      done < studied;
      date = date.addDays(1)
    ) {
      var upTo = studied;
      if (date.isBefore(last)) {
        final midnight = instantOfMinute(zone, date, minutesPerDay);
        upTo = ((midnight - start) ~/ msPerMinute).clamp(0, studied);
      }
      if (upTo > done) addMinutes(s, date, start, upTo - done);
      done = upTo;
    }
  }

  void block(ExistingSession s, int start, int end, {bool allowEmpty = false}) {
    if (end > start || (allowEmpty && end == start)) {
      blocks.add(
        BusyInterval(startUtcMs: start, endUtcMs: end, ownerKey: s.key),
      );
    }
  }

  for (final s in sessions) {
    switch (s.status) {
      case SessionStatus.planned:
        final startDate = zone.fromInstant(s.plannedStartUtcMs).date;
        final outside =
            startDate.isBefore(horizonStart) || startDate.isAfter(horizonEnd);
        final upcoming = s.plannedStartUtcMs >= nowUtcMs;
        if (s.hasBegun) {
          countStudied(
            s,
            begunDayMinutes(
              stillCovers: s.plannedEndUtcMs > nowUtcMs,
              plannedMinutes: s.plannedMinutes,
              studiedSeconds: s.accumulatedSeconds,
            ),
          );
        }
        final fixed = s.isPinned || s.isAdHoc || (upcoming && outside);
        if (!fixed) continue;
        block(s, s.plannedStartUtcMs, s.plannedEndUtcMs);
        if (upcoming && s.plannedEndUtcMs > s.plannedStartUtcMs) {
          bumpTask(startDate, s.taskKey);
          if (s.hasBegun) continue;
          _spread(
            zone,
            s.plannedStartUtcMs,
            s.plannedEndUtcMs,
            (date, ms) =>
                addMinutes(s, date, s.plannedStartUtcMs, ms ~/ msPerMinute),
          );
        }
      case SessionStatus.active:
      case SessionStatus.paused:
        final studiedSeconds = s.studiedSecondsAt(nowUtcMs);
        if (!begunStillCovers(
          running: s.status == SessionStatus.active,
          plannedEndUtcMs: s.plannedEndUtcMs,
          nowUtcMs: nowUtcMs,
        )) {
          block(s, s.plannedStartUtcMs, s.plannedEndUtcMs);
          countStudied(
            s,
            begunDayMinutes(
              stillCovers: false,
              plannedMinutes: s.plannedMinutes,
              studiedSeconds: studiedSeconds,
            ),
          );
          continue;
        }
        final plannedMs = s.plannedEndUtcMs - s.plannedStartUtcMs;
        final elapsedMs = studiedSeconds * _msPerSecond;
        final remainingMs = plannedMs > elapsedMs ? plannedMs - elapsedMs : 0;
        final reach = nowUtcMs + remainingMs;
        final end = s.plannedEndUtcMs > reach ? s.plannedEndUtcMs : reach;
        block(s, nowUtcMs, end, allowEmpty: true);
        final today = zone.fromInstant(nowUtcMs).date;
        bumpTask(today, s.taskKey);
        addMinutes(
          s,
          today,
          nowUtcMs,
          begunDayMinutes(
            stillCovers: true,
            plannedMinutes: s.plannedMinutes,
            studiedSeconds: studiedSeconds,
          ),
        );
      case SessionStatus.completed:
      case SessionStatus.skipped:
        final started = s.startedAtUtcMs;
        final ended = s.endedAtUtcMs;
        final real = started != null && ended != null;
        final start = real ? started : s.plannedStartUtcMs;
        final end = real ? ended : s.plannedEndUtcMs;
        block(s, start, end);
        if (s.status == SessionStatus.completed) {
          // The task's session count still follows the clock interval.
          if (end > start) bumpTask(zone.fromInstant(start).date, s.taskKey);
          countStudied(s, s.studiedMinutes ?? s.plannedMinutes);
        } else {
          countStudied(s, s.studiedMinutes ?? 0);
        }
    }
  }

  blocks.sort(_compareBlocks);
  counted.sort((a, b) {
    final byStart = a.startUtcMs.compareTo(b.startUtcMs);
    return byStart != 0 ? byStart : a.sessionKey.compareTo(b.sessionKey);
  });
  return BusyTime(
    blocks: blocks,
    countedMinutes: countedMinutes,
    sessionsByTaskByDay: perTaskPerDay,
    counted: counted,
  );
}

int _compareBlocks(BusyInterval a, BusyInterval b) {
  final byStart = a.startUtcMs.compareTo(b.startUtcMs);
  if (byStart != 0) return byStart;
  final byEnd = a.endUtcMs.compareTo(b.endUtcMs);
  if (byEnd != 0) return byEnd;
  return (a.ownerKey ?? '').compareTo(b.ownerKey ?? '');
}

/// Splits `[start, end)` at civil midnights of [zone] and reports the
/// milliseconds that fall on each date.
void _spread(
  ZoneConverter zone,
  int start,
  int end,
  void Function(CivilDate date, int ms) add,
) {
  var date = zone.fromInstant(start).date;
  var cursor = start;
  while (cursor < end) {
    final midnight = instantOfMinute(zone, date, minutesPerDay);
    final stop = end < midnight ? end : midnight;
    if (stop <= cursor) break;
    add(date, stop - cursor);
    cursor = stop;
    date = date.addDays(1);
  }
}

/// The union of [blocks], each widened by [breakMs] on both sides so a
/// generated session keeps its break away from existing ones. Sorted, merged
/// (overlapping or touching intervals become one).
List<({int start, int end})> paddedUnion(
  Iterable<BusyInterval> blocks,
  int breakMs,
) {
  final padded = [
    for (final b in blocks)
      (start: b.startUtcMs - breakMs, end: b.endUtcMs + breakMs),
  ]..sort((a, b) => a.start.compareTo(b.start));
  final merged = <({int start, int end})>[];
  for (final r in padded) {
    if (merged.isNotEmpty && r.start <= merged.last.end) {
      final last = merged.removeLast();
      merged.add((start: last.start, end: r.end > last.end ? r.end : last.end));
    } else {
      merged.add(r);
    }
  }
  return merged;
}

/// [slots] with the sorted, merged [busy] ranges cut out. Pieces keep the
/// date of the slot they came from.
List<FreeSlot> subtractBusy(
  List<FreeSlot> slots,
  List<({int start, int end})> busy,
) {
  final result = <FreeSlot>[];
  var first = 0;
  for (final slot in slots) {
    while (first < busy.length && busy[first].end <= slot.startUtcMs) {
      first++;
    }
    var cursor = slot.startUtcMs;
    for (var i = first; i < busy.length; i++) {
      final b = busy[i];
      if (b.start >= slot.endUtcMs) break;
      if (b.start > cursor) {
        result.add(
          FreeSlot(date: slot.date, startUtcMs: cursor, endUtcMs: b.start),
        );
      }
      if (b.end > cursor) cursor = b.end;
      if (cursor >= slot.endUtcMs) break;
    }
    if (cursor < slot.endUtcMs) {
      result.add(
        FreeSlot(date: slot.date, startUtcMs: cursor, endUtcMs: slot.endUtcMs),
      );
    }
  }
  return result;
}
