/// What Settings > Developer needs below the UI (UX_FLOWS §14). Debug builds
/// only: everything that uses this file sits behind `kDebugMode`, so a release
/// build drops it (test/features/settings/developer_gate_test.dart).
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../time/civil_time.dart';
import '../time/zone_converter.dart';

/// The clock offsets the menu offers.
enum DevClock { off, oneDay, threeDays, sunday }

/// How far ahead of [now] the app's clock runs for [choice]. +1 and +3 days
/// are the same wall-clock time that many days later (23 or 25 hours across a
/// clock change); `sunday` is the next Sunday 20:00 strictly after [now]. The
/// result is a fixed duration: the clock keeps running from there.
Duration devClockOffset(DevClock choice, DateTime now, ZoneConverter zone) {
  final nowMs = now.toUtc().millisecondsSinceEpoch;
  final local = zone.fromInstant(nowMs);
  Duration daysLater(int days) => Duration(
    milliseconds:
        zone.toInstant(
          CivilDateTime(local.date.addDays(days), local.minuteOfDay),
        ) -
        // [local] dropped the seconds.
        (nowMs - nowMs % Duration.millisecondsPerMinute),
  );
  int eveningOf(CivilDate day) =>
      zone.toInstant(CivilDateTime(day, 20 * 60)) - nowMs;
  switch (choice) {
    case DevClock.off:
      return Duration.zero;
    case DevClock.oneDay:
      return daysLater(1);
    case DevClock.threeDays:
      return daysLater(3);
    case DevClock.sunday:
      final day = local.date.addDays(DateTime.sunday - local.date.weekday);
      final wait = eveningOf(day);
      return Duration(
        milliseconds: wait > 0 ? wait : eveningOf(day.addDays(7)),
      );
  }
}

/// Whether the database holds anything the sample semester would collide with
/// or bury: deleted rows count, they keep their ids.
Future<bool> hasUserData(AppDatabase db) async {
  final row = await db
      .customSelect(
        'SELECT EXISTS(SELECT 1 FROM subjects) '
        'OR EXISTS(SELECT 1 FROM tasks) '
        'OR EXISTS(SELECT 1 FROM availability) '
        'OR EXISTS(SELECT 1 FROM availability_exceptions) AS found',
      )
      .getSingle();
  return row.read<bool>('found');
}

/// Every table and row as stored, under the SQL names, read in one
/// transaction. Not a backup: it has no `schemaVersion`, so import refuses it.
Future<String> dumpDatabase(AppDatabase db) => db.transaction(() async {
  Future<List<Map<String, Object?>>> rows(String sql) async => [
    for (final row in await db.customSelect(sql).get()) row.data,
  ];
  final version = await rows('PRAGMA user_version');
  final names = await rows(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    r"AND name NOT LIKE 'sqlite\_%' ESCAPE '\' ORDER BY name",
  );
  return const JsonEncoder.withIndent('  ').convert({
    'userVersion': version.single['user_version'],
    'tables': {
      for (final table in names)
        table['name'] as String: await rows('SELECT * FROM "${table['name']}"'),
    },
  });
});

/// What only `AppHost` can do for the menu.
class DevHost {
  const DevHost({
    required this.clock,
    required this.notice,
    required this.setClock,
    required this.startOver,
  });

  /// The offset in force.
  final DevClock clock;

  /// Said once by the app that was just built.
  final String? notice;

  /// Builds the app again with its clock [offset] ahead.
  final void Function(DevClock clock, Duration offset) setClock;

  /// Builds the app again: after moving the database aside ([reset]), with the
  /// sample semester loaded ([seed]).
  final Future<void> Function({required bool reset, required bool seed})
  startOver;
}

/// Null outside an `AppHost`.
final devHostProvider = Provider<DevHost?>((ref) => null);
