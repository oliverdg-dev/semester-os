import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../support/db_fixtures.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// The Phase 1 build wrote `semesteros.db` with `user_version = 1` and no
/// tables. The current build sees the current version and runs no migration, so
/// the first query failed with SEM-APP-001 (found on an iOS simulator).
/// ARCHITECTURE §10: a file with no user tables is fresh; a file with some of
/// the tables but not all is inconsistent and goes to recovery.

/// A file shaped like the Phase 1 build's: [version] and no tables.
void writeTablelessFile(String path, {int version = 1}) {
  sqlite3.open(path)
    ..userVersion = version
    ..close();
}

/// Names of the user tables in the file, read with plain sqlite3.
Set<String> tablesIn(String path) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return {
      for (final r in db.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'",
      ))
        r['name'] as String,
    };
  } finally {
    db.close();
  }
}

int scalar(String path, String sql) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return db.select(sql).first.values.first! as int;
  } finally {
    db.close();
  }
}

void main() {
  late Directory dir;
  late DbFiles files;
  late ErrorLog log;
  final openDbs = <AppDatabase>[];

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('semesteros_tableless');
    files = DbFiles(dir);
    log = ErrorLog();
  });
  tearDown(() async {
    for (final db in openDbs) {
      await db.close().catchError((Object _) {});
    }
    openDbs.clear();
    dir.deleteSync(recursive: true);
  });

  Future<DatabaseOpenResult> open() async {
    final result = await openDatabaseSafely(files, log);
    if (result.db != null) openDbs.add(result.db!);
    return result;
  }

  group('a v1 file with no tables (the Phase 1 build)', () {
    test(
      'opens as fresh: full schema, one settings row, data_version 0',
      () async {
        writeTablelessFile(files.dbPath);
        expect(
          tablesIn(files.dbPath),
          isEmpty,
          reason: 'fixture has no tables',
        );

        final result = await open();
        expect(result.failure, isNull);
        expect(log.entries, isEmpty);
        await openDbs.removeLast().close();

        expect(tablesIn(files.dbPath), schemaTableNames().toSet());
        expect(scalar(files.dbPath, 'SELECT count(*) FROM settings'), 1);
        expect(scalar(files.dbPath, 'SELECT count(*) FROM data_version'), 1);
        expect(scalar(files.dbPath, 'SELECT value FROM data_version'), 0);
        expect(scalar(files.dbPath, 'PRAGMA user_version'), 2);
      },
    );

    test(
      'has its triggers and indexes: a task insert bumps data_version',
      () async {
        writeTablelessFile(files.dbPath);
        final db = (await open()).db!;
        await db.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) '
          "VALUES ('t', 'x', 'exam', '2026-10-20', 1, 60, 1, 1)",
        );
        final row = await db
            .customSelect('SELECT value FROM data_version')
            .getSingle();
        expect(row.read<int>('value'), 1);
        final index = await db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE name = 'one_live_session'",
            )
            .get();
        expect(index, hasLength(1));
      },
    );

    test(
      'an app reopening the repaired file does not repair it again',
      () async {
        writeTablelessFile(files.dbPath);
        var db = (await open()).db!;
        await db.customStatement('UPDATE settings SET week_start_day = 3');
        await db.close();
        openDbs.clear();
        db = (await open()).db!;
        final row = await db
            .customSelect(
              'SELECT count(*) AS n, max(week_start_day) AS d FROM settings',
            )
            .getSingle();
        expect((row.read<int>('n'), row.read<int>('d')), (1, 3));
      },
    );
  });

  group('other files are not guessed at', () {
    test(
      'a v1 file with only some of the tables goes to recovery (SEM-DB-001)',
      () async {
        sqlite3.open(files.dbPath)
          ..execute('CREATE TABLE subjects (id TEXT)')
          ..execute('CREATE TABLE tasks (id TEXT)')
          ..userVersion = 1
          ..close();
        final result = await open();
        expect(result.db, isNull);
        expect(result.failure, isA<DatabaseCorruptFailure>());
        expect(log.last?.code, 'SEM-DB-001');
        expect(tablesIn(files.dbPath), {
          'subjects',
          'tasks',
        }, reason: 'nothing was created over it');
      },
    );

    test('a v1 file with one schema table missing goes to recovery', () async {
      createHealthyDb(files.dbPath, schemaTables: true);
      sqlite3.open(files.dbPath)
        ..execute('DROP TABLE milestones')
        ..close();
      final result = await open();
      expect(result.failure, isA<DatabaseCorruptFailure>());
    });

    test('an empty file at version 0 still gets the full schema', () async {
      File(files.dbPath).createSync();
      final result = await open();
      expect(result.failure, isNull);
      await openDbs.removeLast().close();
      expect(tablesIn(files.dbPath), schemaTableNames().toSet());
      expect(scalar(files.dbPath, 'SELECT count(*) FROM settings'), 1);
      expect(scalar(files.dbPath, 'SELECT value FROM data_version'), 0);
    });

    test(
      'a healthy v1 file is untouched: no second settings row, data kept',
      () async {
        var db = (await open()).db!;
        await db.customStatement('UPDATE settings SET week_start_day = 5');
        await db.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) '
          "VALUES ('t', 'keep me', 'exam', '2026-10-20', 1, 60, 1, 1)",
        );
        await db.close();
        openDbs.clear();

        db = (await open()).db!;
        expect(log.entries, isEmpty);
        final s = await db
            .customSelect(
              'SELECT count(*) AS n, max(week_start_day) AS d FROM settings',
            )
            .getSingle();
        expect((s.read<int>('n'), s.read<int>('d')), (1, 5));
        final v = await db
            .customSelect('SELECT value FROM data_version')
            .getSingle();
        expect(
          v.read<int>('value'),
          1,
          reason: 'one task insert, no re-creation',
        );
        final t = await db.customSelect('SELECT title FROM tasks').getSingle();
        expect(t.read<String>('title'), 'keep me');
      },
    );
  });

  group('the app on a table-less v1 file', () {
    testWidgets('the Tasks screen shows its empty state, not an error', (
      tester,
    ) async {
      final path = '${dir.path}/phase1.db';
      writeTablelessFile(path);
      final db = AppDatabase(NativeDatabase(File(path)));
      final log = await pumpApp(tester, database: db);
      await goToTab(tester, 'Tasks');
      expect(find.text('Nothing due yet'), findsOneWidget);
      expect(find.textContaining('SEM-APP-001'), findsNothing);
      expect(find.text('Something went wrong on this screen.'), findsNothing);
      expect(log.entries, isEmpty);
    }, variant: bothPlatforms);
  });
}
