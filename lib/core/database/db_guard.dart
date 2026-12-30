import 'dart:io';

import 'package:drift/drift.dart'
    show CouldNotRollBackException, DriftWrappedException;
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:sqlite3/sqlite3.dart';

enum DbGuardStatus { missing, ok, corrupt, tooNew }

class DbGuardResult {
  const DbGuardResult(this.status, {this.foundVersion});
  final DbGuardStatus status;

  /// `PRAGMA user_version` of the file, when it could be read.
  final int? foundVersion;

  bool get canOpen =>
      status == DbGuardStatus.ok || status == DbGuardStatus.missing;
}

/// Checks the database file with raw sqlite3 before Drift opens it
/// (ARCHITECTURE §10): `PRAGMA user_version` against the schema version this
/// build supports, then integrity via `PRAGMA quick_check`. SQLite reads a
/// `-wal` file next to the database on open, so committed data that was never
/// checkpointed is part of what is checked.
abstract final class DbGuard {
  static DbGuardResult check(
    String path, {
    required int supportedSchemaVersion,
  }) {
    if (!File(path).existsSync()) {
      // A leftover non-empty -wal or -journal with no main file cannot be trusted: opening
      // would make SQLite replay frames into a brand-new file. Route it to the
      // recovery screen, which moves the sidecars aside instead of deleting.
      return _hasContent('$path-wal') || _hasContent('$path-journal')
          ? const DbGuardResult(DbGuardStatus.corrupt)
          : const DbGuardResult(DbGuardStatus.missing);
    }
    Database? db;
    try {
      // Read-only: the guard must not create files, checkpoint a -wal into a
      // damaged database or delete one on close (recovery keeps every file).
      // The exception is a -journal: an app killed during a commit leaves a
      // half-written file that only a read-write connection can roll back, and
      // SQLite does so on the first read, before every check below.
      db = sqlite3.open(
        path,
        mode: File('$path-journal').existsSync()
            ? OpenMode.readWrite
            : OpenMode.readOnly,
      );
      final version = db.userVersion;
      if (version > supportedSchemaVersion) {
        return DbGuardResult(DbGuardStatus.tooNew, foundVersion: version);
      }
      final rows = db.select('PRAGMA quick_check');
      final healthy = rows.length == 1 && rows.first.values.first == 'ok';
      if (!healthy) return const DbGuardResult(DbGuardStatus.corrupt);
      return DbGuardResult(DbGuardStatus.ok, foundVersion: version);
    } on SqliteException {
      return const DbGuardResult(DbGuardStatus.corrupt);
    } finally {
      db?.close();
    }
  }

  static bool _hasContent(String path) {
    final file = File(path);
    return file.existsSync() && file.lengthSync() > 0;
  }

  /// SQLITE_FULL or the file system's ENOSPC. Matched as text: an error from
  /// the database isolate arrives wrapped, and both messages are fixed.
  static bool isDiskFull(Object error) {
    final text = '$error';
    return text.contains('database or disk is full') ||
        text.contains('No space left on device');
  }

  /// Writes a consistent, compacted copy of the database at [path] to
  /// [backupPath] with `VACUUM INTO` (ARCHITECTURE §10). Returns false when
  /// there is no database yet. Throws [StateError] when the database is not
  /// healthy, so a good backup is never replaced by a damaged copy.
  ///
  /// The copy is written to a temporary name and renamed over [backupPath], so
  /// an interrupted backup leaves the previous one intact and a stale backup is
  /// overwritten.
  static bool backup(
    String path,
    String backupPath, {
    required int supportedSchemaVersion,
  }) {
    final result = check(path, supportedSchemaVersion: supportedSchemaVersion);
    if (result.status == DbGuardStatus.missing) return false;
    if (result.status != DbGuardStatus.ok) {
      throw StateError(
        'Refusing to back up a database that is ${result.status.name}',
      );
    }
    final temp = File('$backupPath.tmp');
    if (temp.existsSync()) temp.deleteSync();
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      db.execute('VACUUM INTO ?', [temp.path]);
      temp.renameSync(backupPath);
    } catch (_) {
      if (temp.existsSync()) temp.deleteSync();
      rethrow;
    } finally {
      db.close();
    }
    return true;
  }

  /// SQLITE_CORRUPT (11) and SQLITE_NOTADB (26): errors that send the user to
  /// the recovery screen when they surface after open. Looks through the
  /// wrappers Drift puts around the original error (background isolate and
  /// statement wrappers).
  static bool isCorruption(Object error) {
    final inner = switch (error) {
      DriftRemoteException(:final remoteCause) => remoteCause,
      DriftWrappedException(:final cause?) => cause,
      CouldNotRollBackException(:final cause) => cause,
      _ => null,
    };
    if (inner != null) return isCorruption(inner);
    return error is SqliteException &&
        (error.resultCode == 11 || error.resultCode == 26);
  }
}
