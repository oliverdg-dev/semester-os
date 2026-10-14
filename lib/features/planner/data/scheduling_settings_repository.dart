import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/errors/failure.dart';
import '../domain/scheduling_settings.dart';

/// Reads and writes the four scheduling columns of the single `settings` row
/// (ARCHITECTURE §5). The row is not soft-deletable, so there is no
/// `deleted_at` filter. A change to one of these columns bumps DataVersion
/// (the schema trigger), so an open proposal goes stale; saving the same values
/// again does not.
class SchedulingSettingsRepository {
  SchedulingSettingsRepository(this._db, {required this._clock});

  final AppDatabase _db;
  final Clock _clock;

  SimpleSelectStatement<$SettingsTable, SettingsRow> _row() =>
      _db.select(_db.settings)..where((s) => s.id.equals(1));

  /// The current values; the factory values when the row is missing (a damaged
  /// restore; a save then fails with [NotFoundFailure]).
  Future<SchedulingSettings> read() async {
    final rows = await _row().get();
    return rows.isEmpty ? SchedulingSettings.standard : _from(rows.single);
  }

  /// Emits again whenever the settings row changes.
  Stream<SchedulingSettings> watch() => _row().watch().map(
    (rows) => rows.isEmpty ? SchedulingSettings.standard : _from(rows.single),
  );

  /// Saves [settings]. Refused with [InvalidInputFailure] (SEM-DATA-001, every
  /// bad field listed) before anything is written.
  Future<SchedulingSettings> save(SchedulingSettings settings) async {
    final issues = settings.validate();
    if (issues.isNotEmpty) throw InvalidInputFailure(issues);
    await runWrite(_db, () async {
      final changed =
          await (_db.update(_db.settings)..where((s) => s.id.equals(1))).write(
            SettingsCompanion(
              preferredSessionMinutes: Value(settings.preferredSessionMinutes),
              breakMinutes: Value(settings.breakMinutes),
              dailyLimitMinutes: Value(settings.dailyLimitMinutes),
              examRevisionDays: Value(settings.examRevisionDays),
              updatedAt: Value(nowMs(_clock)),
            ),
          );
      if (changed == 0) throw const NotFoundFailure();
    });
    return settings;
  }

  SchedulingSettings _from(SettingsRow row) => SchedulingSettings(
    preferredSessionMinutes: row.preferredSessionMinutes,
    breakMinutes: row.breakMinutes,
    dailyLimitMinutes: row.dailyLimitMinutes,
    examRevisionDays: row.examRevisionDays,
  );
}
