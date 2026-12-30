import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/zone_converter.dart';
import '../../availability/data/availability_repository.dart';
import '../../sessions/data/study_session_repository.dart';
import '../../sessions/domain/study_session.dart';
import '../../tasks/data/task_repository.dart';
import '../../tasks/domain/task.dart';
import '../domain/plan_attention.dart';
import '../domain/plan_snapshot.dart';
import '../domain/proposal.dart';
import '../domain/remaining_effort.dart';
import '../domain/stored_reasons.dart';
import 'attention_store.dart';
import 'scheduling_settings_repository.dart';

/// Reads what the scheduler needs and commits an accepted proposal
/// (ARCHITECTURE §9). Every read hides soft-deleted rows; the Accept
/// transaction is the only place a proposal is written.
class PlanRepository {
  PlanRepository(
    this._db, {
    required this._clock,
    required this._zone,
    required this.sessions,
    required this.availability,
    required this.settings,
  });

  final AppDatabase _db;
  final Clock _clock;
  final ZoneConverter _zone;
  final StudySessionRepository sessions;
  final AvailabilityRepository availability;
  final SchedulingSettingsRepository settings;

  /// `data_version.value`: bumped by the schema triggers whenever a scheduler
  /// input changes (tasks, sessions, study times, busy times, the four
  /// scheduling settings).
  Future<int> dataVersion() async {
    final row = await (_db.select(
      _db.dataVersion,
    )..where((d) => d.id.equals(1))).getSingleOrNull();
    // The migration inserts the row; a missing one means a damaged restore.
    if (row == null) throw const NotFoundFailure();
    return row.value;
  }

  /// [dataVersion], again after every change the triggers count.
  Stream<int> watchDataVersion() => (_db.select(
    _db.dataVersion,
  )..where((d) => d.id.equals(1))).watchSingle().map((row) => row.value);

  /// Every scheduler input in one transaction, so the [PlanSnapshot.dataVersion]
  /// is the version of exactly the rows returned. Live rows only: deleted
  /// tasks, sessions, study times and busy times never appear, and neither do
  /// sessions of a deleted task.
  Future<PlanSnapshot> snapshot() => _db.transaction(() async {
    final version = await dataVersion();
    final tasks =
        await (_db.selectLive(_db.tasks)..orderBy([
              (t) => OrderingTerm.asc(t.deadlineDate),
              (t) => OrderingTerm.asc(t.deadlineMinute),
              (t) => OrderingTerm.asc(t.id),
            ]))
            .get();
    return PlanSnapshot(
      dataVersion: version,
      tasks: [for (final t in tasks) taskFromRow(t)],
      sessions: await sessions.listAll(),
      windows: await availability.windows(),
      busyTimes: await availability.busyTimes(),
      settings: await settings.read(),
    );
  });

