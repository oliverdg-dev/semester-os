import 'dart:io';

import 'package:clock/clock.dart';
import 'package:path/path.dart' as p;

import 'app_database.dart';
import 'db_guard.dart';

/// The database file and its sidecars inside one directory (ARCHITECTURE §10).
/// All recovery file work goes through here, so tests point it at a temporary
/// directory. Nothing in this class deletes user data: the files are moved or
/// copied, never removed (stale temporary files of our own excepted).
class DbFiles {
  DbFiles(
    this.directory, {
    this.name = AppDatabase.fileName,
    this.supportedSchemaVersion = AppDatabase.currentSchemaVersion,
    void Function(String from, String to)? rename,
  }) : _rename = rename ?? _renameFile;

  static void _renameFile(String from, String to) => File(from).renameSync(to);

  /// Moves a file. A seam so tests can make a move fail part-way.
  final void Function(String from, String to) _rename;

  final Directory directory;
  final String name;
  final int supportedSchemaVersion;

  String get dbPath => p.join(directory.path, name);
  String get walPath => '$dbPath-wal';
  String get shmPath => '$dbPath-shm';
  String get journalPath => '$dbPath-journal';
  String get backupPath => '$dbPath.bak';

  DbGuardResult check() =>
      DbGuard.check(dbPath, supportedSchemaVersion: supportedSchemaVersion);

  /// Refreshes `semesteros.db.bak` with `VACUUM INTO`. Returns false when there
  /// is no database to back up.
  bool createBackup() => DbGuard.backup(
    dbPath,
    backupPath,
    supportedSchemaVersion: supportedSchemaVersion,
  );

  /// True when a backup exists and itself passes the guard, so offering
  /// "Restore from a backup" always leads to a database that opens.
  bool get hasRestorableBackup =>
      File(backupPath).existsSync() &&
      DbGuard.check(
            backupPath,
            supportedSchemaVersion: supportedSchemaVersion,
          ).status ==
          DbGuardStatus.ok;

  /// When the backup was written, in the device's time zone; null when the
  /// file system cannot say.
  DateTime? get backupTime {
    try {
      return File(backupPath).lastModifiedSync();
    } on FileSystemException {
      return null;
    }
  }

  /// "Start fresh": moves the database, `-wal`, `-shm` and `-journal` together to a
  /// timestamped name (`semesteros.20261013T101530Z.db` plus sidecars, which
  /// keeps them a set SQLite could open). Files that do not exist are skipped.
  /// If a move fails, the ones already moved are put back and the error is
  /// rethrown. Returns the new paths.
  List<String> moveAside() => [for (final move in _moveAside()) move.$2];

  List<(String from, String to)> _moveAside() {
    final target = _freshTarget();
    final moves = <(String from, String to)>[
      (walPath, '$target-wal'),
      (shmPath, '$target-shm'),
      (journalPath, '$target-journal'),
      (dbPath, target),
    ];
    final done = <(String from, String to)>[];
    try {
      for (final move in moves) {
        if (!File(move.$1).existsSync()) continue;
        _rename(move.$1, move.$2);
        done.add(move);
      }
    } catch (_) {
      _undo(done);
      rethrow;
    }
    return done;
  }

  void _undo(List<(String from, String to)> moves) {
    for (final move in moves.reversed) {
      _rename(move.$2, move.$1);
    }
  }

  /// "Restore from a backup": the current files are moved aside exactly like
  /// [moveAside], then a copy of the backup (which stays in place) becomes the
  /// database. The copy is made first, so a failed copy changes nothing.
  void restoreFromBackup() {
    if (!hasRestorableBackup) {
      throw StateError('No usable backup to restore');
    }
    final staging = File('$dbPath.restoring');
    if (staging.existsSync()) staging.deleteSync();
    File(backupPath).copySync(staging.path);
    final moved = _moveAside();
    try {
      _rename(staging.path, dbPath);
    } catch (_) {
      _undo(moved);
      rethrow;
    }
  }

  /// A target name no existing file uses: `<stem>.<UTC stamp>[-n]<ext>`.
  String _freshTarget() {
    final stamp = clock.now().toUtc().toIso8601String().replaceAll(
      RegExp(r'[-:]|\.\d+'),
      '',
    );
    final stem = p.basenameWithoutExtension(name);
    final ext = p.extension(name);
    for (var n = 0; ; n++) {
      final suffix = n == 0 ? '' : '-$n';
      final candidate = p.join(directory.path, '$stem.$stamp$suffix$ext');
      final taken = [
        candidate,
        '$candidate-wal',
        '$candidate-shm',
        '$candidate-journal',
      ].any((path) => File(path).existsSync());
      if (!taken) return candidate;
    }
  }
}
