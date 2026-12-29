import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/config/app_limits.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../planner/data/attention_store.dart';
import '../../planner/domain/plan_attention.dart';
import '../../settings/data/settings_repository.dart';
import '../../tasks/data/task_repository.dart'
    show markTaskInProgress, taskFromRow;
import '../domain/session_state_machine.dart';
import '../domain/study_now.dart';
import '../domain/study_session.dart';

/// The significant-difference rule's answer for a finished session, given
/// inside the transaction that saves it. Act on it only after the write
/// returned: it may still roll back.
typedef EffortJudged = void Function(StudySession done, bool significant);

/// Reads and writes study sessions (ARCHITECTURE §3, §5, §7). Every read hides
/// soft-deleted rows; writes run in one transaction and fail with a coded
/// [Failure]. It stores and reads the columns, runs the lifecycle (start,
/// pause, resume, complete, skip, switch, "Study now", edit time) through
/// `SessionStateMachine` and offers what the planner needs: sessions of live
/// tasks for the scheduler input, and the two steps of Accept (soft-delete
/// replaced sessions, insert proposed ones).
class StudySessionRepository {
  StudySessionRepository(this._db, {required this._clock, IdGenerator? ids})
    : _ids = ids ?? newId;

  final AppDatabase _db;
  final Clock _clock;
  final IdGenerator _ids;

