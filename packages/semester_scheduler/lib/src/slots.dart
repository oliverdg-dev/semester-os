import 'civil_time.dart';
import 'inputs.dart';
import 'value_equality.dart';
import 'zone_converter.dart';

/// A stretch of free study time as real instants. [date] is the civil date of
/// the availability window it came from (a window ending at midnight stays on
/// its own date).
final class FreeSlot with ValueEquality {
  const FreeSlot({
    required this.date,
    required this.startUtcMs,
    required this.endUtcMs,
  });

  final CivilDate date;
  final int startUtcMs;
  final int endUtcMs;

  /// Real elapsed minutes (a slot over a DST jump is shorter or longer than its
  /// civil span).
  int get minutes => (endUtcMs - startUtcMs) ~/ msPerMinute;

  @override
  List<Object?> get props => [date, startUtcMs, endUtcMs];
}

/// A civil minute range `[start, end)` within one day.
typedef MinuteRange = ({int start, int end});

/// Free slots for every civil date from [from] to [to] (inclusive), in
/// ascending order (SCHEDULING_ALGORITHM §4, steps 1, 2, 3 and 5).
///
/// Per date: the enabled windows of that weekday are unioned (touching windows
/// merge), the date's exceptions are subtracted in civil minutes, and each
/// remaining piece is converted with [zone] (start and end converted
/// separately, so a piece that spans a DST jump has its real length; a piece
/// wholly inside a spring-forward gap collapses to nothing). Anything before
/// [notBeforeUtcMs] is dropped and a slot straddling it is cut.
///
/// Busy time (pinned, ad-hoc, completed, skipped, active sessions; step 4) is
/// subtracted by the allocation stage, not here.
List<FreeSlot> expandFreeSlots({
  required ZoneConverter zone,
  required CivilDate from,
  required CivilDate to,
  required Iterable<AvailabilityWindow> availability,
  required Iterable<AvailabilityException> exceptions,
  int? notBeforeUtcMs,
}) {
  final windowsByDay = <int, List<MinuteRange>>{};
  for (final w in availability) {
    if (!w.enabled || w.endMinute <= w.startMinute) continue;
    (windowsByDay[w.dayOfWeek] ??= []).add((
      start: w.startMinute,
      end: w.endMinute,
    ));
  }
  final exceptionsByDate = <CivilDate, List<MinuteRange>>{};
  for (final e in exceptions) {
    if (e.endMinute <= e.startMinute) continue;
    (exceptionsByDate[e.date] ??= []).add((
      start: e.startMinute,
      end: e.endMinute,
    ));
  }

  final slots = <FreeSlot>[];
  for (var date = from; !date.isAfter(to); date = date.addDays(1)) {
    final windows = windowsByDay[date.weekday];
    if (windows == null) continue;
    final pieces = subtractRanges(
      mergeRanges(windows),
      mergeRanges(exceptionsByDate[date] ?? const []),
    );
    for (final piece in pieces) {
      var start = instantOfMinute(zone, date, piece.start);
      final end = instantOfMinute(zone, date, piece.end);
      if (notBeforeUtcMs != null && start < notBeforeUtcMs) {
        start = notBeforeUtcMs;
      }
      if (end <= start) continue;
      slots.add(FreeSlot(date: date, startUtcMs: start, endUtcMs: end));
    }
  }
  slots.sort((a, b) => a.startUtcMs.compareTo(b.startUtcMs));
  return slots;
}

/// Sorts [ranges] and merges overlapping or touching ones.
List<MinuteRange> mergeRanges(Iterable<MinuteRange> ranges) {
  final sorted = ranges.where((r) => r.end > r.start).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final merged = <MinuteRange>[];
  for (final r in sorted) {
    if (merged.isNotEmpty && r.start <= merged.last.end) {
      final last = merged.removeLast();
      merged.add((start: last.start, end: r.end > last.end ? r.end : last.end));
    } else {
      merged.add(r);
    }
  }
  return merged;
}

/// [keep] minus [remove]; both must be sorted and merged (see [mergeRanges]).
/// An exception that only touches an edge removes nothing.
List<MinuteRange> subtractRanges(
  List<MinuteRange> keep,
  List<MinuteRange> remove,
) {
  final result = <MinuteRange>[];
  for (final k in keep) {
    var cursor = k.start;
    for (final r in remove) {
      if (r.end <= cursor) continue;
      if (r.start >= k.end) break;
      if (r.start > cursor) result.add((start: cursor, end: r.start));
      cursor = r.end > cursor ? r.end : cursor;
      if (cursor >= k.end) break;
    }
    if (cursor < k.end) result.add((start: cursor, end: k.end));
  }
  return result;
}

/// Free minutes of [slots] that fall inside `[fromUtcMs, toUtcMs)`.
int freeMinutesBetween(List<FreeSlot> slots, int fromUtcMs, int toUtcMs) {
  var ms = 0;
  for (final s in slots) {
    final start = s.startUtcMs > fromUtcMs ? s.startUtcMs : fromUtcMs;
    final end = s.endUtcMs < toUtcMs ? s.endUtcMs : toUtcMs;
    if (end > start) ms += end - start;
  }
  return ms ~/ msPerMinute;
}
