import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../../core/database/migration_v2_test.dart' show seedV1, writeV1;
import '../../fixtures/seed_semester.dart';
import '../../support/plan_harness.dart';

/// The JSON key of each table in the file.
const _keys = {
  'subjects': 'subjects',
  'tasks': 'tasks',
  'milestones': 'milestones',
  'availability': 'availability',
  'availability_exceptions': 'availabilityExceptions',
  'study_sessions': 'studySessions',
  'settings': 'settings',
  'estimate_calibration': 'estimateCalibration',
};

/// Tables and columns the file leaves out on purpose (ARCHITECTURE §11).
const _excludedTables = {'data_version', 'attention_reasons'};
const _excludedColumns = {
  'deleted_at',
  'segment_started_at',
  'settings.id',
  'settings.last_successful_export_at',
  'settings.backup_nudge_dismissed_at',
};

String _camel(String column) =>
    column.replaceAllMapped(RegExp('_([a-z])'), (m) => m[1]!.toUpperCase());

/// One row in every table with every column set and no value at its default.
Future<void> _fillEveryColumn(AppDatabase db) async {
  const title = 'Ünïcode 课程 \u{1F4DA}\nsecond "line" \\ done';
  await db
      .into(db.subjects)
      .insert(
        SubjectsCompanion.insert(
          id: 's',
          name: title,
          courseCode: const Value('CS "1"'),
          colorIndex: 7,
          createdAt: 11,
          updatedAt: 12,
        ),
      );
  await db.customStatement(
    'INSERT INTO tasks (id, subject_id, title, description, type, '
    'deadline_date, deadline_minute, estimated_minutes, priority, '
    'grade_weight_pct, status, completed_at, created_at, updated_at) VALUES '
    "('t', 's', ?, ?, 'exam', '2027-03-14', 150, 90, 'high', 40, "
    "'completed', 13, 14, 15)",
    [title, title],
  );
  await db.customStatement(
    'INSERT INTO milestones (id, task_id, title, is_completed, sort_order, '
    "created_at, updated_at) VALUES ('m', 't', ?, 1, 3, 16, 17)",
    [title],
  );
  await db.customStatement(
    'INSERT INTO availability (id, day_of_week, start_minute, end_minute, '
    "is_enabled, created_at, updated_at) VALUES ('w', 3, 60, 1440, 0, 18, 19)",
  );
  await db.customStatement(
    'INSERT INTO availability_exceptions (id, date, start_minute, '
    'end_minute, note, created_at, updated_at) VALUES '
    "('b', '2028-02-29', 61, 62, ?, 20, 21)",
    [title],
  );
  await db.customStatement(
    'INSERT INTO study_sessions (id, task_id, planned_start, planned_end, '
    'status, is_pinned, is_ad_hoc, started_at, ended_at, '
    'accumulated_seconds, actual_minutes, reasons, created_at, updated_at) '
    "VALUES ('x', 't', 100, 200, 'completed', 1, 1, 101, 201, 99, 2, "
    "'{\"r\":[]}', 22, 23)",
  );
  await db.customStatement(
    'UPDATE settings SET preferred_session_minutes = 25, break_minutes = 5, '
    "daily_limit_minutes = 120, theme_mode = 'dark', "
    'notifications_enabled = 1, show_task_names_in_notifications = 0, '
    'week_start_day = 7, default_estimate_assignment = 15, '
    'default_estimate_project = 16, default_estimate_quiz = 17, '
    'default_estimate_exam = 18, default_estimate_reading = 19, '
    'default_estimate_other = 20, significant_diff_pct = 50, '
    'significant_diff_minutes = 60, exam_revision_days = 3, '
    'last_successful_export_at = 24, backup_nudge_dismissed_at = 25, '
    'onboarding_completed_at = -26, updated_at = 27',
  );
  await db.customStatement(
    "INSERT INTO estimate_calibration VALUES ('quiz', 28, 29)",
  );
}

/// Notes whether each query ran inside a transaction; can act as a damaged
/// file.
class _Spy extends QueryInterceptor {
  int begun = 0;
  bool broken = false;
  final selects = <bool>[];

  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    begun++;
    return super.beginTransaction(parent);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (broken) {
      throw SqliteException(extendedResultCode: 11, message: 'malformed');
    }
    selects.add(executor is TransactionExecutor);
    return super.runSelect(executor, statement, args);
  }
}

BackupRepository _backup(PlanHarness h) =>
    BackupRepository(h.db, clock: h.clock);

Future<Map<String, dynamic>> _exported(PlanHarness h) async =>
    jsonDecode(utf8.decode(await _backup(h).export())) as Map<String, dynamic>;

