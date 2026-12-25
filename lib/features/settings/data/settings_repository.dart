import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/errors/failure.dart';
import '../../reminders/domain/reminder.dart' show ReminderPrefs;
import '../domain/planning_defaults.dart';

/// Reads and writes the single `settings` row (ARCHITECTURE §5). The row is
/// not soft-deletable, so it has no `deleted_at` filter. Writes that only touch
/// planning defaults do not bump DataVersion (the schema triggers fire for the
/// scheduling columns only), so changing a default never raises "Your plan
/// needs attention".
class SettingsRepository {
  SettingsRepository(this._db, {required this._clock});

  final AppDatabase _db;
  final Clock _clock;

  /// The planning defaults, emitted again whenever the settings row changes.
  Stream<PlanningDefaults> watchPlanningDefaults() => _row().watch().map(
    (rows) => rows.isEmpty ? PlanningDefaults.standard : _defaults(rows.single),
  );

  /// The theme choice, emitted again whenever the settings row changes.
  Stream<ThemePreference> watchThemePreference() => _row().watch().map(
    (rows) => rows.isEmpty ? ThemePreference.system : rows.single.themeMode,
  );

  Future<PlanningDefaults> planningDefaults() async {
    final rows = await _row().get();
    return rows.isEmpty ? PlanningDefaults.standard : _defaults(rows.single);
  }

  /// The two reminder switches, emitted again whenever the row changes.
  Stream<ReminderPrefs> watchReminderPrefs() => _row().watch().map(_reminders);

  Future<ReminderPrefs> reminderPrefs() async => _reminders(await _row().get());

  static ReminderPrefs _reminders(List<SettingsRow> rows) => (
    enabled: rows.isNotEmpty && rows.single.notificationsEnabled,
    showTaskNames: rows.isEmpty || rows.single.showTaskNamesInNotifications,
  );

  /// Saves the switches given. Not scheduler inputs, so DataVersion stays.
  Future<void> saveReminderPrefs({bool? enabled, bool? showTaskNames}) =>
      runWrite(_db, () async {
        final changed =
            await (_db.update(
              _db.settings,
            )..where((s) => s.id.equals(1))).write(
              SettingsCompanion(
                notificationsEnabled: Value.absentIfNull(enabled),
                showTaskNamesInNotifications: Value.absentIfNull(showTaskNames),
                updatedAt: Value(nowMs(_clock)),
              ),
            );
        if (changed == 0) throw const NotFoundFailure();
      });

  SimpleSelectStatement<$SettingsTable, SettingsRow> _row() =>
      _db.select(_db.settings)..where((s) => s.id.equals(1));

  /// Saves the theme choice. Not a scheduler input, so DataVersion stays.
  Future<void> saveTheme(ThemePreference theme) => runWrite(_db, () async {
    final changed =
        await (_db.update(_db.settings)..where((s) => s.id.equals(1))).write(
          SettingsCompanion(
            themeMode: Value(theme),
            updatedAt: Value(nowMs(_clock)),
          ),
        );
    if (changed == 0) throw const NotFoundFailure();
  });

  /// Saves [defaults]. Refused with [InvalidInputFailure] (SEM-DATA-001, every
  /// bad field listed) before anything is written. [alongside] runs in the same
  /// transaction, so one Save that also writes elsewhere is all or nothing.
  Future<PlanningDefaults> savePlanningDefaults(
    PlanningDefaults defaults, {
    Future<void> Function()? alongside,
  }) async {
    final issues = defaults.validate();
    if (issues.isNotEmpty) throw InvalidInputFailure(issues);
    await runWrite(_db, () async {
      final changed =
          await (_db.update(_db.settings)..where((s) => s.id.equals(1))).write(
            SettingsCompanion(
              defaultEstimateAssignment: Value(
                defaults.estimateFor(TaskType.assignment),
              ),
              defaultEstimateProject: Value(
                defaults.estimateFor(TaskType.project),
              ),
              defaultEstimateQuiz: Value(defaults.estimateFor(TaskType.quiz)),
              defaultEstimateExam: Value(defaults.estimateFor(TaskType.exam)),
              defaultEstimateReading: Value(
                defaults.estimateFor(TaskType.reading),
              ),
              defaultEstimateOther: Value(defaults.estimateFor(TaskType.other)),
              weekStartDay: Value(defaults.weekStartDay),
              significantDiffPct: Value(defaults.significantDiffPct),
              significantDiffMinutes: Value(defaults.significantDiffMinutes),
              updatedAt: Value(nowMs(_clock)),
            ),
          );
      // The migration inserts the row; an empty table means a damaged restore.
      if (changed == 0) throw const NotFoundFailure();
      await alongside?.call();
    });
    return defaults;
  }

  PlanningDefaults _defaults(SettingsRow row) => PlanningDefaults(
    estimates: {
      TaskType.assignment: row.defaultEstimateAssignment,
      TaskType.project: row.defaultEstimateProject,
      TaskType.quiz: row.defaultEstimateQuiz,
      TaskType.exam: row.defaultEstimateExam,
      TaskType.reading: row.defaultEstimateReading,
      TaskType.other: row.defaultEstimateOther,
    },
    weekStartDay: row.weekStartDay,
    significantDiffPct: row.significantDiffPct,
    significantDiffMinutes: row.significantDiffMinutes,
  );
}
