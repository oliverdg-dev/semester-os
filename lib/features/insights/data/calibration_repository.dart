import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../settings/data/settings_repository.dart';
import '../../tasks/data/task_repository.dart';
import '../domain/estimate_calibration.dart';

/// The `estimate_calibration` table. Neither write bumps DataVersion (no
/// trigger watches the table or the estimate columns) or raises plan
/// attention, and no task is ever changed.
class CalibrationRepository {
  CalibrationRepository(
    this._db, {
    required this._clock,
    required this.tasks,
    required this.settings,
  });

  final AppDatabase _db;
  final Clock _clock;
  final TaskRepository tasks;
  final SettingsRepository settings;

  Stream<Map<TaskType, CalibrationState>> watch() =>
      _db.select(_db.estimateCalibration).watch().map(_states);

  Map<TaskType, CalibrationState> _states(List<EstimateCalibrationRow> rows) =>
      {
        for (final r in rows)
          r.taskType: CalibrationState(
            lastAppliedAtMs: r.lastAppliedAt,
            dismissedAtCount: r.dismissedAtQualifyingCount,
          ),
      };

  /// Makes [shown]'s number the Settings default, marks the type applied now
  /// and clears its dismissal, all in one transaction. False, with nothing
  /// written, when the data no longer gives that number.
  Future<bool> apply(CalibrationSuggestion shown) => runWrite(_db, () async {
    final defaults = await settings.planningDefaults();
    final now = calibrationSuggestion(
      shown.type,
      await tasks.listAll(),
      defaults: defaults,
      state:
          _states(
            await _db.select(_db.estimateCalibration).get(),
          )[shown.type] ??
          const CalibrationState(),
    );
    if (now?.suggestedMinutes != shown.suggestedMinutes) return false;
    await settings.savePlanningDefaults(
      defaults.copyWith(
        estimates: {...defaults.estimates, shown.type: shown.suggestedMinutes},
      ),
    );
    await _upsert(
      EstimateCalibrationCompanion.insert(
        taskType: shown.type,
        lastAppliedAt: Value(nowMs(_clock)),
        dismissedAtQualifyingCount: const Value(null),
      ),
    );
    return true;
  });

  /// "Not now": back once [calibrationMinTasks] more tasks qualify than the
  /// student saw.
  Future<void> dismiss(CalibrationSuggestion shown) => runWrite(
    _db,
    () => _upsert(
      EstimateCalibrationCompanion.insert(
        taskType: shown.type,
        dismissedAtQualifyingCount: Value(shown.qualifyingCount),
      ),
    ),
  );

  Future<void> _upsert(EstimateCalibrationCompanion row) =>
      _db.into(_db.estimateCalibration).insertOnConflictUpdate(row);
}
