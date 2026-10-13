import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/database/soft_delete.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/domain/undo_token.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_time.dart';
import '../../subjects/data/subject_repository.dart';
import '../domain/task.dart';

/// Reads and writes tasks (ARCHITECTURE §3). Every read hides soft-deleted
/// rows; every write runs in one transaction and fails with a coded
/// [Failure].
class TaskRepository {
  TaskRepository(this._db, {required this._clock, IdGenerator? ids})
    : _ids = ids ?? newId;

  final AppDatabase _db;
  final Clock _clock;
  final IdGenerator _ids;

  /// Open tasks by deadline, then completed ones; each with its live subject.
  /// Emits again whenever tasks or subjects change.
  Stream<List<TaskListItem>> watchAll() => _listQuery().watch().map(_items);

  Future<List<TaskListItem>> listAll() async =>
      _items(await _listQuery().get());

  JoinedSelectStatement<HasResultSet, dynamic> _listQuery() {
    final t = _db.tasks;
    final s = _db.subjects;
    return _db.selectLive(t).join([
      leftOuterJoin(s, s.id.equalsExp(t.subjectId) & s.deletedAt.isNull()),
    ])..orderBy([
      OrderingTerm.asc(t.status.equalsValue(TaskStatus.completed)),
      OrderingTerm.asc(t.deadlineDate),
      OrderingTerm.asc(t.deadlineMinute),
      OrderingTerm.asc(t.title),
      OrderingTerm.asc(t.id),
    ]);
  }

  List<TaskListItem> _items(List<TypedResult> rows) => [
    for (final r in rows)
      TaskListItem(
        task: taskFromRow(r.readTable(_db.tasks)),
        subject: switch (r.readTableOrNull(_db.subjects)) {
          final row? => subjectFromRow(row),
          null => null,
        },
      ),
  ];