  /// The Accept transaction (ARCHITECTURE §9), all or nothing:
  ///
  /// 1. the stored DataVersion must still be [Proposal.dataVersion], else
  ///    [PlanChangedFailure] (SEM-PLAN-001);
  /// 2. the clock must not have passed the first proposed start by more than
  ///    [Proposal.startGraceMs] (the engine's start rounding, 5 minutes), nor the start
  ///    of any live planned session that begins inside the horizon at or after
  ///    `generatedAt`, else [PlanTimePassedFailure] (SEM-PLAN-002);
  /// 3. sessions the plan may replace ([StudySession.planMayReplace]) that
  ///    begin at or after `generatedAt` inside the horizon are soft-deleted
  ///    (pinned, ad-hoc, begun, active, paused, completed and skipped
  ///    sessions, and sessions planned before `generatedAt`, are never
  ///    touched);
  /// 4. the proposed sessions are inserted as planned, unpinned sessions with
  ///    new ids and the reasons about each one and its task
  ///    ([encodeReasons]); other sessions are not written;
  /// 5. the outstanding plan-attention reasons are cleared and the time is
  ///    kept ([markAnswered]); a task that still has a session the plan could
  ///    have replaced, past its deadline, keeps its "deadline changed" reason
  ///    ([_stillPastDeadline]); an overdue one only if it already had it;
  /// 6. for a "Plan this week" proposal ([Proposal.weekPlan]) the weekly
  ///    review card is put away for today ([hideReviewCard]).
  ///
  /// A proposal with nothing to place or remove writes only step 5: that is how
  /// "Close" acknowledges it.
  ///
  /// Any error rolls everything back. Nothing is written when a refusal is
  /// thrown.
  Future<PlanAccepted> accept(Proposal proposal) => runWrite(_db, () async {
    if (await dataVersion() != proposal.dataVersion) {
      throw const PlanChangedFailure();
    }

    final now = nowMs(_clock);
    final planned = await sessions.plannedFrom(
      proposal.generatedAtUtcMs,
      windowStartUtcMs: proposal.windowStartUtcMs,
      windowEndUtcMs: proposal.windowEndUtcMs,
    );
    final earliest = proposal.earliestProposedStartUtcMs;
    if ((earliest != null && now > earliest + proposal.startGraceMs) ||
        planned.any((s) => now > s.plannedStart.millisecondsSinceEpoch)) {
      throw const PlanTimePassedFailure();
    }

    final replaced = [
      for (final s in planned)
        if (s.planMayReplace) s.id,
    ];
    await sessions.softDeleteInTransaction(replaced, now);

    final keys = {for (final p in proposal.sessions) p.taskKey};
    final tasks = <String, Task>{};
    for (final chunk in idChunks([...keys])) {
      for (final t in await (_db.selectLive(
        _db.tasks,
      )..where((t) => t.id.isIn(chunk))).get()) {
        tasks[t.id] = taskFromRow(t);
      }
    }

    final inserted = <String>[];
    final ordered = [...proposal.sessions]
      ..sort((a, b) {
        final byStart = a.startUtcMs.compareTo(b.startUtcMs);
        return byStart != 0 ? byStart : a.taskKey.compareTo(b.taskKey);
      });
    for (final p in ordered) {
      final created = await sessions.insertInTransaction(
        NewStudySession(
          taskId: p.taskKey,
          plannedStart: fromEpochMs(p.startUtcMs),
          plannedEnd: fromEpochMs(p.endUtcMs),
          reasons: switch (tasks[p.taskKey]) {
            final task? => encodeReasons(p.reasons, task),
            null => null,
          },
        ),
      );
      inserted.add(created.id);
    }
    // An accepted week plan answers the weekly review. "Close" on one that
    // writes nothing is not an accept.
    if (proposal.weekPlan &&
        (proposal.sessions.isNotEmpty || proposal.diff.removed.isNotEmpty)) {
      await hideReviewCard(_db, _zone.fromInstant(now).date);
    }
    // The new plan accounts for every outstanding reason it could solve.
    await markAnswered(
      _db,
      now,
      outstanding: [
        ...await _stillPastDeadline(
          proposal.generatedAtUtcMs,
          now,
          inserted.toSet(),
        ),
        ...await _lapsedSince(proposal.generatedAtUtcMs, now),
      ],
    );
    return PlanAccepted(
      proposalId: proposal.id,
      acceptedAtUtcMs: now,
      insertedSessionIds: inserted,
      replacedSessionIds: replaced,
    );
  });

  /// Paused and parked sessions the proposal counted as covering their work and
  /// that reached their end before this Accept, with that work still unplanned:
  /// the Accept does not answer them.
  Future<List<AttentionReason>> _lapsedSince(
    int generatedAtUtcMs,
    int nowUtcMs,
  ) async {
    final open = [
      for (final row in await _db.selectLive(_db.tasks).get())
        if (taskFromRow(row) case final task when !task.isCompleted) task,
    ];
    return [
      for (final s in lapsedWithWorkLeft(
        open,
        await sessions.listAll(),
        // An end at this very instant has passed too: it covers nothing.
        nowUtcMs: nowUtcMs + 1,
      ))
        if (s.plannedEnd.millisecondsSinceEpoch > generatedAtUtcMs)
          AttentionReason(AttentionKind.sessionMissed, s.id),
    ];
  }

  /// Read from the rows: open tasks with an upcoming, unpinned, replaceable
  /// session that ends after the deadline and that this Accept neither removed
  /// nor just [inserted]. A week plan leaves sessions after its seven days.
  /// Pinned ones are the student's own choice and are not counted. An overdue
  /// task's sessions are all past its deadline, so it counts only when the
  /// reason was stored before this Accept (the deadline was moved to the past),
  /// never because a shorter plan left some behind. Call before [markAnswered].
  Future<List<AttentionReason>> _stillPastDeadline(
    int fromUtcMs,
    int nowUtcMs,
    Set<String> inserted,
  ) async {
    final stored = (await readAttention(_db)).toSet();
    final deadlines = {
      for (final row in await _db.selectLive(_db.tasks).get())
        if (taskFromRow(row) case final task when !task.isCompleted)
          if (_zone.toInstant(task.deadline) case final deadline
              when deadline >= nowUtcMs ||
                  stored.contains(
                    AttentionReason(AttentionKind.deadlineChanged, task.id),
                  ))
            task.id: deadline,
    };
    return [
      for (final id in {
        for (final s in await sessions.listAll())
          if (s.planMayReplace &&
              !inserted.contains(s.id) &&
              s.plannedStart.millisecondsSinceEpoch >= fromUtcMs &&
              deadlines[s.taskId] != null &&
              s.plannedEnd.millisecondsSinceEpoch > deadlines[s.taskId]!)
            s.taskId,
      })
        AttentionReason(AttentionKind.deadlineChanged, id),
    ];
  }
}
