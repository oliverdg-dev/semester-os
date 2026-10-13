import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:semester_os/core/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

/// Names of every table of the app's schema, read from the generated database
/// class so the list cannot drift from the schema.
List<String> schemaTableNames() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return [for (final t in AppDatabase.memory().allTables) t.actualTableName];
}

/// Empty stand-ins for every schema table. A file that has them looks like a
/// complete database to the repair of a table-less file (ARCHITECTURE §10)
/// while still holding the fixture's own table `t`.
void _addSchemaTables(Database db) {
  for (final name in schemaTableNames()) {
    db.execute('CREATE TABLE "$name" (x)');
  }
}

/// Database file fixtures for DbGuard and recovery tests (ARCHITECTURE §10).

/// A healthy database with table `t(x)` holding [rows] rows and the given
/// `user_version`, closed cleanly (no -wal left behind).
///
/// [schemaTables] adds empty stand-ins for the app's tables, so Drift sees a
/// complete database at the current version instead of an inconsistent one.
void createHealthyDb(
  String path, {
  int rows = 3,
  int version = 1,
  bool schemaTables = false,
}) {
  final db = sqlite3.open(path)
    ..execute('CREATE TABLE t (x TEXT)')
    ..userVersion = version;
  if (schemaTables) _addSchemaTables(db);
  for (var i = 0; i < rows; i++) {
    db.execute('INSERT INTO t VALUES (?)', ['row $i ${'x' * 200}']);
  }
  db.close();
}

/// A database whose committed data sits only in the `-wal` file (never
/// checkpointed), the state after the app is killed mid-session. Built by
/// copying the main file and `-wal` while the writer is still open, which is
/// what an abrupt kill leaves on disk. Returns after the copy; the writer is
/// then closed (its own files are cleaned up).
void createUncheckpointedWalDb(
  String path, {
  required String scratchDir,
  int rows = 3,
  int version = 1,
  bool schemaTables = false,
}) {
  final source = '$scratchDir/wal_source.db';
  final writer = sqlite3.open(source)
    ..execute('PRAGMA journal_mode = WAL')
    ..execute('PRAGMA wal_autocheckpoint = 0')
    ..execute('CREATE TABLE t (x TEXT)')
    ..userVersion = version;
  if (schemaTables) _addSchemaTables(writer);
  for (var i = 0; i < rows; i++) {
    writer.execute('INSERT INTO t VALUES (?)', ['row $i ${'x' * 200}']);
  }
  File(source).copySync(path);
  File('$source-wal').copySync('$path-wal');
  writer.close();
}

/// Overwrites every page after the first with deterministic noise. Page 1
/// (the header, `sqlite_master`, `user_version`) stays intact, so the file
/// still looks like a database until its tables are read.
void corruptAfterHeader(String path, {int pageSize = 4096}) {
  final file = File(path);
  final bytes = file.readAsBytesSync();
  final random = Random(42);
  for (var i = pageSize; i < bytes.length; i++) {
    bytes[i] = random.nextInt(256);
  }
  file.writeAsBytesSync(bytes);
}

/// True when [path] starts with the SQLite magic string.
bool hasSqliteHeader(String path) {
  final bytes = File(path).openSync().readSync(16);
  return String.fromCharCodes(Uint8List.fromList(bytes)) ==
      'SQLite format 3\u0000';
}

/// Number of rows in `t`, read with plain sqlite3 (no guard).
int rowCount(String path) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return db.select('SELECT count(*) AS n FROM t').first['n'] as int;
  } finally {
    db.close();
  }
}

/// Names of the files in [dir], sorted.
List<String> fileNames(Directory dir) =>
    dir
        .listSync()
        .map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last)
        .toList()
      ..sort();

/// A database whose only damage is inside an index: `t(x)` with index `i`, the
/// index b-tree page's cell count (bytes 3-4 of the page header) zeroed. The
/// file opens, `user_version` and `PRAGMA quick_check` both run without
/// throwing, and quick_check reports rows other than `ok`. This is the case
/// where the guard must read the result, not rely on an exception.
void corruptIndexOnly(String path, {int rows = 20, int version = 1}) {
  final db = sqlite3.open(path)
    ..execute('CREATE TABLE t (x TEXT)')
    ..execute('CREATE INDEX i ON t(x)')
    ..userVersion = version;
  for (var i = 0; i < rows; i++) {
    db.execute('INSERT INTO t VALUES (?)', ['row $i']);
  }
  final root =
      db
              .select("SELECT rootpage FROM sqlite_master WHERE name = 'i'")
              .first['rootpage']
          as int;
  final pageSize = db.select('PRAGMA page_size').first['page_size'] as int;
  db.close();

  final bytes = File(path).readAsBytesSync();
  final offset = (root - 1) * pageSize;
  bytes[offset + 3] = 0;
  bytes[offset + 4] = 0;
  File(path).writeAsBytesSync(bytes);
}
