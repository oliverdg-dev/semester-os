import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../../core/database/repository_support.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../data/plan_repository.dart';
import '../domain/proposal.dart';
import '../domain/proposal_diff.dart';
import 'scheduler_input_builder.dart';
import 'scheduler_runner.dart';

/// Generates plans and commits accepted ones (ARCHITECTURE §9, UX_FLOWS §6).
///
/// Generation reads the inputs, runs the engine off the UI isolate and returns
/// a [Proposal]; it writes nothing. [accept] commits a proposal in one
/// transaction ([PlanRepository.accept]); rejecting writes nothing, so there
/// is no reject call that touches the database: the screen just drops the
/// proposal. The service itself is safe against a double tap: while one
/// [accept] is committing, a second call (and any later call for the same
/// proposal) does nothing.
class PlanService {
  PlanService({
    required this._repository,
    required this._clock,
    required this._zone,
    required this._config,
    this._runner = runSchedulerInIsolate,
    this._errorLog,
    IdGenerator? ids,
  }) : _ids = ids ?? newId;

  final PlanRepository _repository;
  final Clock _clock;
  final ZoneConverter _zone;
  final sched.SchedulerConfig _config;
  final SchedulerRunner _runner;
  final ErrorLog? _errorLog;
  final IdGenerator _ids;

  final _committing = ValueNotifier<bool>(false);
  final _generating = ValueNotifier<int>(0);
  final _accepted = StreamController<PlanAccepted>.broadcast();
  final _acceptedProposals = <String>{};
  bool _disposed = false;

  /// The engine runner in use ([runSchedulerInIsolate] unless a test swapped
  /// it).
  @visibleForTesting
  SchedulerRunner get runner => _runner;

  /// The engine configuration handed to every run.
  sched.SchedulerConfig get config => _config;

  /// True while an Accept transaction runs. The Accept button binds to it and
  /// is disabled while it is true.
  ValueListenable<bool> get committing => _committing;

  /// Number of generations in progress (the Plan screen shows inline progress
  /// while it is above zero).
  ValueListenable<int> get generating => _generating;

  /// Published after every committed Accept. Notifications re-plan from it
  /// (Phase 7).
  Stream<PlanAccepted> get accepted => _accepted.stream;

  /// Builds a proposal for [horizonStart]..[horizonEnd] (null: the default
  /// horizon, SCHEDULING_ALGORITHM §3; "Plan this week" passes today..today+6).
  /// Reads every input in one transaction, runs the engine in an isolate and
  /// diffs the result against the sessions it would replace. Writes nothing.
  ///
  /// A database failure passes through; anything else that goes wrong while
  /// building the input or running the engine (a bug) becomes
  /// [PlanGenerationFailure] (SEM-PLAN-003).
  Future<Proposal> generate({
    CivilDate? horizonStart,
    CivilDate? horizonEnd,
  }) async {
    _generating.value++;
    try {
      final now = toEpochMs(_clock.now());
      final snapshot = await _repository.snapshot();

      final sched.ScheduleResult result;
      try {
        final input = buildSchedulerInput(
          snapshot,
          nowUtcMs: now,
          zone: sched.OffsetZoneConverter(_zone.offsetAt),
          config: _config,
          horizonStart: horizonStart,
          horizonEnd: horizonEnd,
        );
        result = await _runner(input);
      } on Object catch (_, stack) {
        Error.throwWithStackTrace(const PlanGenerationFailure(), stack);
      }

      final start = CivilDate(
        result.horizonStart.year,
        result.horizonStart.month,
        result.horizonStart.day,
      );
      final end = CivilDate(
        result.horizonEnd.year,
        result.horizonEnd.month,
        result.horizonEnd.day,
      );
      final windowStart = _zone.toInstant(CivilDateTime(start, 0));
      final windowEnd = _zone.toInstant(CivilDateTime(end.addDays(1), 0));

      // The sessions Accept would replace: the same rule as
      // PlanRepository.accept step 3.
      final replaced = [
        for (final s in snapshot.sessions)
          if (s.planMayReplace &&
              s.plannedStart.millisecondsSinceEpoch >= now &&
              s.plannedStart.millisecondsSinceEpoch >= windowStart &&
              s.plannedStart.millisecondsSinceEpoch < windowEnd)
            PlannedSlot.of(s),
      ];

      return Proposal(
        id: _ids(),
        generatedAtUtcMs: now,
        dataVersion: snapshot.dataVersion,
        horizonStart: start,
        horizonEnd: end,
        windowStartUtcMs: windowStart,
        windowEndUtcMs: windowEnd,
        startGraceMs:
            _config.startRoundingMinutes * Duration.millisecondsPerMinute,
        result: result,
        // Only "Plan this week" asks for a horizon of its own.
        weekPlan: horizonStart != null,
        diff: diffProposal(existing: replaced, proposed: result.sessions),
      );
    } finally {
      if (!_disposed) _generating.value--;
    }
  }

  /// The engine's whole-term capacity report over what is stored now, without
  /// making a proposal (Insights, "work beyond available time"). Null when the
  /// engine fails: unknown, never zero. A database failure passes through.
  Future<sched.CapacitySummary?> capacity() async {
    final snapshot = await _repository.snapshot();
    try {
      final input = buildSchedulerInput(
        snapshot,
        nowUtcMs: toEpochMs(_clock.now()),
        zone: sched.OffsetZoneConverter(_zone.offsetAt),
        config: _config,
      );
      return (await _runner(input)).capacity;
    } on Object catch (error) {
      // No stack: code and type are enough.
      _errorLog?.record(error);
      return null;
    }
  }

  /// Commits [proposal] (ARCHITECTURE §9, [PlanRepository.accept]).
  ///
  /// Throws [PlanChangedFailure] (SEM-PLAN-001) when an input changed since it
  /// was generated and [PlanTimePassedFailure] (SEM-PLAN-002) when time passed
  /// a session start; both leave the database untouched, and so does any other
  /// failure (the transaction rolls back). Returns [AcceptIgnored] without
  /// touching anything when another Accept is committing or this proposal was
  /// accepted before. On success the [accepted] event is published.
  Future<AcceptOutcome> accept(Proposal proposal) async {
    // Checked and set before the first await, so two taps in the same event
    // cannot both get through.
    if (_committing.value) {
      return const AcceptIgnored(AcceptIgnoredReason.inFlight);
    }
    if (_acceptedProposals.contains(proposal.id)) {
      return const AcceptIgnored(AcceptIgnoredReason.alreadyAccepted);
    }
    _committing.value = true;
    try {
      final event = await _repository.accept(proposal);
      _acceptedProposals.add(proposal.id);
      if (!_disposed) _accepted.add(event);
      return AcceptCommitted(event);
    } finally {
      if (!_disposed) _committing.value = false;
    }
  }

  void dispose() {
    _disposed = true;
    unawaited(_accepted.close());
    _committing.dispose();
    _generating.dispose();
  }
}