  /// The live task with [id], or null.
  Future<Task?> find(String id) async {
    final row = await (_db.selectLive(
      _db.tasks,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : taskFromRow(row);
  }

  Future<Task> create(TaskInput input) async {
    _requireValid(input);
    return runWrite(_db, () async {
      await _requireSubject(input.subjectId);
      final now = nowMs(_clock);
      final row = await _db
          .into(_db.tasks)
          .insertReturning(
            TasksCompanion.insert(
              id: _ids(),
              subjectId: Value(input.subjectId),
              title: input.cleanTitle,
              description: Value(input.cleanDescription),
              type: input.type,
              deadlineDate: input.deadline.date.toIso(),
              deadlineMinute: input.deadline.minuteOfDay,
              estimatedMinutes: input.estimatedMinutes,
              priority: Value(input.priority),
              gradeWeightPct: Value(input.gradeWeightPct),
              createdAt: now,
              updatedAt: now,
            ),
          );
      return taskFromRow(row);
    });
  }

  /// Replaces the editable fields. Status and completion are untouched: use
  /// [complete] and [reopen] for those.
  Future<Task> update(String id, TaskInput input) async {
    _requireValid(input);
    return runWrite(_db, () async {
      await _requireSubject(input.subjectId);
      final changed =
          await (_db.update(_db.tasks)
                ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
              .writeReturning(
                TasksCompanion(
                  subjectId: Value(input.subjectId),
                  title: Value(input.cleanTitle),
                  description: Value(input.cleanDescription),
                  type: Value(input.type),
                  deadlineDate: Value(input.deadline.date.toIso()),
                  deadlineMinute: Value(input.deadline.minuteOfDay),
                  estimatedMinutes: Value(input.estimatedMinutes),
                  priority: Value(input.priority),
                  gradeWeightPct: Value(input.gradeWeightPct),
                  updatedAt: Value(nowMs(_clock)),
                ),
              );
      if (changed.isEmpty) throw const NotFoundFailure();
      return taskFromRow(changed.single);
    });
  }

  /// Marks the task completed and records when. Completing a completed task
  /// changes nothing (the first `completedAt` is kept).
  Future<Task> complete(String id) => runWrite(_db, () async {
    final row = await _liveRow(id);
    if (row.status == TaskStatus.completed) return taskFromRow(row);
    final now = nowMs(_clock);
    final changed = await (_db.update(_db.tasks)..where((t) => t.id.equals(id)))
        .writeReturning(
          TasksCompanion(
            status: const Value(TaskStatus.completed),
            completedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    return taskFromRow(changed.single);
  });

  /// Returns a completed task to Incomplete and clears `completedAt`
  /// (UX_FLOWS §4). Reopening a task that is not completed changes nothing.
  Future<Task> reopen(String id) => runWrite(_db, () async {
    final row = await _liveRow(id);
    if (row.status != TaskStatus.completed) return taskFromRow(row);
    final changed = await (_db.update(_db.tasks)..where((t) => t.id.equals(id)))
        .writeReturning(
          TasksCompanion(
            status: const Value(TaskStatus.incomplete),
            completedAt: const Value(null),
            updatedAt: Value(nowMs(_clock)),
          ),
        );
    return taskFromRow(changed.single);
  });

  /// What deleting the task would remove, for the confirmation dialog.
  Future<TaskDeletionImpact> deletionImpact(String id) async {
    final s = _db.studySessions;
    final count = s.id.count();
    // Every live session counts toward "n study sessions"; only completed and
    // skipped ones carry tracked minutes.
    final minutes = s.actualMinutes.sum(
      filter: s.status.isIn(['completed', 'skipped']),
    );
    final query = _db.selectOnly(s)
      ..addColumns([count, minutes])
      ..where(s.taskId.equals(id) & s.deletedAt.isNull());
    final row = await query.getSingle();
    final live = await liveSessionTaskIds(_db, [id]);
    return TaskDeletionImpact(
      sessionCount: row.read(count)!,
      trackedMinutes: row.read(minutes) ?? 0,
      hasLiveSession: live.isNotEmpty,
    );
  }

  /// Soft-deletes the task with its milestones and sessions. Refused with
  /// [TaskHasLiveSessionFailure] (SEM-SESSION-002) while a session is active or
  /// paused. The returned token restores exactly the rows this call deleted;
  /// restored sessions never come back live.
  Future<UndoToken> delete(String id) async {
    final rows = await runWrite(_db, () async {
      await _liveRow(id);
      return softDeleteTasks(_db, [id], nowMs(_clock));
    });
    return UndoToken(
      'Task deleted',
      () => runWrite(_db, () => restoreRows(_db, rows, nowMs(_clock))),
    );
  }

  Future<TaskRow> _liveRow(String id) async {
    final row = await (_db.selectLive(
      _db.tasks,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) throw const NotFoundFailure();
    return row;
  }

  Future<void> _requireSubject(String? subjectId) async {
    if (subjectId == null) return;
    final found = await (_db.selectLive(
      _db.subjects,
    )..where((s) => s.id.equals(subjectId))).getSingleOrNull();
    if (found == null) throw const NotFoundFailure();
  }

  void _requireValid(TaskInput input) {
    final issues = input.validate();
    if (issues.isNotEmpty) throw InvalidInputFailure(issues);
  }
}

/// Maps a stored row to the domain entity.
Task taskFromRow(TaskRow row) => Task(
  id: row.id,
  subjectId: row.subjectId,
  title: row.title,
  description: row.description,
  type: row.type,
  deadline: CivilDateTime(
    CivilDate.parse(row.deadlineDate),
    row.deadlineMinute,
  ),
  estimatedMinutes: row.estimatedMinutes,
  priority: row.priority,
  gradeWeightPct: row.gradeWeightPct,
  status: row.status,
  completedAt: row.completedAt == null ? null : fromEpochMs(row.completedAt!),
  createdAt: fromEpochMs(row.createdAt),
  updatedAt: fromEpochMs(row.updatedAt),
);
