import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:sqlite3/sqlite3.dart' show SqliteException;
import 'package:uuid/uuid.dart';

import '../errors/failure.dart';
import 'app_database.dart';
import 'db_guard.dart';

/// Shared plumbing for repositories (ARCHITECTURE §3, §8): the soft-delete base
/// query, ids, instants, and one transaction wrapper that turns SQLite
/// failures into coded [Failure]s. Only repositories import this file.

/// Produces a new row id. Tests inject a counter for deterministic ids.
typedef IdGenerator = String Function();

const _uuid = Uuid();

/// A fresh UUID v4 (ARCHITECTURE §5).
String newId() => _uuid.v4();

/// An instant as UTC epoch milliseconds, the stored form.
int toEpochMs(DateTime instant) => instant.toUtc().millisecondsSinceEpoch;

/// The stored form read back as a UTC instant.
DateTime fromEpochMs(int ms) =>
    DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

extension LiveRows on GeneratedDatabase {
  /// The base query of every repository read: rows of [table] that are not
  /// soft-deleted (`deleted_at IS NULL`). Queries that must also see
  /// tombstones (Undo, the backup exporter's own rule) say so explicitly by
  /// not using this.
  SimpleSelectStatement<T, D> selectLive<T extends Tracked, D>(
    ResultSetImplementation<T, D> table,
  ) => select(table)..where((t) => t.deletedAt.isNull());
}

/// Runs [body] in one transaction. A failure thrown by [body] passes through;
/// a SQLite error (disk full, constraint) becomes [DatabaseWriteFailure]
/// (SEM-DB-003) after the transaction rolled back, keeping the original stack.
/// Corruption is rethrown untouched so the error log can route it to the
/// recovery screen (SEM-DB-004).
Future<T> runWrite<T>(AppDatabase db, Future<T> Function() body) async {
  try {
    return await db.transaction(body);
  } on Failure {
    rethrow;
  } on Object catch (error, stack) {
    if (writeFailureFor(error) == null) rethrow;
    Error.throwWithStackTrace(const DatabaseWriteFailure(), stack);
  }
}

/// The failure a failed write surfaces as, or null when [error] must pass
/// through unchanged: it is not a database error (a bug) or it is corruption.
Failure? writeFailureFor(Object error) {
  if (error is Failure) return error;
  if (DbGuard.isCorruption(error) || !_isDatabase(error)) return null;
  return const DatabaseWriteFailure();
}

bool _isDatabase(Object error) => switch (error) {
  SqliteException() => true,
  DriftWrappedException() => true,
  DriftRemoteException() => true,
  CouldNotRollBackException() => true,
  InvalidDataException() => true,
  _ => false,
};

/// The current instant of [clock] as stored milliseconds.
int nowMs(Clock clock) => toEpochMs(clock.now());

/// Splits [ids] so no statement binds more variables than SQLite allows.
Iterable<List<String>> idChunks(List<String> ids, [int size = 500]) sync* {
  for (var i = 0; i < ids.length; i += size) {
    yield ids.sublist(i, i + size > ids.length ? ids.length : i + size);
  }
}
