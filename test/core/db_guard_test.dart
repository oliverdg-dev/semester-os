import 'dart:io';

import 'package:drift/drift.dart' show DriftWrappedException;
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_guard.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/db_fixtures.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('semesteros_guard'));
  tearDown(() => dir.deleteSync(recursive: true));

  DbGuardResult check(String path) => DbGuard.check(
    path,
    supportedSchemaVersion: AppDatabase.currentSchemaVersion,
  );

  test('a missing file can be created', () {
    final result = check(p.join(dir.path, 'none.db'));
    expect(result.status, DbGuardStatus.missing);
    expect(result.canOpen, isTrue);
    expect(
      File(p.join(dir.path, 'none.db')).existsSync(),
      isFalse,
      reason: 'the guard must not create the file',
    );
  });

  test('a healthy database at the current version opens', () {
    final path = p.join(dir.path, 'ok.db');
    createHealthyDb(path, version: AppDatabase.currentSchemaVersion);
    final result = check(path);
    expect(result.status, DbGuardStatus.ok);
    expect(result.foundVersion, AppDatabase.currentSchemaVersion);
  });

  test('an older version is allowed (Drift migrates it)', () {
    final path = p.join(dir.path, 'old.db');
    createHealthyDb(path, version: 0);
    expect(check(path).status, DbGuardStatus.ok);
    expect(
      DbGuard.check(path, supportedSchemaVersion: 3).status,
      DbGuardStatus.ok,
    );
  });

  test('a file that is not a database is refused as corrupt', () {
    final path = p.join(dir.path, 'junk.db');
    File(path).writeAsStringSync(
      'this is not a sqlite database at all, just text' * 100,
    );
    final result = check(path);
    expect(result.status, DbGuardStatus.corrupt);
    expect(result.canOpen, isFalse);
  });

  test('a database from a newer app version is refused', () {
    final path = p.join(dir.path, 'new.db');
    createHealthyDb(path, version: AppDatabase.currentSchemaVersion + 1);
    final result = check(path);
    expect(result.status, DbGuardStatus.tooNew);
    expect(result.canOpen, isFalse);
    expect(result.foundVersion, AppDatabase.currentSchemaVersion + 1);
  });

  test('a newer user_version is found even when it lives only in the -wal', () {
    final path = p.join(dir.path, 'new_wal.db');
    createUncheckpointedWalDb(
      path,
      scratchDir: dir.path,
      version: AppDatabase.currentSchemaVersion + 4,
    );
    expect(File('$path-wal').lengthSync(), greaterThan(0));
    final result = check(path);
    expect(result.status, DbGuardStatus.tooNew);
    expect(result.foundVersion, AppDatabase.currentSchemaVersion + 4);
  });

  group('uncheckpointed WAL fixture', () {
    late String path;

    setUp(() {
      path = p.join(dir.path, 'wal.db');
      createUncheckpointedWalDb(
        path,
        scratchDir: dir.path,
        rows: 5,
        schemaTables: true,
      );
    });

    test('the fixture really keeps the data only in the -wal', () {
      expect(File('$path-wal').lengthSync(), greaterThan(0));
      final mainOnly = p.join(dir.path, 'main_only.db');
      File(path).copySync(mainOnly);
      final db = sqlite3.open(mainOnly);
      addTearDown(db.close);
      expect(db.userVersion, 0, reason: 'version is only in the WAL');
      expect(
        db.select("SELECT name FROM sqlite_master WHERE name = 't'"),
        isEmpty,
      );
    });

    test('opens healthy and the committed rows are visible', () {
      final result = check(path);
      expect(result.status, DbGuardStatus.ok);
      expect(result.foundVersion, 1);
      expect(rowCount(path), 5);
    });

    test('the Drift database opens it and reads the rows', () async {
      final db = AppDatabase.file(File(path));
      final row = await db
          .customSelect('SELECT count(*) AS n FROM t')
          .getSingle();
      expect(row.read<int>('n'), 5);
      await db.close();
    });
  });

  group('header-valid corrupt file', () {
    late String path;

    setUp(() {
      path = p.join(dir.path, 'corrupt.db');
      createHealthyDb(path, rows: 300);
      corruptAfterHeader(path);
    });

    test('the fixture still passes the cheap checks', () {
      expect(hasSqliteHeader(path), isTrue);
      final db = sqlite3.open(path);
      addTearDown(db.close);
      expect(db.userVersion, 1, reason: 'a user_version-only guard would pass');
    });

    test('is refused as corrupt by quick_check', () {
      final result = check(path);
      expect(result.status, DbGuardStatus.corrupt);
      expect(result.canOpen, isFalse);
    });

    test('a truncated file with a valid header is refused too', () {
      final cut = p.join(dir.path, 'cut.db');
      createHealthyDb(cut, rows: 300);
      final bytes = File(cut).readAsBytesSync();
      File(cut).writeAsBytesSync(bytes.sublist(0, 4096 + 1500));
      expect(hasSqliteHeader(cut), isTrue);
      expect(check(cut).status, DbGuardStatus.corrupt);
    });
  });

  group(
    'header-valid file whose quick_check reports problems without throwing',
    () {
      late String path;

      setUp(() {
        path = p.join(dir.path, 'index_damage.db');
        corruptIndexOnly(path);
      });

      test(
        'the fixture opens and quick_check returns rows, none of them ok',
        () {
          expect(hasSqliteHeader(path), isTrue);
          final db = sqlite3.open(path);
          addTearDown(db.close);
          expect(db.userVersion, 1);
          final rows = db.select('PRAGMA quick_check');
          expect(rows, isNotEmpty);
          expect(rows.first.values.first, isNot('ok'));
        },
      );

      test('is refused as corrupt from the quick_check result alone', () {
        final result = check(path);
        expect(result.status, DbGuardStatus.corrupt);
        expect(result.canOpen, isFalse);
      });
    },
  );

  group('file edge cases', () {
    test('a zero-byte file is a fresh database', () {
      final path = p.join(dir.path, 'empty.db');
      File(path).createSync();
      final result = check(path);
      expect(result.status, DbGuardStatus.ok);
      expect(result.foundVersion, 0);
    });

    test('a -wal with no main file is refused and left untouched', () {
      final path = p.join(dir.path, 'orphan.db');
      createUncheckpointedWalDb(path, scratchDir: dir.path);
      File(path).deleteSync();
      final walBytes = File('$path-wal').readAsBytesSync();

      final result = check(path);

      expect(result.status, DbGuardStatus.corrupt);
      expect(File(path).existsSync(), isFalse, reason: 'not recreated');
      expect(File('$path-wal').readAsBytesSync(), walBytes, reason: 'kept');
    });

    test('an empty -wal or a lone -shm next to no database is harmless', () {
      final path = p.join(dir.path, 'leftover.db');
      File('$path-wal').createSync();
      File('$path-shm').writeAsBytesSync([1, 2, 3]);
      expect(check(path).status, DbGuardStatus.missing);
    });

    test(
      'check never changes the database or its -wal of a refused database',
      () {
        final path = p.join(dir.path, 'refused.db');
        createHealthyDb(path, rows: 300);
        corruptAfterHeader(path);
        File('$path-wal').writeAsBytesSync(List.filled(64, 7));
        final before = {
          for (final f in ['', '-wal']) f: File('$path$f').readAsBytesSync(),
        };

        expect(check(path).status, DbGuardStatus.corrupt);

        for (final entry in before.entries) {
          expect(
            File('$path${entry.key}').readAsBytesSync(),
            entry.value,
            reason: 'file "${entry.key}" must be untouched',
          );
        }
      },
    );

    test('check does not checkpoint a healthy database\'s -wal', () {
      final path = p.join(dir.path, 'keepwal.db');
      createUncheckpointedWalDb(path, scratchDir: dir.path);
      final wal = File('$path-wal').readAsBytesSync();
      final main = File(path).readAsBytesSync();
      expect(check(path).status, DbGuardStatus.ok);
      expect(File('$path-wal').readAsBytesSync(), wal);
      expect(File(path).readAsBytesSync(), main);
    });

    test(
      'a -wal of garbage frames next to a healthy database changes nothing',
      () {
        final path = p.join(dir.path, 'garbage_wal.db');
        createHealthyDb(path, rows: 4);
        File('$path-wal').writeAsBytesSync(List.generate(4096, (i) => i % 251));
        final wal = File('$path-wal').readAsBytesSync();
        final main = File(path).readAsBytesSync();

        final result = check(path);

        // SQLite ignores a WAL whose header does not validate.
        expect(result.status, DbGuardStatus.ok);
        expect(result.foundVersion, 1);
        expect(File(path).readAsBytesSync(), main);
        expect(File('$path-wal').readAsBytesSync(), wal);
        expect(rowCount(path), 4);
      },
    );

    test('check leaves a healthy database readable afterwards', () {
      final path = p.join(dir.path, 'twice.db');
      createHealthyDb(path, rows: 4);
      expect(check(path).status, DbGuardStatus.ok);
      expect(check(path).status, DbGuardStatus.ok);
      expect(rowCount(path), 4);
    });
  });

  group('backup (VACUUM INTO)', () {
    late String path;
    late String backup;

    setUp(() {
      path = p.join(dir.path, 'semesteros.db');
      backup = '$path.bak';
    });

    bool run() => DbGuard.backup(
      path,
      backup,
      supportedSchemaVersion: AppDatabase.currentSchemaVersion,
    );

    test('writes a readable copy with the same rows and user_version', () {
      createHealthyDb(path, rows: 7);
      expect(run(), isTrue);
      expect(check(backup).status, DbGuardStatus.ok);
      expect(check(backup).foundVersion, 1);
      expect(rowCount(backup), 7);
      expect(File('$backup.tmp').existsSync(), isFalse);
    });

    test('overwrites a stale backup', () {
      createHealthyDb(backup, rows: 1);
      createHealthyDb(path, rows: 9);
      expect(run(), isTrue);
      expect(rowCount(backup), 9);
    });

    test('includes data that was only in the -wal', () {
      createUncheckpointedWalDb(path, scratchDir: dir.path, rows: 6);
      expect(run(), isTrue);
      expect(rowCount(backup), 6);
    });

    test('returns false and writes nothing when there is no database', () {
      expect(run(), isFalse);
      expect(File(backup).existsSync(), isFalse);
    });

    test('refuses a corrupt database and keeps the previous backup', () {
      createHealthyDb(backup, rows: 2);
      createHealthyDb(path, rows: 300);
      corruptAfterHeader(path);
      expect(run, throwsStateError);
      expect(rowCount(backup), 2, reason: 'good backup survives');
      expect(File('$backup.tmp').existsSync(), isFalse);
    });

    test('a leftover temp file from an interrupted backup is replaced', () {
      createHealthyDb(path, rows: 3);
      File('$backup.tmp').writeAsStringSync('partial');
      expect(run(), isTrue);
      expect(rowCount(backup), 3);
    });

    test('does not modify the source database', () {
      createHealthyDb(path, rows: 3);
      final before = File(path).readAsBytesSync();
      run();
      expect(File(path).readAsBytesSync(), before);
    });
  });

  group('runtime corruption', () {
    test('result codes are recognised, including extended codes', () {
      expect(
        DbGuard.isCorruption(
          SqliteException(extendedResultCode: 11, message: 'corrupt'),
        ),
        isTrue,
      );
      expect(
        DbGuard.isCorruption(
          SqliteException(extendedResultCode: 26, message: 'notadb'),
        ),
        isTrue,
      );
      expect(
        DbGuard.isCorruption(
          SqliteException(extendedResultCode: 267, message: 'corrupt vtab'),
        ),
        isTrue,
        reason: 'SQLITE_CORRUPT_VTAB masks to 11',
      );
      expect(
        DbGuard.isCorruption(
          SqliteException(extendedResultCode: 19, message: 'constraint'),
        ),
        isFalse,
      );
      expect(DbGuard.isCorruption(StateError('x')), isFalse);
    });

    test('is recognised through a Drift statement wrapper', () {
      final inner = SqliteException(extendedResultCode: 11, message: 'bad');
      expect(
        DbGuard.isCorruption(DriftWrappedException(message: 'm', cause: inner)),
        isTrue,
      );
      expect(
        DbGuard.isCorruption(
          DriftWrappedException(message: 'm', cause: StateError('x')),
        ),
        isFalse,
      );
      expect(
        DbGuard.isCorruption(DriftWrappedException(message: 'm')),
        isFalse,
      );
    });

    test('a real corruption after open surfaces through the Drift isolate and is recognised', () async {
      final path = p.join(dir.path, 'live.db');
      // Create the schema, close, then reopen: the page cache is cold.
      final first = AppDatabase.file(File(path));
      await first.customSelect('SELECT 1').get();
      await first.close();
      final db = AppDatabase.file(File(path));
      await db.customSelect('SELECT 1').get();
      corruptAfterHeader(path);

      Object? error;
      try {
        await db.customSelect('SELECT count(*) FROM tasks').get();
      } on Object catch (e) {
        error = e;
      }
      await db.close().catchError((Object _) {});

      expect(error, isNotNull, reason: 'the read must fail');
      expect(error, isA<DriftRemoteException>(), reason: 'wrapped by Drift');
      expect(DbGuard.isCorruption(error!), isTrue, reason: '$error');
    });

    test('an ordinary SQL error is not treated as corruption', () async {
      final db = AppDatabase.file(File(p.join(dir.path, 'plain.db')));
      Object? error;
      try {
        await db.customSelect('SELECT * FROM no_such_table').get();
      } on Object catch (e) {
        error = e;
      }
      await db.close();
      expect(error, isNotNull);
      expect(DbGuard.isCorruption(error!), isFalse);
    });
  });

  test('the Drift database opens and answers a query', () async {
    final db = AppDatabase.file(File(p.join(dir.path, 'drift.db')));
    final row = await db.customSelect('SELECT 1 AS one').getSingle();
    expect(row.read<int>('one'), 1);
    await db.close();
  });
}
