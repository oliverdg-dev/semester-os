import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/database/db_guard.dart';
import 'package:semester_os/core/dev/seed_semester.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/domain/backup_document.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../support/backup_support.dart';
import '../../support/plan_harness.dart';

/// The write of an import (ARCHITECTURE §11): everything replaced, or nothing.

final _clock = Clock.fixed(DateTime.utc(2026, 10, 13, 7));

BackupRepository _backup(AppDatabase db) =>
    BackupRepository(db, clock: _clock, encode: (d) async => encodeBackup(d));

AppDatabase _memory() {
  final db = AppDatabase.memory();
  addTearDown(db.close);
  return db;
}

/// A row in every table, tombstones, device facts and non-default settings.
Future<void> _fill(AppDatabase db) async {
  await SeedSemester.load(db);
  for (final sql in const [
    'INSERT INTO availability (id, day_of_week, start_minute, end_minute, '
        "created_at, updated_at) VALUES ('old-w', 2, 600, 660, 1, 1)",
    'INSERT INTO availability_exceptions (id, date, start_minute, end_minute, '
        "created_at, updated_at) VALUES ('old-b', '2026-10-20', 600, 660, 1, 1)",
    "INSERT INTO estimate_calibration (task_type) VALUES ('quiz')",
    'INSERT INTO attention_reasons (kind, subject_id) '
        "VALUES ('taskDeleted', 'gone'), ('reviewHiddenOn', '2026-10-12')",
    'UPDATE settings SET last_successful_export_at = 111, '
        "backup_nudge_dismissed_at = 222, theme_mode = 'dark', "
        'break_minutes = 5',
  ]) {
    await db.customStatement(sql);
  }
}

