import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/dev/seed_semester.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../drift/app_database/generated/schema_v1.dart' as v1;

/// An app killed during a COMMIT leaves a half-written file and a "hot"
/// `-journal`. SQLite rolls it back, but only on a read-write connection.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late DbFiles files;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('semesteros_journal');
    addTearDown(() => dir.deleteSync(recursive: true));
    files = DbFiles(Directory('${dir.path}/app')..createSync());
  });

  List<String> titles(String path) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      return [
        for (final r in db.select(
          'SELECT title, description FROM tasks ORDER BY id',
        ))
          '${r['title']} ${r['description']}',
      ];
    } finally {
      db.close();
    }
  }

  Future<String> healthy(int version) async {
    final path = '${dir.path}/source_$version.db';
    if (version == 1) {
      final old = v1.DatabaseAtV1(NativeDatabase(File(path)));
      await old.customSelect('SELECT 1').get();
      await old.customStatement('INSERT INTO settings (updated_at) VALUES (1)');
      await old.customStatement('INSERT INTO data_version DEFAULT VALUES');
      for (var i = 0; i < 60; i++) {
        await old.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, '
          'deadline_minute, estimated_minutes, priority, status, created_at, '
          "updated_at) VALUES ('t$i', 'Task $i', 'exam', '2026-10-20', 0, 60, "
          "'low', 'incomplete', 1, 1)",
        );
      }
      await old.close();
    } else {
      final db = AppDatabase(NativeDatabase(File(path)));
      await SeedSemester.load(db);
      await db.close();
    }
    return path;
  }

  /// Copies [source] and its journal to the app's file in the middle of a
  /// transaction too big for the page cache: what a kill during COMMIT leaves.
  void killMidCommit(String source) {
    final db = sqlite3.open(source)
      ..execute('PRAGMA journal_mode = DELETE')
      ..execute('PRAGMA cache_size = 1')
      ..execute('BEGIN')
      ..execute(
        'UPDATE tasks SET description = substr(hex(randomblob(2400)), 1, 4800)',
      );
    File(source).copySync(files.dbPath);
    File('$source-journal').copySync(files.journalPath);
    db
      ..execute('ROLLBACK')
      ..close();
  }

  for (final version in [1, 2]) {
    test('a hot journal of a version $version file is rolled back and the data '
        'opens', () async {
      final source = await healthy(version);
      final before = titles(source);
      killMidCommit(source);
      expect(
        () => titles(files.dbPath),
        throwsA(isA<SqliteException>()),
        reason: 'the copy is hot: a read-only connection cannot use it',
      );

      final result = await openDatabaseSafely(files, ErrorLog());
      addTearDown(() async => result.db?.close());

      expect(result.failure, isNull);
      expect(File(files.journalPath).existsSync(), isFalse);
      expect(titles(files.dbPath), before);
      if (version == 1) {
        expect(titles(files.backupPath), before, reason: 'backed up after');
      }
    });
  }

  test('a journal that is junk loses nothing', () async {
    final source = await healthy(2);
    File(source).copySync(files.dbPath);
    File(files.journalPath).writeAsStringSync('junk' * 2000);

    final result = await openDatabaseSafely(files, ErrorLog());
    addTearDown(() async => result.db?.close());

    expect(result.failure, isNull);
    expect(titles(files.dbPath), titles(source));
  });

  /// A file that is refused with a journal beside it, and a good backup.
  Future<List<String>> refusedWithJournal() async {
    final source = await healthy(2);
    File(source).copySync(files.backupPath);
    File(files.dbPath).writeAsStringSync('junk' * 2000);
    final other = await healthy(1);
    killMidCommit(other);
    File(files.dbPath).writeAsStringSync('junk' * 2000);
    return titles(source);
  }

  test('Restore moves the journal away: it is never applied to the restored '
      'file', () async {
    final backup = await refusedWithJournal();
    files.restoreFromBackup();

    expect(File(files.journalPath).existsSync(), isFalse);
    expect(
      dir.listSync(recursive: true).map((e) => e.path),
      anyElement(endsWith('Z.db-journal')),
    );
    final result = await openDatabaseSafely(files, ErrorLog());
    addTearDown(() async => result.db?.close());
    expect(result.failure, isNull);
    expect(titles(files.dbPath), backup);
  });

  test('Start fresh moves the journal with its file', () async {
    await refusedWithJournal();
    final moved = files.moveAside();

    expect(moved, anyElement(endsWith('Z.db-journal')));
    expect(File(files.journalPath).existsSync(), isFalse);
    final result = await openDatabaseSafely(files, ErrorLog());
    addTearDown(() async => result.db?.close());
    expect(result.failure, isNull);
  });

  test('a move that fails puts the journal back', () async {
    await refusedWithJournal();
    final failing = DbFiles(
      files.directory,
      rename: (from, to) {
        if (from == files.dbPath) throw const FileSystemException('no');
        File(from).renameSync(to);
      },
    );
    expect(failing.moveAside, throwsA(isA<FileSystemException>()));
    expect(File(files.journalPath).existsSync(), isTrue);
  });

  test('a journal with no database is not applied to a new one', () async {
    File(files.journalPath).writeAsStringSync('junk' * 200);
    final result = await openDatabaseSafely(files, ErrorLog());
    expect(result.failure, isA<DatabaseCorruptFailure>());
  });
}
