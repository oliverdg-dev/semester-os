import 'package:drift/drift.dart';

import '../errors/failure.dart';
import 'app_database.dart';
import 'repository_support.dart';

/// Exactly the rows one delete turned into tombstones, so Undo restores those
/// and nothing else: a row that was already deleted before stays deleted.
final class DeletedRows {
  const DeletedRows({
    this.subjectIds = const [],
    this.taskIds = const [],
    this.milestoneIds = const [],
    this.sessionIds = const [],
  });

  final List<String> subjectIds;
  final List<String> taskIds;
  final List<String> milestoneIds;
  final List<String> sessionIds;
}

/// Soft-deletes the live tasks among [taskIds] together with their live
/// milestones and sessions (ARCHITECTURE §8), all with the same [now].
///
/// Throws [TaskHasLiveSessionFailure] (SEM-SESSION-002) when any of the tasks
/// has an active or paused session: the student has to finish or skip it
/// first. Must run inside a [runWrite] transaction.
Future<DeletedRows> softDeleteTasks(
  AppDatabase db,
  List<String> taskIds,
  int now,
) async {
  if (taskIds.isEmpty) return const DeletedRows();

  final live = await liveSessionTaskIds(db, taskIds);
  if (live.isNotEmpty) throw const TaskHasLiveSessionFailure();

  final milestoneIds = <String>[];
  final sessionIds = <String>[];
  for (final chunk in idChunks(taskIds)) {
    milestoneIds.addAll(
      await (db.selectOnly(db.milestones)
            ..addColumns([db.milestones.id])
            ..where(
              db.milestones.taskId.isIn(chunk) &
                  db.milestones.deletedAt.isNull(),
            ))
          .map((r) => r.read(db.milestones.id)!)
          .get(),
    );
    sessionIds.addAll(
      await (db.selectOnly(db.studySessions)
            ..addColumns([db.studySessions.id])
            ..where(
              db.studySessions.taskId.isIn(chunk) &
                  db.studySessions.deletedAt.isNull(),
            ))
          .map((r) => r.read(db.studySessions.id)!)
          .get(),
    );
  }

  await _markDeleted(db, db.tasks, taskIds, now);
  await _markDeleted(db, db.milestones, milestoneIds, now);
  await _markDeleted(db, db.studySessions, sessionIds, now);
  return DeletedRows(
    taskIds: taskIds,
    milestoneIds: milestoneIds,
    sessionIds: sessionIds,
  );
}

/// Ids among [taskIds] that have a live (active or paused) session that is not
/// deleted.
Future<Set<String>> liveSessionTaskIds(
  AppDatabase db,
  List<String> taskIds,
) async {
  final found = <String>{};
  for (final chunk in idChunks(taskIds)) {
    final rows =
        await (db.selectOnly(db.studySessions, distinct: true)
              ..addColumns([db.studySessions.taskId])
              ..where(
                db.studySessions.taskId.isIn(chunk) &
                    db.studySessions.deletedAt.isNull() &
                    db.studySessions.status.isIn(['active', 'paused']),
              ))
            .map((r) => r.read(db.studySessions.taskId)!)
            .get();
    found.addAll(rows);
  }
  return found;
}

/// Clears `deleted_at` on [rows] (the rows one delete removed). Tombstoned
/// sessions that were live are never brought back live: a restored session
/// whose status is `active` or `paused` returns as `skipped`, keeping the time
/// already studied, so Undo can never violate `one_live_session`. Subject and
/// task links that point at a deleted subject are cleared so nothing live
/// references a tombstone. Must run inside a [runWrite] transaction.
Future<void> restoreRows(AppDatabase db, DeletedRows rows, int now) async {
  await _markRestored(db, db.subjects, rows.subjectIds, now);
  await _markRestored(db, db.tasks, rows.taskIds, now);
  await _markRestored(db, db.milestones, rows.milestoneIds, now);

  for (final chunk in idChunks(rows.sessionIds)) {
    final marks = List.filled(chunk.length, '?').join(', ');
    await db.customUpdate(
      'UPDATE study_sessions SET deleted_at = NULL, updated_at = ?, '
      "status = CASE WHEN status IN ('active', 'paused') "
      "THEN 'skipped' ELSE status END, "
      'segment_started_at = NULL, '
      "ended_at = CASE WHEN status IN ('active', 'paused') "
      'THEN COALESCE(ended_at, ?) ELSE ended_at END, '
      "actual_minutes = CASE WHEN status IN ('active', 'paused') "
      'THEN COALESCE(actual_minutes, accumulated_seconds / 60) '
      'ELSE actual_minutes END '
      'WHERE id IN ($marks) AND deleted_at IS NOT NULL',
      variables: [
        Variable.withInt(now),
        Variable.withInt(now),
        for (final id in chunk) Variable.withString(id),
      ],
      updates: {db.studySessions},
    );
  }

  if (rows.taskIds.isNotEmpty) {
    // A task restored while its subject is still deleted (the subject was
    // deleted after the task) comes back without a subject.
    for (final chunk in idChunks(rows.taskIds)) {
      await (db.update(db.tasks)..where(
            (t) =>
                t.id.isIn(chunk) &
                t.subjectId.isInQuery(
                  db.selectOnly(db.subjects)
                    ..addColumns([db.subjects.id])
                    ..where(db.subjects.deletedAt.isNotNull()),
                ),
          ))
          .write(TasksCompanion(subjectId: const Value(null)));
    }
  }
}

Future<void> _markDeleted(
  AppDatabase db,
  TableInfo<Tracked, dynamic> table,
  List<String> ids,
  int now,
) async {
  for (final chunk in idChunks(ids)) {
    await db.customUpdate(
      'UPDATE ${table.actualTableName} SET deleted_at = ?, updated_at = ? '
      'WHERE id IN (${List.filled(chunk.length, '?').join(', ')}) '
      'AND deleted_at IS NULL',
      variables: [
        Variable.withInt(now),
        Variable.withInt(now),
        for (final id in chunk) Variable.withString(id),
      ],
      updates: {table},
    );
  }
}

Future<void> _markRestored(
  AppDatabase db,
  TableInfo<Tracked, dynamic> table,
  List<String> ids,
  int now,
) async {
  for (final chunk in idChunks(ids)) {
    await db.customUpdate(
      'UPDATE ${table.actualTableName} SET deleted_at = NULL, updated_at = ? '
      'WHERE id IN (${List.filled(chunk.length, '?').join(', ')}) '
      'AND deleted_at IS NOT NULL',
      variables: [
        Variable.withInt(now),
        for (final id in chunk) Variable.withString(id),
      ],
      updates: {table},
    );
  }
}
