import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'civil_time.dart';

/// Converts between civil values (date + minute of day, no zone) and instants
/// (UTC epoch milliseconds) for one time zone (ARCHITECTURE §6).
///
/// DST rules, for every implementation:
/// - a nonexistent local time (spring-forward gap) moves forward to the first
///   valid minute after the gap, so 02:30 on a US spring-forward day is 03:00;
/// - an ambiguous local time (fall-back overlap) means the earlier occurrence;
/// - durations are real elapsed time, never a difference of civil minutes.
abstract interface class ZoneConverter {
  /// The instant, in UTC epoch milliseconds, at which [civil] happens here.
  int toInstant(CivilDateTime civil);

  /// The civil value an instant shows on a wall clock here (seconds dropped).
  CivilDateTime fromInstant(int utcMs);

  /// The offset from UTC in effect at [utcMs].
  Duration offsetAt(int utcMs);
}

/// A [ZoneConverter] built from a rule that says which UTC offset applies at an
/// instant. The app uses the phone's rules ([LocalZoneConverter]); tests pass
/// explicit rules for Manila, New York and others, so they never depend on the
/// host time zone.
class OffsetZoneConverter implements ZoneConverter {
  const OffsetZoneConverter(this._offsetAt);

  final Duration Function(int utcMs) _offsetAt;

  static const _day = 24 * 60 * 60 * 1000;
  static const _minute = 60 * 1000;

  @override
  Duration offsetAt(int utcMs) => _offsetAt(utcMs);

  @override
  int toInstant(CivilDateTime civil) {
    final d = civil.date;
    // The civil value read as if it were UTC.
    final wall =
        DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch +
        civil.minuteOfDay * _minute;
    // Offsets stay within +-14 h and transitions are far apart, so the offsets
    // a day either side bracket the candidates around [wall].
    final before = _offsetAt(wall - _day);
    final after = _offsetAt(wall + _day);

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

    // Gap: the first valid moment is the transition itself. Search the span
    // between the two failed candidates for the first instant already on the
    // new offset.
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

/// The phone's own time zone, using the offsets the OS reports.
class LocalZoneConverter extends OffsetZoneConverter {
  LocalZoneConverter() : super(_localOffset);

  static Duration _localOffset(int utcMs) =>
      DateTime.fromMillisecondsSinceEpoch(utcMs).timeZoneOffset;
}

/// The zone used to turn civil values into instants. Overridden in tests with
/// explicit zone rules.
final zoneConverterProvider = Provider<ZoneConverter>(
  (ref) => LocalZoneConverter(),
);
