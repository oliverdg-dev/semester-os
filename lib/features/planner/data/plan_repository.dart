import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/errors/failure.dart';
import '../../availability/data/availability_repository.dart';
import '../../sessions/data/study_session_repository.dart';
import '../../sessions/domain/study_session.dart';
import '../../tasks/data/task_repository.dart';
import '../../tasks/domain/task.dart';
import '../domain/plan_snapshot.dart';
import '../domain/proposal.dart';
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
    required this.sessions,
    required this.availability,
    required this.settings,
  });

  final AppDatabase _db;
  final Clock _clock;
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
  ///    kept ([markAnswered]).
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
    // The new plan accounts for every outstanding reason.
    await markAnswered(_db, now);
    return PlanAccepted(
      proposalId: proposal.id,
      acceptedAtUtcMs: now,
      insertedSessionIds: inserted,
      replacedSessionIds: replaced,
    );
  });
}