/// The version 1 fixture plus a row for each table it leaves empty.
BackupDocument _incoming() => decodeBackup(
  jsonBytes(
    changed((json) {
      json['planAnsweredAt'] = 1790000000000;
      json['estimateCalibration'] = [
        {'taskType': 'exam'},
      ];
    }),
  ),
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('what is restored', () {
    test('an own export: every row back, a subject deleted with "keep tasks" '
        'left as none, and the device keeps its own export date', () async {
      final source = _memory();
      await _fill(source);
      final h = PlanHarness(database: source);
      await h.subjects.delete(SeedSemester.psychology);
      final bytes = await _backup(source).export();
      final read = decodeBackup(bytes);
      expect(
        read.tasks.singleWhere((t) => t.id == SeedSemester.memoryQuiz),
        isA<BackupTask>().having((t) => t.subjectId, 'subject', isNull),
      );

      final device = _memory();
      await _fill(device);
      await device.customStatement(
        "UPDATE tasks SET title = 'Only here', id = id || 'x' "
        "WHERE id = '${SeedSemester.libraryCard}'",
      );
      await device.customStatement(
        'UPDATE settings SET last_successful_export_at = 999, '
        "backup_nudge_dismissed_at = 888, theme_mode = 'light'",
      );
      await _backup(device).restore(read);

      final got = await _backup(device).read();
      expect(got, read);
      final settings = await device.select(device.settings).getSingle();
      expect(settings.lastSuccessfulExportAt, 999);
      // The restore time, not the 888 that was here: the reminder waits anew.
      expect(
        settings.backupNudgeDismissedAt,
        _clock.now().millisecondsSinceEpoch,
      );
      expect(settings.themeMode, ThemePreference.dark);
      // No tombstone of the old data survives.
      final dump = await fullDump(device);
      for (final rows in dump.values) {
        expect(rows.where((r) => r['deleted_at'] != null), isEmpty);
      }
      // Only the answered mark, from the file.
      expect(dump['attention_reasons'], [
        {'kind': 'answeredAt', 'subject_id': '${read.planAnsweredAt}'},
      ]);

      // A second import of the same file changes nothing but the counter.
      await _backup(device).restore(read);
      expect(await _backup(device).read(), read);
    });

    test('a version 1 file without the optional fields, over data: defaults, '
        'the mark restored, every other reason cleared', () async {
      final db = _memory();
      await _fill(db);
      await _backup(db).restore(_incoming());
      final dump = await fullDump(db);
      expect(dump['tasks']!.map((r) => r['id']), ['t1', 't2']);
      expect(dump['tasks']!.first['priority'], 'medium');
      expect(dump['tasks']!.first['status'], 'incomplete');
      expect(dump['study_sessions']!.single['status'], 'planned');
      expect(dump['milestones']!.single['is_completed'], 0);
      expect(dump['availability']!.single['is_enabled'], 1);
      expect(dump['estimate_calibration']!.single['task_type'], 'exam');
      expect(dump['settings']!.single['break_minutes'], 10);
      expect(dump['settings']!.single['theme_mode'], 'system');
      expect(dump['attention_reasons'], [
        {'kind': 'answeredAt', 'subject_id': '1790000000000'},
      ]);
    });

    test('into an empty install, and an empty file into a full one: '
        'DataVersion moves both times', () async {
      final db = _memory();
      var version = await dataVersionOf(db);
      await _backup(db).restore(_incoming());
      expect(await dataVersionOf(db), greaterThan(version));

      // Nothing to delete and nothing to insert: no trigger fires.
      final empty = _memory();
      final document = await _backup(_memory()).read();
      version = await dataVersionOf(empty);
      await _backup(empty).restore(document);
      expect(await dataVersionOf(empty), greaterThan(version));
    });

    test('a missing settings row is made again', () async {
      final db = _memory();
      await db.customStatement('DELETE FROM settings');
      await _backup(db).restore(_incoming());
      final row = await db.select(db.settings).getSingle();
      expect(row.id, 1);
      expect(row.backupNudgeDismissedAt, _clock.now().millisecondsSinceEpoch);
      expect(row.lastSuccessfulExportAt, isNull);
    });

    test('a running session here ends with the old data; the file\'s paused '
        'one is the live one', () async {
      final db = _memory();
      await _fill(db);
      final h = PlanHarness(database: db);
      final running = await h.addSession(
        SeedSemester.midterm,
        '2026-10-13',
        15,
        0,
        status: SessionStatus.active,
        startedAt: h.now,
        segmentStartedAt: h.now,
      );
      final incoming = decodeBackup(
        jsonBytes(
          changed((json) => rowOf(json, 'studySessions')['status'] = 'active'),
        ),
      );
      await _backup(db).restore(incoming);
      final live = await h.sessions.live();
      expect(live!.id, 'x1');
      expect(live.id, isNot(running.id));
      expect(live.status, SessionStatus.paused);
    });

    test('a large semester over a large one', () async {
      final db = _memory();
      await _fill(db);
      final big = decodeBackup(
        jsonBytes(
          changed((json) {
            json['tasks'] = [
              for (var i = 0; i < 3000; i++)
                {...rowOf(json, 'tasks'), 'id': 'n$i'},
            ];
            json['milestones'] = <Object>[];
            json['studySessions'] = [
              for (var i = 0; i < 3000; i++)
                {...rowOf(json, 'studySessions'), 'id': 's$i', 'taskId': 'n$i'},
            ];
          }),
        ),
      );
      await _backup(db).restore(big);
      expect((await _backup(db).read()).tasks, hasLength(3000));
      await _backup(db).restore(big);
      expect((await _backup(db).read()).sessions, hasLength(3000));
    });

    test('text is stored as text, whatever it looks like', () async {
      const title = "x'); DROP TABLE tasks; --\u202e\u0007";
      final db = _memory();
      await _backup(db).restore(
        decodeBackup(
          jsonBytes(changed((json) => rowOf(json, 'tasks')['title'] = title)),
        ),
      );
      expect((await _backup(db).read()).tasks.first.title, title);
    });
  });

  group('a write that fails leaves everything as it was', () {
    for (final (table, event) in const [
      ('subjects', 'INSERT'),
      ('subjects', 'DELETE'),
      ('tasks', 'INSERT'),
      ('tasks', 'DELETE'),
      ('milestones', 'INSERT'),
      ('milestones', 'DELETE'),
      ('availability', 'INSERT'),
      ('availability', 'DELETE'),
      ('availability_exceptions', 'INSERT'),
      ('availability_exceptions', 'DELETE'),
      ('study_sessions', 'INSERT'),
      ('study_sessions', 'DELETE'),
      ('estimate_calibration', 'INSERT'),
      ('estimate_calibration', 'DELETE'),
      ('attention_reasons', 'INSERT'),
      ('attention_reasons', 'DELETE'),
      ('settings', 'UPDATE'),
      ('data_version', 'UPDATE'),
    ]) {
      test('$event on $table: SEM-BACKUP-014 and equal dumps', () async {
        final db = _memory();
        await _fill(db);
        await db.customStatement(
          'CREATE TRIGGER boom BEFORE $event ON $table '
          "BEGIN SELECT RAISE(ABORT, 'full'); END",
        );
        final before = await fullDump(db);
        await expectLater(
          _backup(db).restore(_incoming()),
          throwsA(isA<BackupRestoreFailure>()),
        );
        expect(await fullDump(db), before);
        final settings = await db.select(db.settings).getSingle();
        expect(settings.backupNudgeDismissedAt, 222);
      });
    }

    // The "Later" date is written with the rest: it moves only if all does.
    for (final (name, event) in const [
      ('an earlier write', 'DELETE ON tasks'),
      ('a later write', 'UPDATE ON data_version'),
      ('its own write', 'UPDATE OF backup_nudge_dismissed_at ON settings'),
    ]) {
      for (final preset in const [null, 222]) {
        test('$name fails: the reminder date stays $preset', () async {
          final db = _memory();
          await _fill(db);
          await db.customStatement(
            'UPDATE settings SET backup_nudge_dismissed_at = ?',
            [preset],
          );
          await db.customStatement(
            'CREATE TRIGGER boom BEFORE $event '
            "BEGIN SELECT RAISE(ABORT, 'full'); END",
          );
          final before = await fullDump(db);
          await expectLater(
            _backup(db).restore(_incoming()),
            throwsA(isA<BackupRestoreFailure>()),
          );
          final settings = await db.select(db.settings).getSingle();
          expect(settings.backupNudgeDismissedAt, preset);
          expect(await fullDump(db), before);
        });
      }
    }

    test('a row the database refuses, though the document says it', () async {
      final db = _memory();
      await _fill(db);
      final before = await fullDump(db);
      final good = _incoming();
      // Not something the validator lets through: a task twice.
      final doubled = BackupDocument(
        exportedAt: good.exportedAt,
        planAnsweredAt: good.planAnsweredAt,
        subjects: good.subjects,
        tasks: [...good.tasks, good.tasks.last],
        milestones: good.milestones,
        windows: good.windows,
        busyTimes: good.busyTimes,
        sessions: good.sessions,
        settings: good.settings,
        calibration: good.calibration,
      );
      await expectLater(
        _backup(db).restore(doubled),
        throwsA(isA<BackupRestoreFailure>()),
      );
      expect(await fullDump(db), before);
    });

    test('corruption is not 014: it goes on to the recovery screen', () async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory().interceptWith(_Corrupt()),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      await expectLater(
        _backup(db).restore(_incoming()),
        throwsA(predicate((Object e) => DbGuard.isCorruption(e))),
      );
    });
  });

  group('a file database', () {
    late Directory dir;
    late DbFiles files;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('semesteros_import');
      addTearDown(() => dir.deleteSync(recursive: true));
      files = DbFiles(Directory('${dir.path}/app')..createSync());
    });

    test('a restart shows the restored data', () async {
      var db = AppDatabase(NativeDatabase(File(files.dbPath)));
      await _fill(db);
      await _backup(db).restore(_incoming());
      final restored = await fullDump(db);
      await db.close();

      final opened = await openDatabaseSafely(files, ErrorLog());
      db = opened.db!;
      addTearDown(db.close);
      expect(await fullDump(db), restored);
    });

    test('killed in the middle of the write: the old data is whole', () async {
      final live = '${dir.path}/live.db';
      var killed = false;
      final db = AppDatabase(
        NativeDatabase(
          File(live),
          setup: (raw) {
            raw.execute('PRAGMA cache_size = 1');
            // What a kill at this moment leaves on disk.
            raw.createFunction(
              functionName: 'kill_here',
              directOnly: false,
              function: (_) {
                File(live).copySync(files.dbPath);
                File('$live-journal').copySync(files.journalPath);
                killed = true;
                return 0;
              },
            );
          },
        ),
      );
      addTearDown(db.close);
      await _fill(db);
      // The last insert of the file, after everything old was deleted and most
      // of the new rows are written.
      await db.customStatement(
        'CREATE TRIGGER k AFTER INSERT ON estimate_calibration '
        'BEGIN SELECT kill_here(); END',
      );
      final before = await fullDump(db);
      final big = decodeBackup(
        jsonBytes(
          changed((json) {
            json['estimateCalibration'] = [
              {'taskType': 'exam'},
            ];
            json['tasks'] = [
              rowOf(json, 'tasks'),
              for (var i = 0; i < 500; i++)
                {
                  ...rowOf(json, 'tasks', 1),
                  'id': 'n$i',
                  'description': 'd' * 4000,
                },
            ];
          }),
        ),
      );
      await _backup(db).restore(big);
      expect(killed, isTrue);
      expect(
        () => sqlite3.open(files.dbPath, mode: OpenMode.readOnly)
          ..select('SELECT * FROM tasks')
          ..close(),
        throwsA(isA<SqliteException>()),
        reason: 'the copy is hot: it was taken mid-write',
      );

      final opened = await openDatabaseSafely(files, ErrorLog());
      addTearDown(() async => opened.db?.close());
      expect(opened.failure, isNull);
      expect(await fullDump(opened.db!), before);
    });
  });

  group('reading the file off the UI isolate', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('semesteros_decode');
      addTearDown(() => dir.deleteSync(recursive: true));
    });

    Future<BackupDocument> decode(List<int> bytes) {
      final file = File('${dir.path}/b')..writeAsBytesSync(bytes);
      return decodeBackupInIsolate(file.path);
    }

    test('gives the document', () async {
      final got = await decode(jsonBytes(fixtureJson()));
      expect(got, decodeBackup(jsonBytes(fixtureJson())));
    });

    for (final (name, bytes, code) in <(String, Uint8List, String)>[
      ('an empty file', textBytes(''), 'SEM-BACKUP-002'),
      ('plain text', textBytes('hello'), 'SEM-BACKUP-002'),
      ('cut off JSON', textBytes('{"schemaVersion":1,'), 'SEM-BACKUP-003'),
      ('no schemaVersion', textBytes('{}'), 'SEM-BACKUP-002'),
      ('a higher version', textBytes('{"schemaVersion":2}'), 'SEM-BACKUP-004'),
      (
        'a session of a missing task',
        jsonBytes(changed((j) => rowOf(j, 'studySessions')['taskId'] = 'nope')),
        'SEM-BACKUP-006',
      ),
      ('too large', Uint8List(10 * 1024 * 1024 + 1), 'SEM-BACKUP-001'),
    ]) {
      test('$name is refused with $code', () async {
        await expectLater(
          decode(bytes),
          throwsA(isA<Failure>().having((f) => f.code, 'code', code)),
        );
      });
    }

    test('a file gone since the pick, a folder or an unreadable file: 015, '
        'no path', () async {
      final locked = File('${dir.path}/locked')..writeAsStringSync('{}');
      Process.runSync('chmod', ['000', locked.path]);
      for (final path in ['${dir.path}/gone', dir.path, locked.path]) {
        await expectLater(
          decodeBackupInIsolate(path),
          throwsA(isA<BackupOpenFailure>()),
          reason: path,
        );
      }
    });
  });
}

class _Corrupt extends QueryInterceptor {
  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) => throw SqliteException(extendedResultCode: 11, message: 'malformed');
}
