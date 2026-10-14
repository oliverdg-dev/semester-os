import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/errors/failure.dart';
import '../domain/study_session.dart';

/// Reads and writes study sessions (ARCHITECTURE §3, §5). Every read hides
/// soft-deleted rows; writes run in one transaction and fail with a coded
/// [Failure]. The session state machine (start, pause, complete, skip) is a
/// later batch; this layer stores and reads the columns and offers what the
/// planner needs: sessions of live tasks for the scheduler input, and the two
/// steps of Accept (soft-delete replaced sessions, insert proposed ones).
class StudySessionRepository {
  StudySessionRepository(this._db, {required this._clock, IdGenerator? ids})
    : _ids = ids ?? newId;

  final AppDatabase _db;
  final Clock _clock;
  final IdGenerator _ids;

  /// Every live session of a live task, by planned start then id. Sessions of
  /// a deleted task never appear (they are tombstoned with it, and a stray row
  /// would still be hidden).
  Future<List<StudySession>> listAll() async => [
    for (final r in await _allQuery().get()) sessionFromRow(r),
  ];

  /// Emits again whenever a session or a task changes.
  Stream<List<StudySession>> watchAll() => _allQuery().watch().map(
    (rows) => [for (final r in rows) sessionFromRow(r)],
  );

  SimpleSelectStatement<$StudySessionsTable, StudySessionRow> _allQuery() {
    final liveTasks = _db.selectOnly(_db.tasks)
      ..addColumns([_db.tasks.id])
      ..where(_db.tasks.deletedAt.isNull());
    return _db.selectLive(_db.studySessions)
      ..where((s) => s.taskId.isInQuery(liveTasks))
      ..orderBy([
        (s) => OrderingTerm.asc(s.plannedStart),
        (s) => OrderingTerm.asc(s.plannedEnd),
        (s) => OrderingTerm.asc(s.id),
      ]);
  }

  /// The live session with [id], or null.
  Future<StudySession?> find(String id) async {
    final row = await (_db.selectLive(
      _db.studySessions,
    )..where((s) => s.id.equals(id))).getSingleOrNull();
    return row == null ? null : sessionFromRow(row);
  }

  /// Creates a session for a live task. Refused with [InvalidInputFailure]
  /// (SEM-DATA-001) for a value the schema would reject, with
  /// [NotFoundFailure] (SEM-DATA-002) for a missing or deleted task. A second
  /// live (active or paused) session fails as [DatabaseWriteFailure]
  /// (SEM-DB-003): the session service checks first and asks to switch.
  Future<StudySession> create(NewStudySession input) async {
    final issues = input.validate();
    if (issues.isNotEmpty) throw InvalidInputFailure(issues);
    return runWrite(_db, () async {
      final task = await (_db.selectLive(
        _db.tasks,
      )..where((t) => t.id.equals(input.taskId))).getSingleOrNull();
      if (task == null) throw const NotFoundFailure();
      return insertInTransaction(input);
    });
  }

  /// Inserts one session row with a new id. Does not validate and does not open
  /// a transaction: callers ([create], Accept) do both. Tests override it to
  /// simulate a failure part-way through Accept.
  Future<StudySession> insertInTransaction(NewStudySession input) async {
    final now = nowMs(_clock);
    final row = await _db
        .into(_db.studySessions)
        .insertReturning(
          StudySessionsCompanion.insert(
            id: _ids(),
            taskId: input.taskId,
            plannedStart: toEpochMs(input.plannedStart),
            plannedEnd: toEpochMs(input.plannedEnd),
            status: Value(input.status),
            isPinned: Value(input.isPinned),
            isAdHoc: Value(input.isAdHoc),
            startedAt: Value(_ms(input.startedAt)),
            endedAt: Value(_ms(input.endedAt)),
            segmentStartedAt: Value(_ms(input.segmentStartedAt)),
            accumulatedSeconds: Value(input.accumulatedSeconds),
            actualMinutes: Value(input.actualMinutes),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return sessionFromRow(row);
  }

  /// Pins or unpins a live session: the scheduler never moves or deletes a
  /// pinned one (E10).
  Future<StudySession> setPinned(String id, bool pinned) =>
      runWrite(_db, () async {
        final changed =
            await (_db.update(_db.studySessions)
                  ..where((s) => s.id.equals(id) & s.deletedAt.isNull()))
                .writeReturning(
                  StudySessionsCompanion(
                    isPinned: Value(pinned),
                    updatedAt: Value(nowMs(_clock)),
                  ),
                );
        if (changed.isEmpty) throw const NotFoundFailure();
        return sessionFromRow(changed.single);
      });

  /// Live planned sessions that begin at or after [fromUtcMs] and inside
  /// `[windowStartUtcMs, windowEndUtcMs)`. When [replaceableOnly] is true only
  /// the ones an accepted proposal replaces: not pinned and not ad-hoc (the
  /// scheduler treats both as busy time, SCHEDULING_ALGORITHM §4).
  Future<List<StudySession>> plannedFrom(
    int fromUtcMs, {
    required int windowStartUtcMs,
    required int windowEndUtcMs,
    bool replaceableOnly = false,
  }) async {
    final query = _db.selectLive(_db.studySessions)
      ..where(
        (s) =>
            s.status.equals(SessionStatus.planned.name) &
            s.plannedStart.isBiggerOrEqualValue(fromUtcMs) &
            s.plannedStart.isBiggerOrEqualValue(windowStartUtcMs) &
            s.plannedStart.isSmallerThanValue(windowEndUtcMs),
      )
      ..orderBy([
        (s) => OrderingTerm.asc(s.plannedStart),
        (s) => OrderingTerm.asc(s.plannedEnd),
        (s) => OrderingTerm.asc(s.id),
      ]);
    if (replaceableOnly) {
      query.where((s) => s.isPinned.equals(false) & s.isAdHoc.equals(false));
    }
    return [for (final r in await query.get()) sessionFromRow(r)];
  }

  /// Soft-deletes [ids] (live sessions only), all with the same instant. Must
  /// run inside a [runWrite] transaction.
  Future<void> softDeleteInTransaction(List<String> ids, int now) async {
    for (final chunk in idChunks(ids)) {
      await (_db.update(
        _db.studySessions,
      )..where((s) => s.id.isIn(chunk) & s.deletedAt.isNull())).write(
        StudySessionsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
    }
  }
}

int? _ms(DateTime? instant) => instant == null ? null : toEpochMs(instant);

/// Maps a stored row to the domain entity.
StudySession sessionFromRow(StudySessionRow row) => StudySession(
  id: row.id,
  taskId: row.taskId,
  plannedStart: fromEpochMs(row.plannedStart),
  plannedEnd: fromEpochMs(row.plannedEnd),
  status: row.status,
  isPinned: row.isPinned,
  isAdHoc: row.isAdHoc,
  startedAt: row.startedAt == null ? null : fromEpochMs(row.startedAt!),
  endedAt: row.endedAt == null ? null : fromEpochMs(row.endedAt!),
  segmentStartedAt: row.segmentStartedAt == null
      ? null
      : fromEpochMs(row.segmentStartedAt!),
  accumulatedSeconds: row.accumulatedSeconds,
  actualMinutes: row.actualMinutes,
  createdAt: fromEpochMs(row.createdAt),
  updatedAt: fromEpochMs(row.updatedAt),
);
