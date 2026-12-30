import 'dart:isolate';

import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';

/// A time zone that betrays which isolate asks it: UTC+8 on the isolate that
/// created it (the test isolate, standing for the UI isolate) and UTC+9 on any
/// other. The planner builds the engine's converter from `offsetAt`, so the
/// engine's output tells where `plan()` ran: sessions placed in the study
/// window "18:00" start at 10:00Z when it ran on the home isolate and at 09:00Z
/// when it ran elsewhere. `toInstant` and `fromInstant` are only called on the
/// home isolate (the service computes the horizon window there).
class IsolateProbeZone implements ZoneConverter {
  IsolateProbeZone() : _home = Isolate.current.controlPort;

  static const onHome = Duration(hours: 8);
  static const elsewhere = Duration(hours: 9);

  final SendPort _home;

  @override
  Duration offsetAt(int utcMs) =>
      Isolate.current.controlPort == _home ? onHome : elsewhere;

  @override
  int toInstant(CivilDateTime civil) {
    final d = civil.date;
    return DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch +
        civil.minuteOfDay * Duration.millisecondsPerMinute -
        onHome.inMilliseconds;
  }

  @override
  CivilDateTime fromInstant(int utcMs) {
    final wall = DateTime.fromMillisecondsSinceEpoch(
      utcMs + onHome.inMilliseconds,
      isUtc: true,
    );
    return CivilDateTime(
      CivilDate.fromDateTime(wall),
      wall.hour * 60 + wall.minute,
    );
  }
}