  /// The ids of tasks that are not deleted, as a subquery.
  JoinedSelectStatement<$TasksTable, TaskRow> get _liveTaskIds =>
      _db.selectOnly(_db.tasks)
        ..addColumns([_db.tasks.id])
        ..where(_db.tasks.deletedAt.isNull());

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
    return _db.selectLive(_db.studySessions)
      ..where((s) => s.taskId.isInQuery(_liveTaskIds))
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
            reasons: Value(input.reasons),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return sessionFromRow(row);
  }

  /// Pins or unpins a live session: the scheduler never moves or deletes a
  /// pinned one (E10). Unpinning a begun session is refused with
  /// [SessionTransitionFailure] (SEM-SESSION-005).
  Future<StudySession> setPinned(String id, bool pinned) =>
      runWrite(_db, () async {
        final begun = (await find(id))?.hasBegun ?? false;
        if (!pinned && begun) throw const SessionTransitionFailure();
        final changed =
            await (_db.update(_db.studySessions)
                  ..where((s) => s.id.equals(id) & s.deletedAt.isNull()))
                .writeReturning(
                  StudySessionsCompanion(
                    isPinned: Value(pinned),
                    // A begun session's says when its clock stopped.
                    updatedAt: begun
                        ? const Value.absent()
                        : Value(nowMs(_clock)),
                  ),
                );
        if (changed.isEmpty) throw const NotFoundFailure();
        return sessionFromRow(changed.single);
      });

  /// Live planned sessions that begin at or after [fromUtcMs] and inside
  /// `[windowStartUtcMs, windowEndUtcMs)`.
  Future<List<StudySession>> plannedFrom(
    int fromUtcMs, {
    required int windowStartUtcMs,
    required int windowEndUtcMs,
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

  // The session lifecycle (ARCHITECTURE §7) ---------------------------------

  /// The session in progress (active or paused) of a live task, or null. It is
  /// derived from the stored columns, never held in memory, so it survives a
  /// restart.
  Future<StudySession?> live() async {
    final row = await _liveQuery().getSingleOrNull();
    return row == null ? null : sessionFromRow(row);
  }

  SimpleSelectStatement<$StudySessionsTable, StudySessionRow> _liveQuery() {
    return _db.selectLive(_db.studySessions)..where(
      (s) =>
          s.status.isIn(['active', 'paused']) &
          s.taskId.isInQuery(_liveTaskIds),
    );
  }

  /// Starts a planned session. A parked one continues (its first `startedAt`
  /// and studied seconds are kept). The first start of a task also turns it
  /// In progress, in the same transaction.
  ///
  /// With another session live and no [switchMode], fails with
  /// [LiveSessionExistsFailure] (SEM-SESSION-001) and changes nothing; with a
  /// [switchMode] the current session is parked or completed first
  /// ([finishedMinutes] is its recorded minutes, default its elapsed time), in
  /// the same transaction, so a failure leaves both untouched.
  Future<StudySession> start(
    String id, {
    SwitchMode? switchMode,
    int? finishedMinutes,
    EffortJudged? onEffort,
  }) async {
    _requireMinutes(finishedMinutes);
    return runWrite(_db, () async {
      final target = await _requireLive(id);
      // An illegal start is refused before anything asks to switch.
      if (!SessionStateMachine.canApply(target.status, SessionCommand.start)) {
        throw const SessionTransitionFailure();
      }
      await _refuseBegunOfCompletedTask(target);
      await _leaveLiveSession(
        keeping: id,
        switchMode: switchMode,
        finishedMinutes: finishedMinutes,
        onEffort: onEffort,
      );
      final started = await _apply(target, SessionCommand.start);
      await markTaskInProgress(_db, started.taskId, nowMs(_clock));
      return started;
    });
  }

  /// active -> paused: the running segment is added to the studied seconds.
  Future<StudySession> pause(String id) => runWrite(
    _db,
    () async => _apply(await _requireLive(id), SessionCommand.pause),
  );

  /// paused -> active: a new segment starts now.
  Future<StudySession> resume(String id) => runWrite(_db, () async {
    final target = await _requireLive(id);
    await _refuseBegunOfCompletedTask(target);
    return _apply(target, SessionCommand.resume);
  });

  /// A begun session of a completed task can only be finished: its studied
  /// time already counts (UX_FLOWS §4).
  Future<void> _refuseBegunOfCompletedTask(StudySession session) async {
    if (!session.hasBegun) return;
    final task = await (_db.selectLive(
      _db.tasks,
    )..where((t) => t.id.equals(session.taskId))).getSingleOrNull();
    if (task != null && taskFromRow(task).isCompleted) {
      throw const SessionTransitionFailure();
    }
  }

  /// active or paused -> completed. [actualMinutes] defaults to the elapsed
  /// time rounded to the nearest minute; 0 is allowed ("I didn't really
  /// study"). The long-running guard is the service's job, not this layer's.
  Future<StudySession> complete(
    String id, {
    int? actualMinutes,
    EffortJudged? onEffort,
  }) async {
    _requireMinutes(actualMinutes);
    return runWrite(
      _db,
      () async => _apply(
        await _requireLive(id),
        SessionCommand.complete,
        actualMinutes: actualMinutes,
        onEffort: onEffort,
      ),
    );
  }

  /// planned, active or paused -> skipped. [actualMinutes] is "Studied some"
  /// minutes, 0 for "Didn't start".
  Future<StudySession> skip(
    String id, {
    int actualMinutes = 0,
    EffortJudged? onEffort,
  }) async {
    _requireMinutes(actualMinutes);
    return runWrite(_db, () async {
      final skipped = await _apply(
        await _requireLive(id),
        SessionCommand.skip,
        actualMinutes: actualMinutes,
        onEffort: onEffort,
      );
      await recordAttention(_db, [
        AttentionReason(AttentionKind.sessionSkipped, id),
      ]);
      return skipped;
    });
  }

  /// Moves a planned session and pins it (the student placed it, so the
  /// scheduler never moves it, E10). Any other status, and a begun session, is
  /// refused with [SessionTransitionFailure]. Overlap and study-time rules are the
  /// service's job (`checkPlacement`); this layer stores the times.
  Future<StudySession> updateTime(
    String id, {
    required DateTime start,
    required DateTime end,
  }) async {
    // A time a backup cannot hold would block every later export: a date at
    // either end of the accepted years can be edited past it.
    if (!end.isAfter(start) ||
        toEpochMs(start) < AppLimits.backupMinInstant ||
        toEpochMs(end) > AppLimits.backupMaxInstant) {
      throw const InvalidInputFailure([
        FieldIssue(NewStudySession.plannedEndField, IssueKind.outOfRange),
      ]);
    }
    return runWrite(_db, () async {
      final row = await _requireLiveRow(id);
      if (row.status != SessionStatus.planned || sessionFromRow(row).hasBegun) {
        throw const SessionTransitionFailure();
      }
      final changed =
          await (_db.update(
            _db.studySessions,
          )..where((s) => s.id.equals(id))).writeReturning(
            StudySessionsCompanion(
              plannedStart: Value(toEpochMs(start)),
              plannedEnd: Value(toEpochMs(end)),
              isPinned: const Value(true),
              // A slot the student placed is no longer the planner's.
              reasons:
                  row.plannedStart == toEpochMs(start) &&
                      row.plannedEnd == toEpochMs(end)
                  ? const Value.absent()
                  : const Value(null),
              updatedAt: Value(nowMs(_clock)),
            ),
          );
      return sessionFromRow(changed.single);
    });
  }

  /// Removes a planned session that was never started (soft delete). A started,
  /// parked, live or finished session keeps its studied time: refused with
  /// [SessionTransitionFailure] (SEM-SESSION-005). A missing one is
  /// [NotFoundFailure], so a second tap on the same Remove changes nothing.
  Future<StudySession> remove(String id) => runWrite(_db, () async {
    final row = await _requireLiveRow(id);
    final session = sessionFromRow(row);
    if (session.status != SessionStatus.planned || session.isParked) {
      throw const SessionTransitionFailure();
    }
    await softDeleteInTransaction([id], nowMs(_clock));
    await recordAttention(_db, [
      AttentionReason(AttentionKind.sessionRemoved, id),
    ]);
    return session;
  });

  /// "Study now": a running ad-hoc, pinned session for [taskId] over
  /// `[start, end)` that began at [start]. Planned sessions it overlaps are
  /// shortened, split or superseded ([planOverlapActions]) in the same
  /// transaction; study times are not checked (ad-hoc sessions are exempt).
  /// Another live session needs a [switchMode], as in [start]. The task turns
  /// In progress.
  Future<StudyNowResult> studyNow({
    required String taskId,
    required DateTime start,
    required DateTime end,
    SwitchMode? switchMode,
    int? finishedMinutes,
    EffortJudged? onEffort,
  }) async {
    if (!end.isAfter(start)) {
      throw const InvalidInputFailure([
        FieldIssue(NewStudySession.plannedEndField, IssueKind.outOfRange),
      ]);
    }
    _requireMinutes(finishedMinutes);
    return runWrite(_db, () async {
      final task = await (_db.selectLive(
        _db.tasks,
      )..where((t) => t.id.equals(taskId))).getSingleOrNull();
      if (task == null) throw const NotFoundFailure();
      await _leaveLiveSession(
        keeping: null,
        switchMode: switchMode,
        finishedMinutes: finishedMinutes,
        onEffort: onEffort,
      );

      final startMs = toEpochMs(start);
      final endMs = toEpochMs(end);
      final overlapping =
          await (_plannedQuery()..where(
                (s) =>
                    s.plannedStart.isSmallerThanValue(endMs) &
                    s.plannedEnd.isBiggerThanValue(startMs),
              ))
              .get();
      final actions = planOverlapActions(
        start: start,
        end: end,
        sessions: [for (final r in overlapping) sessionFromRow(r)],
      );
      await _applyOverlapActions(actions, overlapping);

      final created = await insertInTransaction(
        NewStudySession(
          taskId: taskId,
          plannedStart: start,
          plannedEnd: end,
          status: SessionStatus.active,
          isPinned: true,
          isAdHoc: true,
          startedAt: start,
          segmentStartedAt: start,
        ),
      );
      await markTaskInProgress(_db, taskId, nowMs(_clock));
      final result = StudyNowResult(session: created, actions: actions);
      if (result.overlappedPlan) {
        await recordAttention(_db, [
          AttentionReason(AttentionKind.studyNow, created.id),
        ]);
      }
      return result;
    });
  }

  SimpleSelectStatement<$StudySessionsTable, StudySessionRow> _plannedQuery() {
    return _db.selectLive(_db.studySessions)..where(
      (s) =>
          s.status.equals(SessionStatus.planned.name) &
          s.taskId.isInQuery(_liveTaskIds),
    );
  }

  Future<void> _applyOverlapActions(
    List<OverlapAction> actions,
    List<StudySessionRow> rows,
  ) async {
    final now = nowMs(_clock);
    final byId = {for (final r in rows) r.id: r};
    for (final action in actions) {
      final update = _db.update(_db.studySessions)
        ..where((s) => s.id.equals(action.sessionId));
      switch (action) {
        case ShortenEnd(:final newEnd):
          await update.write(
            StudySessionsCompanion(
              plannedEnd: Value(toEpochMs(newEnd)),
              reasons: const Value(null),
              updatedAt: Value(now),
            ),
          );
        case ShortenStart(:final newStart):
          await update.write(
            StudySessionsCompanion(
              plannedStart: Value(toEpochMs(newStart)),
              reasons: const Value(null),
              updatedAt: Value(now),
            ),
          );
        case Supersede():
          await softDeleteInTransaction([action.sessionId], now);
        case SplitAround(:final headEnd, :final tailStart, :final tailEnd):
          await update.write(
            StudySessionsCompanion(
              plannedEnd: Value(toEpochMs(headEnd)),
              reasons: const Value(null),
              updatedAt: Value(now),
            ),
          );
          final original = byId[action.sessionId]!;
          final tail = await insertInTransaction(
            NewStudySession(
              taskId: original.taskId,
              plannedStart: tailStart,
              plannedEnd: tailEnd,
              isPinned: original.isPinned,
            ),
          );
          // The same plan, not a newer one: a later createdAt would answer
          // earlier missed sessions (unresolvedMissed).
          await (_db.update(
            _db.studySessions,
          )..where((s) => s.id.equals(tail.id))).write(
            StudySessionsCompanion(createdAt: Value(original.createdAt)),
          );
      }
    }
  }

  /// Parks or completes the live session so another one can start. With no
  /// live session (or [keeping] is it) nothing happens; with one and no
  /// [switchMode] it is [LiveSessionExistsFailure].
  Future<void> _leaveLiveSession({
    required String? keeping,
    required SwitchMode? switchMode,
    required int? finishedMinutes,
    required EffortJudged? onEffort,
  }) async {
    final row = await _liveQuery().getSingleOrNull();
    if (row == null || row.id == keeping) return;
    if (switchMode == null) {
      throw LiveSessionExistsFailure(liveSessionId: row.id);
    }
    await _apply(
      sessionFromRow(row),
      switch (switchMode) {
        SwitchMode.park => SessionCommand.park,
        SwitchMode.finish => SessionCommand.complete,
      },
      actualMinutes: finishedMinutes,
      onEffort: onEffort,
    );
  }

  /// Runs [command] through the state machine and writes the result. An
  /// illegal transition is [SessionTransitionFailure] (SEM-SESSION-005).
  Future<StudySession> _apply(
    StudySession session,
    SessionCommand command, {
    int? actualMinutes,
    EffortJudged? onEffort,
  }) async {
    final SessionPatch patch;
    try {
      patch = SessionStateMachine.apply(
        session,
        command,
        now: _clock.now().toUtc(),
        actualMinutes: actualMinutes,
      );
    } on InvalidSessionTransition catch (_, stack) {
      Error.throwWithStackTrace(const SessionTransitionFailure(), stack);
    }
    final changed =
        await (_db.update(
          _db.studySessions,
        )..where((s) => s.id.equals(session.id))).writeReturning(
          StudySessionsCompanion(
            status: Value(patch.status),
            startedAt: Value(_ms(patch.startedAt)),
            endedAt: Value(_ms(patch.endedAt)),
            segmentStartedAt: Value(_ms(patch.segmentStartedAt)),
            accumulatedSeconds: Value(patch.accumulatedSeconds),
            actualMinutes: Value(patch.actualMinutes),
            isPinned: patch.isPinned == null
                ? const Value.absent()
                : Value(patch.isPinned!),
            // Parking a paused session does not stop its clock again: it keeps
            // the time it was paused (stoppedCoveringAtUtcMs).
            updatedAt:
                command == SessionCommand.park &&
                    session.status == SessionStatus.paused
                ? const Value.absent()
                : Value(nowMs(_clock)),
          ),
        );
    final stored = sessionFromRow(changed.single);
    if (command == SessionCommand.complete ||
        (command == SessionCommand.skip && (actualMinutes ?? 0) > 0)) {
      final significant = await _recordEffort(stored);
      onEffort?.call(stored, significant);
    }
    return stored;
  }

  /// The significant-difference rule (Settings > Planning defaults), recorded
  /// with the minutes it judges. True when the difference is significant.
  Future<bool> _recordEffort(StudySession done) async {
    final defaults = await SettingsRepository(
      _db,
      clock: _clock,
    ).planningDefaults();
    final significant = isSignificantDifference(
      plannedMinutes: done.plannedMinutes,
      actualMinutes: done.actualMinutes ?? 0,
      pct: defaults.significantDiffPct,
      minutes: defaults.significantDiffMinutes,
    );
    if (significant) {
      await recordAttention(_db, [
        AttentionReason(AttentionKind.effortDifference, done.id),
      ]);
    }
    return significant;
  }

  Future<StudySession> _requireLive(String id) async =>
      sessionFromRow(await _requireLiveRow(id));

  /// The live session row, hidden when the session or its task is deleted.
  Future<StudySessionRow> _requireLiveRow(String id) async {
    final row =
        await (_db.selectLive(
              _db.studySessions,
            )..where((s) => s.id.equals(id) & s.taskId.isInQuery(_liveTaskIds)))
            .getSingleOrNull();
    if (row == null) throw const NotFoundFailure();
    return row;
  }

  /// Recorded minutes must be 0..[AppLimits.actualMinutesMax].
  void _requireMinutes(int? minutes) {
    if (minutes == null) return;
    if (minutes < 0 || minutes > AppLimits.actualMinutesMax) {
      throw const InvalidInputFailure([
        FieldIssue(
          NewStudySession.actualMinutesField,
          IssueKind.outOfRange,
          limit: AppLimits.actualMinutesMax,
        ),
      ]);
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
  reasons: row.reasons,
  createdAt: fromEpochMs(row.createdAt),
  updatedAt: fromEpochMs(row.updatedAt),
);
