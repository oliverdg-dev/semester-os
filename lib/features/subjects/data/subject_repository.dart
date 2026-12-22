import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/database/soft_delete.dart';
import '../../../core/domain/undo_token.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_time.dart';
import '../../planner/data/attention_store.dart';
import '../domain/subject.dart';

/// Reads and writes subjects (ARCHITECTURE §3). Every read hides soft-deleted
/// rows; every write runs in one transaction and fails with a coded
/// [Failure].
class SubjectRepository {
  SubjectRepository(this._db, {required this._clock, IdGenerator? ids})
    : _ids = ids ?? newId;

  final AppDatabase _db;
  final Clock _clock;
  final IdGenerator _ids;

  /// Subjects with their task counts and next deadline, by name. Emits again
  /// whenever subjects or tasks change.
  Stream<List<SubjectSummary>> watchSummaries() =>
      _summaryQuery().watch().map((rows) => rows.map(_summaryFrom).toList());

  Future<List<SubjectSummary>> summaries() async =>
      (await _summaryQuery().get()).map(_summaryFrom).toList();

  Selectable<QueryRow> _summaryQuery() {
    // The task filters repeat on purpose: counts and the next deadline must
    // never see a deleted task (deleted_at IS NULL) and the next deadline
    // ignores completed ones.
    const live = 't.subject_id = s.id AND t.deleted_at IS NULL';
    const open = "$live AND t.status <> 'completed'";
    return _db.customSelect(
      'SELECT s.id, s.name, s.course_code, s.color_index, s.created_at, '
      's.updated_at, '
      '(SELECT COUNT(*) FROM tasks t WHERE $live) AS task_count, '
      '(SELECT COUNT(*) FROM tasks t WHERE $open) AS open_count, '
      '(SELECT t.deadline_date FROM tasks t WHERE $open '
      'ORDER BY t.deadline_date, t.deadline_minute LIMIT 1) AS next_date, '
      '(SELECT t.deadline_minute FROM tasks t WHERE $open '
      'ORDER BY t.deadline_date, t.deadline_minute LIMIT 1) AS next_minute '
      'FROM subjects s WHERE s.deleted_at IS NULL '
      'ORDER BY lower(s.name), s.created_at, s.id',
      readsFrom: {_db.subjects, _db.tasks},
    );
  }

  SubjectSummary _summaryFrom(QueryRow r) {
    final nextDate = r.read<String?>('next_date');
    return SubjectSummary(
      subject: Subject(
        id: r.read<String>('id'),
        name: r.read<String>('name'),
        courseCode: r.read<String?>('course_code'),
        colorIndex: r.read<int>('color_index'),
        createdAt: fromEpochMs(r.read<int>('created_at')),
        updatedAt: fromEpochMs(r.read<int>('updated_at')),
      ),
      taskCount: r.read<int>('task_count'),
      openTaskCount: r.read<int>('open_count'),
      nextDeadline: nextDate == null
          ? null
          : CivilDateTime(
              CivilDate.parse(nextDate),
              r.read<int>('next_minute'),
            ),
    );
  }

  /// The live subject with [id], or null.
  Future<Subject?> find(String id) async {
    final row = await (_db.selectLive(
      _db.subjects,
    )..where((s) => s.id.equals(id))).getSingleOrNull();
    return row == null ? null : subjectFromRow(row);
  }

  /// Number of live tasks of the subject, completed ones included. Zero means
  /// deleting it needs no choice about its tasks.
  Future<int> taskCount(String id) async {
    final count = _db.tasks.id.count();
    final query = _db.selectOnly(_db.tasks)
      ..addColumns([count])
      ..where(_db.tasks.subjectId.equals(id) & _db.tasks.deletedAt.isNull());
    return (await query.map((r) => r.read(count)!).getSingle());
  }

