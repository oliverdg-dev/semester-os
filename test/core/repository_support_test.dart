import 'dart:io';

import 'package:drift/drift.dart' show DriftWrappedException;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/repository_support.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/subjects/data/subject_repository.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/tasks/data/task_repository.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../fixtures/seed_semester.dart';
import '../support/builders.dart';
import '../support/read_scan.dart';
import '../support/repo_harness.dart';

void main() {
  group('runWrite maps database errors to coded failures', () {
    test(
      'a CHECK violation becomes SEM-DB-003 and rolls the transaction back',
      () async {
        final h = RepoHarness();
        await expectLater(
          runWrite(h.db, () async {
            // A valid row first: it must not survive the failed transaction.
            await h.db.customStatement(
              'INSERT INTO subjects (id, name, color_index, created_at, updated_at) '
              "VALUES ('ok', 'Fine', 0, 1, 1)",
            );
            await h.db.customStatement(
              'INSERT INTO subjects (id, name, color_index, created_at, updated_at) '
              "VALUES ('bad', 'Bad color', 10, 1, 1)",
            );
          }),
          throwsA(
            isA<DatabaseWriteFailure>().having(
              (f) => f.code,
              'code',
              'SEM-DB-003',
            ),
          ),
        );
        expect(await liveCount(h.db, 'subjects'), 0);
      },
    );

    test('a foreign key violation becomes SEM-DB-003', () async {
      final h = RepoHarness();
      await expectLater(
        runWrite(h.db, () async {
          await h.db.customStatement(
            'INSERT INTO tasks (id, subject_id, title, type, deadline_date, '
            'deadline_minute, estimated_minutes, created_at, updated_at) '
            "VALUES ('t', 'no-such-subject', 'x', 'exam', '2026-10-20', 1, 60, 1, 1)",
          );
        }),
        throwsA(isA<DatabaseWriteFailure>()),
      );
    });

    test('a repository whose id collides fails with SEM-DB-003, the first row '
        'is untouched', () async {
      final h = RepoHarness();
      final subjects = SubjectRepository(
        h.db,
        clock: h.clock,
        ids: () => 'same-id',
      );
      await subjects.create(const SubjectInput(name: 'First', colorIndex: 0));
      await expectLater(
        subjects.create(const SubjectInput(name: 'Second', colorIndex: 1)),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect((await subjects.find('same-id'))!.name, 'First');

      final tasks = TaskRepository(h.db, clock: h.clock, ids: () => 'task-id');
      await tasks.create(taskInput('one'));
      await expectLater(
        tasks.create(taskInput('two')),
        throwsA(isA<DatabaseWriteFailure>()),
      );
    });

    test(
      'a Failure thrown inside passes through unchanged and rolls back',
      () async {
        final h = RepoHarness();
        await expectLater(
          runWrite(h.db, () async {
            await h.db.customStatement(
              'INSERT INTO subjects (id, name, color_index, created_at, updated_at) '
              "VALUES ('x', 'X', 0, 1, 1)",
            );
            throw const NotFoundFailure();
          }),
          throwsA(isA<NotFoundFailure>()),
        );
        expect(await liveCount(h.db, 'subjects'), 0);
      },
    );

    test('a programming error is not disguised as a write failure', () async {
      final h = RepoHarness();
      await expectLater(
        runWrite(h.db, () async => throw StateError('bug')),
        throwsStateError,
      );
    });

    test('writeFailureFor: constraint -> failure, corruption -> untouched', () {
      final constraint = SqliteException(
        extendedResultCode: 1555,
        message: 'UNIQUE constraint failed',
      );
      expect(writeFailureFor(constraint), isA<DatabaseWriteFailure>());
      expect(
        writeFailureFor(DriftWrappedException(message: 'm', cause: constraint)),
        isA<DatabaseWriteFailure>(),
        reason: 'Drift wraps statement errors',
      );
      // SQLITE_CORRUPT (11) and SQLITE_NOTADB (26) go to the recovery screen
      // through the error log, never to "Couldn't save".
      expect(
        writeFailureFor(
          SqliteException(extendedResultCode: 11, message: 'malformed'),
        ),
        isNull,
      );
      expect(
        writeFailureFor(
          SqliteException(extendedResultCode: 26, message: 'not a database'),
        ),
        isNull,
      );
      expect(writeFailureFor(StateError('bug')), isNull);
      expect(writeFailureFor(const NotFoundFailure()), isA<NotFoundFailure>());
    });
  });

  group('base query', () {
    test('selectLive never returns a deleted row, in any table', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      expect((await h.db.selectLive(h.db.subjects).get()), hasLength(4));
      expect((await h.db.selectLive(h.db.tasks).get()), hasLength(12));
      expect((await h.db.selectLive(h.db.milestones).get()), hasLength(4));
      expect((await h.db.selectLive(h.db.studySessions).get()), hasLength(7));
      expect(
        (await h.db.selectLive(h.db.tasks).get()).map((t) => t.id),
        isNot(contains(SeedSemester.oldLabReport)),
      );
    });

    test('every read statement in features/*/data hides deleted rows', () {
      final files = Directory('lib/features')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.contains('/data/') && f.path.endsWith('.dart'))
          .where((f) => !f.path.endsWith('.g.dart'));
      expect(files, isNotEmpty);
      for (final f in files) {
        expect(
          unfilteredReads(f.readAsStringSync()),
          isEmpty,
          reason: '${f.path} has a read that can return deleted rows',
        );
      }
    });

    test('the per-statement scan catches a planted bare select', () {
      // Two reads and plenty of mentions of deletedAt elsewhere: counting
      // mentions would pass this file, a per-statement scan must not.
      const planted = '''
class Repo {
  // deletedAt deletedAt deletedAt deleted_at
  Future<List<TaskRow>> all() => _db.select(_db.tasks).get();
  Future<List<TaskRow>> live() =>
      (_db.selectLive(_db.tasks)..where((t) => t.id.equals('x'))).get();
}
''';
      final found = unfilteredReads(planted);
      expect(found, hasLength(1));
      expect(found.single, contains('select(_db.tasks)'));
    });

    test(
      'a comment that mentions deleted_at is not a filter; the marker is',
      () {
        const commented = '''
class Repo {
  Future<int> n() => _db
      .customSelect(
        // deleted_at deletedAt selectLive: only words
        'SELECT COUNT(*) FROM tasks',
      )
      .getSingle();
}
''';
        expect(unfilteredReads(commented), hasLength(1));
        expect(
          unfilteredReads(
            commented.replaceFirst('deleted_at deletedAt', allowDeletedMarker),
          ),
          isEmpty,
          reason: 'an explicit marker lets a read see deleted rows',
        );
      },
    );

    test('the scan catches each way of reading without the filter', () {
      for (final bare in [
        'x = _db.select(_db.subjects).get();',
        'x = (_db.select(_db.milestones)..where((m) => m.id.equals(i))).get();',
        'x = _db.selectOnly(_db.studySessions)..addColumns([c]);',
        "x = _db.customSelect('SELECT * FROM tasks WHERE id = 1').get();",
        "x = _db.customSelect('SELECT * FROM study_sessions').get();",
        "x = _db.customSelect('SELECT * FROM availability_exceptions').get();",
        'x = select(availability).get();',
      ]) {
        expect(unfilteredReads(bare), hasLength(1), reason: bare);
      }
    });

    test('the scan accepts filtered reads and reads of the settings row', () {
      for (final fine in [
        'x = _db.selectLive(_db.tasks).get();',
        'x = (_db.selectOnly(s)..where(s.deletedAt.isNull())).get();',
        "x = _db.customSelect('SELECT * FROM tasks WHERE deleted_at IS NULL');",
        'x = (_db.select(_db.settings)..where((s) => s.id.equals(1))).get();',
        "x = _db.customSelect('SELECT * FROM settings').get();",
        "x = _db.customSelect('SELECT value FROM data_version').get();",
      ]) {
        expect(unfilteredReads(fine), isEmpty, reason: fine);
      }
    });
  });

  group('helpers', () {
    test('newId is a version 4 UUID and unique', () {
      final ids = {for (var i = 0; i < 50; i++) newId()};
      expect(ids, hasLength(50));
      for (final id in ids) {
        expect(
          id,
          matches(
            RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
            ),
          ),
        );
      }
    });

    test('instants round-trip as UTC epoch milliseconds', () {
      final local = DateTime(2026, 10, 12, 9);
      final ms = toEpochMs(local);
      expect(ms, local.toUtc().millisecondsSinceEpoch);
      expect(fromEpochMs(ms), local.toUtc());
      expect(fromEpochMs(ms).isUtc, isTrue);
    });

    test('idChunks splits without losing or repeating ids', () {
      final ids = [for (var i = 0; i < 1203; i++) '$i'];
      final chunks = idChunks(ids).toList();
      expect(chunks.map((c) => c.length), [500, 500, 203]);
      expect(chunks.expand((c) => c).toList(), ids);
      expect(idChunks([]), isEmpty);
    });
  });
}
