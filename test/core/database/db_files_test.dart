import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/database/db_guard.dart';

import '../../support/db_fixtures.dart';

void main() {
  late Directory dir;
  late DbFiles files;

  final stampedAt = DateTime.utc(2026, 10, 13, 10, 15, 30);
  const stamped = 'semesteros.20261013T101530Z.db';

  setUp(() {
    dir = Directory.systemTemp.createTempSync('semesteros_files');
    files = DbFiles(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void writeSet({String body = 'main'}) {
    File(files.dbPath).writeAsStringSync(body);
    File(files.walPath).writeAsStringSync('$body-wal');
    File(files.shmPath).writeAsStringSync('$body-shm');
  }

  test('file names follow ARCHITECTURE §10', () {
    expect(p.basename(files.dbPath), 'semesteros.db');
    expect(p.basename(files.walPath), 'semesteros.db-wal');
    expect(p.basename(files.shmPath), 'semesteros.db-shm');
    expect(p.basename(files.backupPath), 'semesteros.db.bak');
  });

  group('Start fresh (moveAside)', () {
    test('moves db, -wal and -shm together to a timestamped name', () {
      writeSet();
      final moved = withClock(Clock.fixed(stampedAt), () => files.moveAside());

      expect(fileNames(dir), [stamped, '$stamped-shm', '$stamped-wal']);
      expect(moved.map(p.basename), unorderedEquals(fileNames(dir)));
      expect(File(files.dbPath).existsSync(), isFalse);
      expect(File(files.walPath).existsSync(), isFalse);
      expect(File(files.shmPath).existsSync(), isFalse);
    });

    test('deletes nothing: every byte survives under the new names', () {
      writeSet(body: 'precious');
      withClock(Clock.fixed(stampedAt), () => files.moveAside());
      expect(File(p.join(dir.path, stamped)).readAsStringSync(), 'precious');
      expect(
        File(p.join(dir.path, '$stamped-wal')).readAsStringSync(),
        'precious-wal',
      );
      expect(
        File(p.join(dir.path, '$stamped-shm')).readAsStringSync(),
        'precious-shm',
      );
    });

    test('works when -wal and -shm are absent', () {
      File(files.dbPath).writeAsStringSync('main');
      final moved = withClock(Clock.fixed(stampedAt), () => files.moveAside());
      expect(fileNames(dir), [stamped]);
      expect(moved, hasLength(1));
    });

    test('works with a -wal but no -shm', () {
      File(files.dbPath).writeAsStringSync('main');
      File(files.walPath).writeAsStringSync('wal');
      withClock(Clock.fixed(stampedAt), () => files.moveAside());
      expect(fileNames(dir), [stamped, '$stamped-wal']);
    });

    test('moves a lone -wal (no main file) so it cannot be replayed later', () {
      File(files.walPath).writeAsStringSync('wal');
      withClock(Clock.fixed(stampedAt), () => files.moveAside());
      expect(fileNames(dir), ['$stamped-wal']);
    });

    test('does nothing, and does not fail, when there are no files', () {
      expect(files.moveAside(), isEmpty);
      expect(fileNames(dir), isEmpty);
    });

    test('never overwrites an earlier moved set made in the same second', () {
      withClock(Clock.fixed(stampedAt), () {
        writeSet(body: 'first');
        files.moveAside();
        writeSet(body: 'second');
        files.moveAside();
      });
      expect(fileNames(dir), hasLength(6));
      expect(File(p.join(dir.path, stamped)).readAsStringSync(), 'first');
      expect(
        File(p.join(dir.path, 'semesteros.20261013T101530Z-1.db'))
            .readAsStringSync(),
        'second',
      );
    });

    test('leaves unrelated files and the backup alone', () {
      writeSet();
      File(files.backupPath).writeAsStringSync('bak');
      File(p.join(dir.path, 'other.txt')).writeAsStringSync('other');
      withClock(Clock.fixed(stampedAt), () => files.moveAside());
      expect(File(files.backupPath).readAsStringSync(), 'bak');
      expect(File(p.join(dir.path, 'other.txt')).existsSync(), isTrue);
    });

    test('the moved set still opens as a database (data in -wal included)', () {
      createUncheckpointedWalDb(files.dbPath, scratchDir: dir.path, rows: 4);
      withClock(Clock.fixed(stampedAt), () => files.moveAside());
      final moved = p.join(dir.path, stamped);
      expect(
        DbGuard.check(moved, supportedSchemaVersion: 1).status,
        DbGuardStatus.ok,
      );
      expect(rowCount(moved), 4);
    });

    test('a move that fails part-way puts everything back', () {
      var calls = 0;
      final flaky = DbFiles(
        dir,
        rename: (from, to) {
          if (++calls == 3) throw const FileSystemException('disk says no');
          File(from).renameSync(to);
        },
      );
      writeSet(body: 'keep');
      expect(() => flaky.moveAside(), throwsA(isA<FileSystemException>()));
      expect(fileNames(dir), [
        'semesteros.db',
        'semesteros.db-shm',
        'semesteros.db-wal',
      ]);
      expect(File(files.dbPath).readAsStringSync(), 'keep');
      expect(File(files.walPath).readAsStringSync(), 'keep-wal');
      expect(File(files.shmPath).readAsStringSync(), 'keep-shm');
    });
  });

  group('Restore from a backup', () {
    test('no backup file means there is nothing to restore', () {
      expect(files.hasRestorableBackup, isFalse);
      writeSet();
      expect(() => files.restoreFromBackup(), throwsStateError);
      expect(fileNames(dir), hasLength(3), reason: 'nothing moved');
    });

    test('a corrupt backup is not offered and not restored', () {
      createHealthyDb(files.backupPath, rows: 300);
      corruptAfterHeader(files.backupPath);
      File(files.dbPath).writeAsStringSync('current');
      expect(files.hasRestorableBackup, isFalse);
      expect(() => files.restoreFromBackup(), throwsStateError);
      expect(File(files.dbPath).readAsStringSync(), 'current');
    });

    test('a backup from a newer app version is not offered', () {
      createHealthyDb(
        files.backupPath,
        version: AppDatabase.currentSchemaVersion + 1,
      );
      expect(files.hasRestorableBackup, isFalse);
    });

    test(
      'createBackup then restore brings the data back; the backup stays',
      () {
        createHealthyDb(files.dbPath, rows: 6);
        expect(files.createBackup(), isTrue);
        expect(files.hasRestorableBackup, isTrue);

        // The live database is then damaged and its -wal/-shm are stale.
        corruptAfterHeader(files.dbPath);
        File(files.walPath).writeAsStringSync('stale wal');
        File(files.shmPath).writeAsStringSync('stale shm');

        withClock(Clock.fixed(stampedAt), () => files.restoreFromBackup());

        expect(files.check().status, DbGuardStatus.ok);
        expect(rowCount(files.dbPath), 6);
        expect(File(files.walPath).existsSync(), isFalse);
        expect(File(files.shmPath).existsSync(), isFalse);
        expect(File(files.backupPath).existsSync(), isTrue, reason: 'kept');
        expect(File('${files.dbPath}.restoring').existsSync(), isFalse);
        // Nothing deleted: the damaged files are still there, moved aside.
        expect(
          fileNames(dir),
          containsAll([stamped, '$stamped-wal', '$stamped-shm']),
        );
        expect(
          File(p.join(dir.path, '$stamped-wal')).readAsStringSync(),
          'stale wal',
        );
      },
    );

    test('restores when there is no current database at all', () {
      createHealthyDb(files.backupPath, rows: 2);
      files.restoreFromBackup();
      expect(rowCount(files.dbPath), 2);
      expect(fileNames(dir), ['semesteros.db', 'semesteros.db.bak']);
    });

    test('a failure while installing the restored file puts the old files back', () {
      createHealthyDb(files.backupPath, rows: 2);
      writeSet(body: 'current');
      var calls = 0;
      final flaky = DbFiles(
        dir,
        rename: (from, to) {
          // wal, shm, db move aside (calls 1-3); installing the copy is call 4.
          if (++calls == 4) throw const FileSystemException('no');
          File(from).renameSync(to);
        },
      );
      expect(
        () => flaky.restoreFromBackup(),
        throwsA(isA<FileSystemException>()),
      );
      expect(File(files.dbPath).readAsStringSync(), 'current');
      expect(File(files.walPath).readAsStringSync(), 'current-wal');
      expect(File(files.shmPath).readAsStringSync(), 'current-shm');
    });
  });

  test('createBackup is false when there is no database', () {
    expect(files.createBackup(), isFalse);
  });

  test('restoring leaves the backup date as it was', () {
    createHealthyDb(files.backupPath, rows: 2);
    File(files.backupPath).setLastModifiedSync(DateTime(2026, 3, 6, 12));
    writeSet();
    files.restoreFromBackup();
    expect(files.backupTime, DateTime(2026, 3, 6, 12));
  });

  test('backupTime is the backup file date, null without one', () {
    expect(files.backupTime, isNull);
    File(files.backupPath)
      ..writeAsStringSync('x')
      ..setLastModifiedSync(DateTime(2026, 3, 6, 12));
    expect(files.backupTime, DateTime(2026, 3, 6, 12));
  });
}