  Future<Subject> create(SubjectInput input) async {
    _requireValid(input);
    return runWrite(_db, () async {
      final now = nowMs(_clock);
      final row = SubjectsCompanion.insert(
        id: _ids(),
        name: input.cleanName,
        courseCode: Value(input.cleanCourseCode),
        colorIndex: input.colorIndex,
        createdAt: now,
        updatedAt: now,
      );
      return subjectFromRow(await _db.into(_db.subjects).insertReturning(row));
    });
  }

  Future<Subject> update(String id, SubjectInput input) async {
    _requireValid(input);
    return runWrite(_db, () async {
      final changed =
          await (_db.update(_db.subjects)
                ..where((s) => s.id.equals(id) & s.deletedAt.isNull()))
              .writeReturning(
                SubjectsCompanion(
                  name: Value(input.cleanName),
                  courseCode: Value(input.cleanCourseCode),
                  colorIndex: Value(input.colorIndex),
                  updatedAt: Value(nowMs(_clock)),
                ),
              );
      if (changed.isEmpty) throw const NotFoundFailure();
      return subjectFromRow(changed.single);
    });
  }

  /// Soft-deletes the subject. [tasks] says what happens to its tasks
  /// (ignored when it has none): [SubjectTasksFate.keep] unlinks them,
  /// [SubjectTasksFate.deleteToo] deletes them with their milestones and
  /// sessions (refused while one has a live session). The returned token
  /// restores exactly what this call changed.
  Future<UndoToken> delete(
    String id, {
    SubjectTasksFate tasks = SubjectTasksFate.keep,
  }) async {
    final deleted = await _writeTasks(() async {
      final now = nowMs(_clock);
      final subject = await (_db.selectLive(
        _db.subjects,
      )..where((s) => s.id.equals(id))).getSingleOrNull();
      if (subject == null) throw const NotFoundFailure();

      final taskIds = await (_db.selectLive(
        _db.tasks,
      )..where((t) => t.subjectId.equals(id))).map((t) => t.id).get();

      var removed = const DeletedRows();
      if (tasks == SubjectTasksFate.deleteToo) {
        removed = await softDeleteTasks(_db, taskIds, now);
      } else if (taskIds.isNotEmpty) {
        for (final chunk in idChunks(taskIds)) {
          await (_db.update(_db.tasks)..where((t) => t.id.isIn(chunk))).write(
            TasksCompanion(subjectId: const Value(null), updatedAt: Value(now)),
          );
        }
      }
      await (_db.update(_db.subjects)..where((s) => s.id.equals(id))).write(
        SubjectsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      return (
        rows: DeletedRows(
          subjectIds: [id],
          taskIds: removed.taskIds,
          milestoneIds: removed.milestoneIds,
          sessionIds: removed.sessionIds,
        ),
        unlinked: tasks == SubjectTasksFate.keep ? taskIds : const <String>[],
      );
    });

    return UndoToken('Subject deleted', () async {
      await _writeTasks(() async {
        final now = nowMs(_clock);
        await restoreRows(_db, deleted.rows, now);
        for (final chunk in idChunks(deleted.unlinked)) {
          await (_db.update(
            _db.tasks,
          )..where((t) => t.id.isIn(chunk) & t.subjectId.isNull())).write(
            TasksCompanion(subjectId: Value(id), updatedAt: Value(now)),
          );
        }
      });
    });
  }

  /// A write that can change tasks, with its plan-attention reasons in the
  /// same transaction.
  Future<T> _writeTasks<T>(Future<T> Function() body) =>
      runWrite(_db, () => recordingTaskChanges(_db, body));

  void _requireValid(SubjectInput input) {
    final issues = input.validate();
    if (issues.isNotEmpty) throw InvalidInputFailure(issues);
  }
}

/// Maps a stored row to the domain entity.
Subject subjectFromRow(SubjectRow row) => Subject(
  id: row.id,
  name: row.name,
  courseCode: row.courseCode,
  colorIndex: row.colorIndex,
  createdAt: fromEpochMs(row.createdAt),
  updatedAt: fromEpochMs(row.updatedAt),
);
