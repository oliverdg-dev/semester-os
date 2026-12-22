import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/config/app_limits.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/database/soft_delete.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/domain/undo_token.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_time.dart';
import '../../planner/data/attention_store.dart';
import '../../subjects/data/subject_repository.dart';
import '../domain/milestone.dart';
import '../domain/task.dart';
import '../domain/weekly_repeat.dart';

/// Reads and writes tasks (ARCHITECTURE §3). Every read hides soft-deleted
/// rows; every write runs in one transaction and fails with a coded
/// [Failure].
class TaskRepository {
  TaskRepository(this._db, {required this._clock, IdGenerator? ids})
    : _ids = ids ?? newId;

  final AppDatabase _db;
  final Clock _clock;
  final IdGenerator _ids;

  /// Open tasks by deadline, then completed ones; each with its live subject,
  /// tracked minutes and milestone counts. Emits again whenever tasks,
  /// subjects, milestones or sessions change.
  Stream<List<TaskListItem>> watchAll() => _listQuery().watch().map(_items);

  Future<List<TaskListItem>> listAll() async =>
      _items(await _listQuery().get());

  Selectable<QueryRow> _listQuery() {
    // Every table the statement reads is filtered on deleted_at in the SQL
    // itself, so a deleted subject, milestone or session never leaks in.
    return _db.customSelect(
      'SELECT t.*, '
      's.id AS "s.id", s.name AS "s.name", s.course_code AS "s.course_code", '
      's.color_index AS "s.color_index", s.created_at AS "s.created_at", '
      's.updated_at AS "s.updated_at", s.deleted_at AS "s.deleted_at", '
      '(SELECT COALESCE(SUM(ss.actual_minutes), 0) FROM study_sessions ss '
      'WHERE ss.task_id = t.id AND ss.deleted_at IS NULL '
      "AND ss.status IN ('completed', 'skipped')) AS tracked_minutes, "
      '(SELECT COUNT(*) FROM milestones m '
      'WHERE m.task_id = t.id AND m.deleted_at IS NULL) AS milestones_total, '
      '(SELECT COUNT(*) FROM milestones m '
      'WHERE m.task_id = t.id AND m.deleted_at IS NULL AND m.is_completed = 1) '
      'AS milestones_done '
      'FROM tasks t '
      'LEFT JOIN subjects s ON s.id = t.subject_id AND s.deleted_at IS NULL '
      'WHERE t.deleted_at IS NULL '
      "ORDER BY (t.status = 'completed'), t.deadline_date, t.deadline_minute, "
      't.title, t.id',
      readsFrom: {_db.tasks, _db.subjects, _db.milestones, _db.studySessions},
    );
  }

  List<TaskListItem> _items(List<QueryRow> rows) => [
    for (final r in rows)
      TaskListItem(
        task: taskFromRow(_db.tasks.map(r.data)),
        subject: r.data['s.id'] == null
            ? null
            : subjectFromRow(_db.subjects.map(r.data, tablePrefix: 's')),
        trackedMinutes: r.read<int>('tracked_minutes'),
        milestonesDone: r.read<int>('milestones_done'),
        milestonesTotal: r.read<int>('milestones_total'),
      ),
  ];

