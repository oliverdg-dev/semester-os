import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/settings/data/settings_repository.dart';
import 'package:semester_os/features/subjects/data/subject_repository.dart';
import 'package:semester_os/features/tasks/data/task_repository.dart';

/// An in-memory database, a clock the test moves by hand, and both
/// repositories on top of them, with ids from a counter.
class RepoHarness {
  RepoHarness({DateTime? now}) : _now = now ?? DateTime.utc(2026, 10, 12, 1) {
    // Each harness has its own in-memory database; tests may open several.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.memory();
    addTearDown(db.close);
    clock = Clock(() => _now);
    subjects = SubjectRepository(db, clock: clock, ids: _nextId);
    tasks = TaskRepository(db, clock: clock, ids: _nextId);
    settings = SettingsRepository(db, clock: clock);
  }

  late final AppDatabase db;
  late final Clock clock;
  late final SubjectRepository subjects;
  late final TaskRepository tasks;
  late final SettingsRepository settings;

  DateTime _now;
  int _counter = 0;

  DateTime get now => _now;

  /// Moves the clock forward (so `updatedAt` visibly changes).
  void advance(Duration by) => _now = _now.add(by);

  String _nextId() =>
      '00000000-0000-4000-8000-${(++_counter).toString().padLeft(12, '0')}';

  /// Inserts a session row directly: sessions have no repository yet (Phase 4),
  /// and tests need every status, including live ones.
  Future<void> insertSession(
    String id,
    String taskId, {
    SessionStatus status = SessionStatus.planned,
    int? actualMinutes,
    DateTime? start,
    int minutes = 60,
    int? startedAt,
    int accumulatedSeconds = 0,
  }) {
    final from = start ?? DateTime.utc(2026, 10, 13, 10);
    final at = _now.millisecondsSinceEpoch;
    return db
        .into(db.studySessions)
        .insert(
          StudySessionsCompanion.insert(
            id: id,
            taskId: taskId,
            plannedStart: from.millisecondsSinceEpoch,
            plannedEnd: from
                .add(Duration(minutes: minutes))
                .millisecondsSinceEpoch,
            status: Value(status),
            startedAt: Value(
              startedAt ?? (status == SessionStatus.planned ? null : at),
            ),
            accumulatedSeconds: Value(accumulatedSeconds),
            segmentStartedAt: Value(status == SessionStatus.active ? at : null),
            actualMinutes: Value(actualMinutes),
            createdAt: at,
            updatedAt: at,
          ),
        );
  }
}

/// Every row of the four data tables, tombstones included, as plain maps keyed
/// by table name, without `updated_at` and `deleted_at` (the columns Undo is
/// allowed to change, ARCHITECTURE §8). Equal dumps mean equal data.
Future<Map<String, List<Map<String, Object?>>>> dumpData(
  AppDatabase db, {
  bool onlyLive = false,
}) async {
  final out = <String, List<Map<String, Object?>>>{};
  for (final table in const [
    'subjects',
    'tasks',
    'milestones',
    'study_sessions',
  ]) {
    final rows = await db
        .customSelect(
          'SELECT * FROM $table '
          '${onlyLive ? 'WHERE deleted_at IS NULL ' : ''}ORDER BY id',
        )
        .get();
    out[table] = [
      for (final r in rows)
        {
          for (final e in r.data.entries)
            if (e.key != 'updated_at' && e.key != 'deleted_at') e.key: e.value,
        },
    ];
  }
  return out;
}

/// `deleted_at` of one row (null when live), read raw.
Future<int?> deletedAtOf(AppDatabase db, String table, String id) async {
  final row = await db
      .customSelect(
        'SELECT deleted_at FROM $table WHERE id = ?',
        variables: [Variable.withString(id)],
      )
      .getSingle();
  return row.read<int?>('deleted_at');
}

/// Number of live rows in [table].
Future<int> liveCount(AppDatabase db, String table) async {
  final row = await db
      .customSelect('SELECT COUNT(*) AS n FROM $table WHERE deleted_at IS NULL')
      .getSingle();
  return row.read<int>('n');
}
