import 'civil_time.dart';

/// Milliseconds in one minute, used for every instant calculation.
const int msPerMinute = 60 * 1000;

const int _msPerDay = minutesPerDay * msPerMinute;

/// Converts between civil values (date + minute of day, no zone) and instants
/// (UTC epoch milliseconds) for one time zone (SCHEDULING_ALGORITHM §8).
///
/// DST rules, for every implementation:
/// - a nonexistent local time (spring-forward gap) moves forward to the first
///   valid minute after the gap, so 02:30 on a US spring-forward day is 03:00;
/// - an ambiguous local time (fall-back overlap) means the earlier occurrence;
/// - durations are real elapsed time, never a difference of civil minutes.
///
/// An implementation handed to `plan()` must be sendable to another isolate
/// (hold no closures over non-sendable state), because the app runs the engine
/// in `Isolate.run`.
abstract interface class ZoneConverter {
  /// The instant, in UTC epoch milliseconds, at which [civil] happens here.
  int toInstant(CivilDateTime civil);

  /// The civil value an instant shows on a wall clock here (seconds dropped).
  CivilDateTime fromInstant(int utcMs);

  /// The offset from UTC in effect at [utcMs].
  Duration offsetAt(int utcMs);
}

/// A [ZoneConverter] built from a rule that says which UTC offset applies at an
/// instant. It implements the DST rules above once, so the app (offsets
/// reported by the OS) and the tests (offsets from `package:timezone`) share
/// them.
class OffsetZoneConverter implements ZoneConverter {
  /// [offsetAt] should be a top-level or static function so the converter can
  /// be sent to another isolate.
  const OffsetZoneConverter(this._offsetAt);

  final Duration Function(int utcMs) _offsetAt;

  @override
  Duration offsetAt(int utcMs) => _offsetAt(utcMs);

  @override
  int toInstant(CivilDateTime civil) {
    final d = civil.date;
    // The civil value read as if it were UTC.
    final wall =
        DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch +
        civil.minuteOfDay * msPerMinute;
    // Offsets stay within +-14 h and transitions are far apart, so the offsets
    // a day either side bracket the candidates around [wall].
    final before = _offsetAt(wall - _msPerDay);
    final after = _offsetAt(wall + _msPerDay);

    final valid = <int>[];
    for (final offset in {before, after}) {
      final candidate = wall - offset.inMilliseconds;
      if (_offsetAt(candidate) == offset) valid.add(candidate);
    }
    if (valid.isNotEmpty) {
      // Two valid instants means the wall time happens twice: take the first.
      valid.sort();
      return valid.first;
    }

    // Gap: the first valid moment is the transition itself. Search between
    // the two failed candidates for the first instant already on the new
    // offset.
    var low = wall - after.inMilliseconds;
    var high = wall - before.inMilliseconds;
    while (high - low > 1) {
      final mid = low + (high - low) ~/ 2;
      if (_offsetAt(mid) == before) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return high;
  }

  @override
  CivilDateTime fromInstant(int utcMs) {
    final wall = DateTime.fromMillisecondsSinceEpoch(
      utcMs + _offsetAt(utcMs).inMilliseconds,
      isUtc: true,
    );
    return CivilDateTime(
      CivilDate.fromDateTime(wall),
      wall.hour * 60 + wall.minute,
    );
  }
}

/// The instant of [minute] (0..1440) on [date]; 1440 is the next midnight.
int instantOfMinute(ZoneConverter zone, CivilDate date, int minute) {
  if (minute >= minutesPerDay) {
    return zone.toInstant(
      CivilDateTime(date.addDays(1), minute - minutesPerDay),
    );
  }
  return zone.toInstant(CivilDateTime(date, minute));
}