  /// The live task with [id], or null.
  Future<Task?> find(String id) async {
    final row = await (_db.selectLive(
      _db.tasks,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : taskFromRow(row);
  }

  /// The live task with its checklist and tracked minutes, or null.
  Future<TaskDetail?> findDetail(String id) async {
    final row = await (_db.selectLive(
      _db.tasks,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final milestones =
        await (_db.selectLive(_db.milestones)
              ..where((m) => m.taskId.equals(id))
              ..orderBy([
                (m) => OrderingTerm.asc(m.sortOrder),
                (m) => OrderingTerm.asc(m.createdAt),
                (m) => OrderingTerm.asc(m.id),
              ]))
            .get();
    return TaskDetail(
      task: taskFromRow(row),
      milestones: [for (final m in milestones) milestoneFromRow(m)],
      trackedMinutes: await _trackedMinutes(id),
    );
  }

  /// Minutes on the task's live completed and skipped sessions.
  Future<int> _trackedMinutes(String taskId) async {
    final s = _db.studySessions;
    final minutes = s.actualMinutes.sum(
      filter: s.status.isIn(['completed', 'skipped']),
    );
    final query = _db.selectOnly(s)
      ..addColumns([minutes])
      ..where(s.taskId.equals(taskId) & s.deletedAt.isNull());
    return (await query.getSingle()).read(minutes) ?? 0;
  }

  /// Creates one task with its milestones.
  Future<Task> create(TaskInput input) async {
    _requireValid(input);
    return _write(() async {
      await _requireSubject(input.subjectId);
      return _insertTask(input, input.deadline, nowMs(_clock));
    });
  }

  /// Creates [input] and a copy every 7 days until [repeat].until:
  /// independent tasks, each with the first deadline's time of day, in one
  /// transaction. At most [AppLimits.weeklyRepeatMax]; more is refused before
  /// anything is written. Milestones are copied unchecked onto every task
  /// after the first.
  Future<List<Task>> createRepeating(
    TaskInput input,
    WeeklyRepeat repeat,
  ) async {
    _requireValid(input, extra: repeat.validate(input.deadline));
    return _write(() async {
      await _requireSubject(input.subjectId);
      final now = nowMs(_clock);
      final created = <Task>[];
      for (final deadline in repeat.deadlines(input.deadline)) {
        created.add(
          await _insertTask(
            created.isEmpty ? input : input.withUncheckedMilestones(),
            deadline,
            now,
          ),
        );
      }
      return created;
    });
  }

  Future<Task> _insertTask(
    TaskInput input,
    CivilDateTime deadline,
    int now,
  ) async {
    final row = await _db
        .into(_db.tasks)
        .insertReturning(
          TasksCompanion.insert(
            id: _ids(),
            subjectId: Value(input.subjectId),
            title: input.cleanTitle,
            description: Value(input.cleanDescription),
            type: input.type,
            deadlineDate: deadline.date.toIso(),
            deadlineMinute: deadline.minuteOfDay,
            estimatedMinutes: input.estimatedMinutes,
            priority: Value(input.priority),
            gradeWeightPct: Value(input.gradeWeightPct),
            createdAt: now,
            updatedAt: now,
          ),
        );
    for (var i = 0; i < input.milestones.length; i++) {
      await _insertMilestone(row.id, input.milestones[i], i, now);
    }
    return taskFromRow(row);
  }

  Future<void> _insertMilestone(
    String taskId,
    MilestoneInput m,
    int sortOrder,
    int now,
  ) => _db
      .into(_db.milestones)
      .insert(
        MilestonesCompanion.insert(
          id: _ids(),
          taskId: taskId,
          title: m.cleanTitle,
          isCompleted: Value(m.isCompleted),
          sortOrder: sortOrder,
          createdAt: now,
          updatedAt: now,
        ),
      );

  /// Replaces the editable fields and the checklist. Status and completion are
  /// untouched: use [complete] and [reopen] for those.
  Future<Task> update(String id, TaskInput input) async {
    _requireValid(input);
    return _write(() async {
      await _requireSubject(input.subjectId);
      final now = nowMs(_clock);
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
                  updatedAt: Value(now),
                ),
              );
      if (changed.isEmpty) throw const NotFoundFailure();
      await _syncMilestones(id, input.milestones, now);
      return taskFromRow(changed.single);
    });
  }

  /// Makes the task's live checklist equal [inputs]: kept ones are renamed,
  /// checked and reordered, new ones inserted, missing ones soft-deleted.
  Future<void> _syncMilestones(
    String taskId,
    List<MilestoneInput> inputs,
    int now,
  ) async {
    final existing = await (_db.selectLive(
      _db.milestones,
    )..where((m) => m.taskId.equals(taskId))).get();
    final existingIds = {for (final m in existing) m.id};
    final kept = {
      for (final m in inputs)
        if (m.id != null) m.id!,
    };
    // An id that is not on this task's checklist belongs to a stale form.
    if (!existingIds.containsAll(kept)) throw const NotFoundFailure();

    final removed = [
      for (final m in existing)
        if (!kept.contains(m.id)) m.id,
    ];
    for (final chunk in idChunks(removed)) {
      await (_db.update(_db.milestones)..where((m) => m.id.isIn(chunk))).write(
        MilestonesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
    }
    for (var i = 0; i < inputs.length; i++) {
      final m = inputs[i];
      final id = m.id;
      if (id == null) {
        await _insertMilestone(taskId, m, i, now);
      } else {
        await (_db.update(_db.milestones)..where((x) => x.id.equals(id))).write(
          MilestonesCompanion(
            title: Value(m.cleanTitle),
            isCompleted: Value(m.isCompleted),
            sortOrder: Value(i),
            updatedAt: Value(now),
          ),
        );
      }
    }
  }

  /// Marks the task completed and records when. Completing a completed task
  /// changes nothing (the first `completedAt` is kept).
  Future<Task> complete(String id) => _write(() async {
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
  Future<Task> reopen(String id) => _write(() async {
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

  /// Records that a session of the task started: the first one turns
  /// Incomplete into In progress; later ones, and a Completed task, change
  /// nothing (UX_FLOWS §4). The session service calls this, or
  /// [markTaskInProgress] inside its own transaction, when a session starts.
  Future<Task> markInProgress(String id) => _write(() async {
    await markTaskInProgress(_db, id, nowMs(_clock));
    return taskFromRow(await _liveRow(id));
  });

  /// What deleting the task would remove, for the confirmation dialog.
  Future<TaskDeletionImpact> deletionImpact(String id) async {
    final s = _db.studySessions;
    final count = s.id.count();
    // Every live session counts toward "n study sessions". The time is all
    // that was studied: recorded minutes of completed and skipped sessions,
    // and the whole studied minutes of parked, active and paused ones.
    final minutes = s.actualMinutes.sum(
      filter: s.status.isIn(['completed', 'skipped']),
    );
    final unfinished =
        (s.accumulatedSeconds / const Constant(Duration.secondsPerMinute)).sum(
          filter: s.status.isNotIn(['completed', 'skipped']),
        );
    final query = _db.selectOnly(s)
      ..addColumns([count, minutes, unfinished])
      ..where(s.taskId.equals(id) & s.deletedAt.isNull());
    final row = await query.getSingle();
    final live = await liveSessionTaskIds(_db, [id]);
    return TaskDeletionImpact(
      sessionCount: row.read(count)!,
      trackedMinutes: (row.read(minutes) ?? 0) + (row.read(unfinished) ?? 0),
      hasLiveSession: live.isNotEmpty,
    );
  }

  /// Soft-deletes the task with its milestones and sessions. Refused with
  /// [TaskHasLiveSessionFailure] (SEM-SESSION-002) while a session is active or
  /// paused. The returned token restores exactly the rows this call deleted;
  /// restored sessions never come back live.
  Future<UndoToken> delete(String id) async {
    final rows = await _write(() async {
      await _liveRow(id);
      return softDeleteTasks(_db, [id], nowMs(_clock));
    });
    return UndoToken(
      'Task deleted',
      () => _write(() => restoreRows(_db, rows, nowMs(_clock))),
    );
  }

  /// One transaction, with the plan-attention reasons of the change in it.
  Future<T> _write<T>(Future<T> Function() body) =>
      runWrite(_db, () => recordingTaskChanges(_db, body));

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

  void _requireValid(TaskInput input, {List<FieldIssue> extra = const []}) {
    final issues = [...input.validate(), ...extra];
    if (issues.isNotEmpty) throw InvalidInputFailure(issues);
  }
}

/// Moves the live task with [taskId] to In progress when it is Incomplete
/// ([statusAfterSessionStart]). Must run inside a [runWrite] transaction when
/// it belongs to a larger change, such as starting a session. Throws
/// [NotFoundFailure] when the task is gone.
Future<void> markTaskInProgress(AppDatabase db, String taskId, int now) async {
  final row = await (db.selectLive(
    db.tasks,
  )..where((t) => t.id.equals(taskId))).getSingleOrNull();
  if (row == null) throw const NotFoundFailure();
  final next = statusAfterSessionStart(row.status);
  if (next == row.status) return;
  await (db.update(db.tasks)..where((t) => t.id.equals(taskId))).write(
    TasksCompanion(status: Value(next), updatedAt: Value(now)),
  );
}

/// Maps a stored milestone row to the domain entity.
Milestone milestoneFromRow(MilestoneRow row) => Milestone(
  id: row.id,
  taskId: row.taskId,
  title: row.title,
  isCompleted: row.isCompleted,
  sortOrder: row.sortOrder,
);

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