Future<void> _roundTrips(PlanHarness h) async {
  final read = await _backup(h).read();
  expect(decodeBackup(await _backup(h).export()), read);
}

void main() {
  group('round trip', () {
    test('an empty install', () async {
      final h = PlanHarness();
      final d = await _backup(h).read();
      expect(d.subjects, isEmpty);
      expect(d.sessions, isEmpty);
      expect(d.exportedAt, h.now.millisecondsSinceEpoch);
      expect(d.settings, defaultBackupSettings(d.settings.updatedAt));
      await _roundTrips(h);
    });

    test('the seed semester, without its deleted rows', () async {
      final h = PlanHarness();
      await SeedSemester.load(h.db);
      final d = await _backup(h).read();
      expect(d.subjects, hasLength(SeedFacts.subjects));
      expect(d.tasks, hasLength(SeedFacts.liveTasks));
      expect(d.milestones, hasLength(SeedFacts.liveMilestones));
      expect(d.sessions, hasLength(SeedFacts.liveSessions));
      expect(
        d.tasks.map((t) => t.id),
        isNot(contains(SeedSemester.oldLabReport)),
      );
      await _roundTrips(h);
    });

    test('rows with every optional field unset', () async {
      final h = PlanHarness();
      final task = await h.addTask('bare');
      await h.subjects.create(const SubjectInput(name: 'x', colorIndex: 0));
      await h.addSession(task.id, '2026-10-14', 9, 0);
      await h.addDailyWindow(540, 600);
      await _roundTrips(h);
    });

    test('the same data gives the same bytes', () async {
      final h = PlanHarness();
      await SeedSemester.load(h.db);
      expect(await _backup(h).export(), await _backup(h).export());
    });
  });

  test('every column of every table is in the file or excluded here', () async {
    final h = PlanHarness();
    await _fillEveryColumn(h.db);
    final json = await _exported(h);
    // planAnsweredAt is the one thing taken from attention_reasons.
    expect(json.keys, {
      'schemaVersion',
      'exportedAt',
      'planAnsweredAt',
      ..._keys.values,
    });
    for (final table in h.db.allTables) {
      final name = table.actualTableName;
      if (_excludedTables.contains(name)) continue;
      expect(_keys, contains(name), reason: 'a new table: back it up');
      final row =
          (await h.db.customSelect('SELECT * FROM $name').getSingle()).data;
      final written = json[_keys[name]] is List
          ? (json[_keys[name]] as List).single as Map<String, dynamic>
          : json[_keys[name]] as Map<String, dynamic>;
      final wanted = {
        for (final column in table.$columns)
          if (!_excludedColumns.contains(column.name) &&
              !_excludedColumns.contains('$name.${column.name}'))
            _camel(column.name): row[column.name],
      };
      expect(written.keys, unorderedEquals(wanted.keys), reason: name);
      for (final MapEntry(:key, :value) in wanted.entries) {
        expect(value, isNotNull, reason: 'set $name.$key in _fillEveryColumn');
        final got = written[key];
        expect(got is bool ? (got ? 1 : 0) : got, value, reason: '$name.$key');
      }
    }
    // Every field also survives being read back.
    final read = await _backup(h).read();
    expect(decodeBackup(await _backup(h).export()), read);
  });

  test(
    'only the answered mark of attention_reasons reaches the file',
    () async {
      final h = PlanHarness();
      await _fillEveryColumn(h.db);
      await h.db.customStatement(
        "INSERT INTO attention_reasons VALUES ('answeredAt', '123'), "
        "('sessionMissed', 'MISSED'), ('weeklyReviewHidden', '2026-10-12')",
      );
      expect((await _backup(h).read()).planAnsweredAt, 123);
      final text = utf8.decode(await _backup(h).export());
      for (final word in [
        'lastSuccessfulExportAt',
        'backupNudgeDismissedAt',
        'attention',
        'MISSED',
        'weeklyReview',
        '2026-10-12',
        'dataVersion',
        'deletedAt',
      ]) {
        expect(text, isNot(contains(word)), reason: word);
      }
    },
  );

  test(
    'a subject deleted with "keep tasks" leaves tasks without one',
    () async {
      final h = PlanHarness();
      final subject = await h.subjects.create(
        const SubjectInput(name: 'Bio', colorIndex: 1),
      );
      await h.addTask('kept', subjectId: subject.id);
      await h.subjects.delete(subject.id);
      final d = await _backup(h).read();
      expect(d.subjects, isEmpty);
      expect(d.tasks.single.subjectId, isNull);
      await _roundTrips(h);
    },
  );

  test('a live row under a deleted parent leaves no dangling link', () async {
    final h = PlanHarness();
    await _fillEveryColumn(h.db);
    // Only the parents, behind the repositories' back.
    await h.db.customStatement('UPDATE subjects SET deleted_at = 1');
    var d = await _backup(h).read();
    expect(d.tasks.single.subjectId, isNull);
    await _roundTrips(h);
    await h.db.customStatement('UPDATE tasks SET deleted_at = 1');
    d = await _backup(h).read();
    expect(d.tasks, isEmpty);
    expect(d.milestones, isEmpty);
    expect(d.sessions, isEmpty);
    await _roundTrips(h);
  });

  group('live sessions', () {
    Future<(PlanHarness, String)> started() async {
      final h = PlanHarness();
      final task = await h.addTask('read');
      final session = await h.addSession(task.id, '2026-10-13', 7, 0);
      await h.sessions.start(session.id);
      return (h, session.id);
    }

    test('a running one is written paused with the time studied', () async {
      final (h, id) = await started();
      h.advance(const Duration(minutes: 3));
      await h.sessions.pause(id);
      await h.sessions.resume(id);
      h.advance(const Duration(seconds: 90));
      final s = (await _backup(h).read()).sessions.single;
      expect(s.status, SessionStatus.paused);
      expect(s.accumulatedSeconds, 270);
      // Export reads: the session is still running on the device.
      expect((await h.sessions.live())!.status, SessionStatus.active);
      await _roundTrips(h);
    });

    test('a clock set back never writes negative time', () async {
      final (h, _) = await started();
      h.advance(const Duration(hours: -2));
      expect((await _backup(h).read()).sessions.single.accumulatedSeconds, 0);
      await _roundTrips(h);
    });

    test('a paused one and a parked one stay as stored', () async {
      final (h, id) = await started();
      h.advance(const Duration(minutes: 10));
      await h.sessions.pause(id);
      h.advance(const Duration(hours: 1));
      var s = (await _backup(h).read()).sessions.single;
      expect((s.status, s.accumulatedSeconds), (SessionStatus.paused, 600));
      await h.db.customStatement(
        "UPDATE study_sessions SET status = 'planned', is_pinned = 1",
      );
      s = (await _backup(h).read()).sessions.single;
      expect((s.status, s.accumulatedSeconds), (SessionStatus.planned, 600));
      await _roundTrips(h);
    });

    test('a segment across a New York clock change counts real time', () async {
      // 2027-03-14 01:30 local is 06:30Z; one hour later the clock reads 03:30.
      final h = PlanHarness(now: '2027-03-14 06:30');
      final task = await h.addTask('night', date: '2027-03-14', minute: 150);
      final session = await h.addSession(task.id, '2027-03-15', 9, 0);
      await h.sessions.start(session.id);
      h.advance(const Duration(hours: 1));
      final d = await _backup(h).read();
      expect(d.sessions.single.accumulatedSeconds, 3600);
      // 02:30 does not exist that day; the stored wall time is not moved.
      expect(d.tasks.single.deadlineMinute, 150);
      expect(d.tasks.single.deadlineDate, '2027-03-14');
    });
  });

  test('every table is read inside one transaction', () async {
    final spy = _Spy();
    final db = AppDatabase(NativeDatabase.memory().interceptWith(spy));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    spy
      ..selects.clear()
      ..begun = 0;
    await BackupRepository(db, clock: Clock.fixed(DateTime.utc(2026))).export();
    expect(spy.begun, 1);
    // Eight tables and the answered mark.
    expect(spy.selects, hasLength(9));
    expect(spy.selects, everyElement(isTrue));
  });

  test('every list is in ascending id order', () async {
    final h = PlanHarness();
    for (final id in ['b', 'a', 'c']) {
      await h.db.customStatement(
        "INSERT INTO subjects VALUES ('$id', 1, 1, NULL, 'n', NULL, 1)",
      );
      await h.db.customStatement(
        'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
        "estimated_minutes, created_at, updated_at) VALUES ('t$id', 'n', "
        "'exam', '2026-10-20', 1, 60, 1, 1)",
      );
      await h.db.customStatement(
        'INSERT INTO milestones (id, task_id, title, sort_order, created_at, '
        "updated_at) VALUES ('m$id', 't$id', 'n', 0, 1, 1)",
      );
      await h.db.customStatement(
        'INSERT INTO study_sessions (id, task_id, planned_start, planned_end, '
        "created_at, updated_at) VALUES ('s$id', 't$id', 1, 2, 1, 1)",
      );
      await h.db.customStatement(
        'INSERT INTO availability_exceptions (id, date, start_minute, '
        "end_minute, created_at, updated_at) VALUES ('e$id', '2026-10-15', "
        '1, 2, 1, 1)',
      );
    }
    for (final (i, id) in ['b', 'a', 'c'].indexed) {
      await h.db.customStatement(
        'INSERT INTO availability (id, day_of_week, start_minute, end_minute, '
        "created_at, updated_at) VALUES ('w$id', ${i + 1}, 60, 120, 1, 1)",
      );
      await h.db.customStatement(
        'INSERT INTO estimate_calibration VALUES '
        "('${['quiz', 'exam', 'other'][i]}', 1, 1)",
      );
    }
    final d = await _backup(h).read();
    expect(d.subjects.map((r) => r.id), ['a', 'b', 'c']);
    expect(d.tasks.map((r) => r.id), ['ta', 'tb', 'tc']);
    expect(d.milestones.map((r) => r.id), ['ma', 'mb', 'mc']);
    expect(d.sessions.map((r) => r.id), ['sa', 'sb', 'sc']);
    expect(d.busyTimes.map((r) => r.id), ['ea', 'eb', 'ec']);
    expect(d.windows.map((r) => r.id), ['wa', 'wb', 'wc']);
    expect(d.calibration.map((r) => r.taskType.name), [
      'exam',
      'other',
      'quiz',
    ]);
  });

  test('a database upgraded from version 1 exports', () async {
    final dir = Directory.systemTemp.createTempSync('semesteros_backup_v1');
    addTearDown(() => dir.deleteSync(recursive: true));
    final files = DbFiles(dir);
    await writeV1(files.dbPath);
    await seedV1(files.dbPath);
    final db = (await openDatabaseSafely(files, ErrorLog())).db!;
    addTearDown(db.close);
    final backup = BackupRepository(db, clock: Clock.fixed(DateTime.utc(2027)));
    final d = decodeBackup(await backup.export());
    expect(d, await backup.read());
    expect(d.sessions, hasLength(SeedFacts.liveSessions));
    expect(d.busyTimes, hasLength(1));
  });

  group('a database error during export', () {
    test('becomes SEM-BACKUP-020', () async {
      final h = PlanHarness();
      await h.db.customStatement('DROP TABLE milestones');
      await expectLater(
        _backup(h).export(),
        throwsA(isA<BackupExportFailure>()),
      );
    });

    test('that means a damaged file passes through', () async {
      final spy = _Spy();
      final db = AppDatabase(NativeDatabase.memory().interceptWith(spy));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();
      spy.broken = true;
      await expectLater(
        BackupRepository(db, clock: Clock.fixed(DateTime.utc(2026))).export(),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  test('a write during export lands wholly before or after it', () async {
    final h = PlanHarness();
    await SeedSemester.load(h.db);
    final before = await _backup(h).read();
    final reading = _backup(h).read();
    // Asked for at once: its statements would fall between the export's.
    final writing = h.db.transaction(() async {
      await h.db.customStatement(
        "INSERT INTO subjects VALUES ('new', 1, 1, NULL, 'New', NULL, 1)",
      );
      await h.db.customStatement('DELETE FROM milestones');
      await h.db.customStatement('UPDATE study_sessions SET deleted_at = 1');
    });
    final during = await reading;
    await writing;
    final after = await _backup(h).read();
    expect(after, isNot(before));
    expect(during, anyOf(before, after));
  });

  group('export refuses what it could not restore: SEM-BACKUP-020', () {
    test('overlapping study times', () async {
      final h = PlanHarness();
      await h.db.customStatement(
        'INSERT INTO availability (id, day_of_week, start_minute, end_minute, '
        "created_at, updated_at) VALUES ('a', 1, 60, 120, 1, 1), "
        "('b', 1, 90, 150, 1, 1)",
      );
      await expectLater(
        _backup(h).export(),
        throwsA(
          isA<BackupExportFailure>().having(
            (f) => f.code,
            'code',
            'SEM-BACKUP-020',
          ),
        ),
      );
    });

    test('more than 10 MB', () async {
      final h = PlanHarness();
      await h.db.customStatement(
        'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n '
        'WHERE i < 2200) INSERT INTO tasks (id, title, description, type, '
        'deadline_date, deadline_minute, estimated_minutes, created_at, '
        "updated_at) SELECT 'id' || i, 'SECRET', printf('%.5000c', 'a'), "
        "'other', '2026-10-20', 1, 60, 1, 1 FROM n",
      );
      Object? thrown;
      try {
        await _backup(h).export();
      } on Failure catch (f) {
        thrown = f;
      }
      expect(thrown, isA<BackupExportFailure>());
      expect('$thrown', isNot(contains('SECRET')));
    });
  });
}
