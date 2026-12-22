import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../domain/statuses.dart';
import '../errors/failure.dart';
import 'app_database.steps.dart';
import 'tables.dart';

export 'tables.dart';

part 'app_database.g.dart';

/// The single SQLite database, schema v2 (docs/ARCHITECTURE.md §5). Only
/// repositories may use this class.
@DriftDatabase(
  tables: [
    Subjects,
    Tasks,
    Milestones,
    Availability,
    AvailabilityExceptions,
    StudySessions,
    Settings,
    EstimateCalibration,
    DataVersion,
    AttentionReasons,
  ],
  include: {'schema.drift'},
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Opens the on-device file in a background isolate.
  factory AppDatabase.file(File file) =>
      AppDatabase(NativeDatabase.createInBackground(file));

  /// In-memory database for tests. Streams close at once when cancelled: by
  /// default Drift keeps a zero-delay timer after the last listener leaves,
  /// and the test binding fails on any timer pending when a test ends.
  factory AppDatabase.memory() => AppDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );

  /// Highest schema version this build understands. DbGuard refuses files
  /// written by a newer build.
  static const int currentSchemaVersion = 2;

  /// File name inside the application support directory.
  static const String fileName = 'semesteros.db';

  /// Set when the upgrade found a file holding only some of the tables. That
  /// is damage (SEM-DB-001), not a failed upgrade; a flag because an error
  /// thrown during an upgrade crosses the database isolate as text.
  bool partlyBuilt = false;

  /// Told when a plan-attention reason could not be stored (the write it
  /// belongs to is kept).
  void Function(Object error, StackTrace stack)? onReasonNotStored;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async => _createSchema(m),
    onUpgrade: _upgrade,
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // A file stamped with the current version that holds no tables (the
      // Phase 1 build wrote one) never gets onCreate. See [_repairTablelessFile].
      if (!details.wasCreated && details.versionBefore == schemaVersion) {
        await _repairTablelessFile();
      }
    },
  );

  /// All tables, indexes, triggers and the singleton rows: exactly one
  /// `settings` row and one `data_version` row.
  Future<void> _createSchema(Migrator m) async {
    await m.createAll();
    await into(settings).insert(
      SettingsCompanion.insert(
        updatedAt: clock.now().toUtc().millisecondsSinceEpoch,
      ),
    );
    await into(dataVersion).insert(const DataVersionCompanion());
  }

  /// One transaction, `user_version` included, so a failure part-way leaves the
  /// old file exactly as it was and a finished upgrade never runs again. Steps
  /// only add. A file with no tables (see [_repairTablelessFile]) is created
  /// whole; a partly-built one is not guessed at.
  Future<void> _upgrade(Migrator m, int from, int to) => transaction(() async {
    final present = await _userTables();
    if (present.isEmpty) {
      await _createSchema(m);
    } else {
      // What [to] adds is not there yet in an older file.
      final old = {for (final t in allTables) t.actualTableName}
        ..remove(attentionReasons.actualTableName);
      if (!present.containsAll(old)) {
        partlyBuilt = true;
        throw const DatabaseCorruptFailure();
      }
      await stepByStep(
        from1To2: (m, schema) async {
          await m.addColumn(schema.studySessions, schema.studySessions.reasons);
          await m.createTable(schema.attentionReasons);
        },
      )(m, from, to);
    }
    await customStatement('PRAGMA user_version = $to');
  });

  Future<Set<String>> _userTables() async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\' "
      "AND name <> 'android_metadata'",
    ).get();
    return {for (final r in rows) r.read<String>('name')};
  }

  /// The Phase 1 build created `semesteros.db` with `user_version = 1` and no
  /// tables; a file like that stamped with the current version never gets
  /// `onCreate`. A file with no user tables at all holds nothing and is treated
  /// as fresh: the schema is created in one transaction. A file with some of
  /// the tables but not all is inconsistent, and nothing is guessed: it fails
  /// with [DatabaseCorruptFailure] (SEM-DB-001), which sends the student to the
  /// recovery screen.
  Future<void> _repairTablelessFile() async {
    final present = await _userTables();
    if (present.isEmpty) {
      await transaction(() => _createSchema(createMigrator()));
      return;
    }
    final expected = {for (final t in allTables) t.actualTableName};
    if (!present.containsAll(expected)) throw const DatabaseCorruptFailure();
  }
}

/// Overridden in main() and in tests with an opened database.
final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('appDatabaseProvider must be overridden'),
);
