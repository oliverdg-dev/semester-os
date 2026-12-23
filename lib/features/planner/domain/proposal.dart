import 'package:semester_scheduler/semester_scheduler.dart'
    as sched
    show ProposedSession, ScheduleResult;

import '../../../core/time/civil_time.dart';
import 'proposal_diff.dart';

/// A generated plan waiting for the student's decision (ARCHITECTURE §9).
/// Nothing in it has been written: accepting it replaces the planned sessions
/// in [diff] with the proposed ones, in one transaction.
final class Proposal {
  const Proposal({
    required this.id,
    required this.generatedAtUtcMs,
    required this.dataVersion,
    required this.horizonStart,
    required this.horizonEnd,
    required this.windowStartUtcMs,
    required this.windowEndUtcMs,
    required this.startGraceMs,
    required this.result,
    required this.diff,
    this.weekPlan = false,
  });

  /// Identifies this proposal in memory (a second Accept of the same one is a
  /// no-op). Never stored.
  final String id;

  /// Made by "Plan this week" (today..today+6): accepting it also puts the
  /// weekly review card away.
  final bool weekPlan;

  /// The instant `now` was read for the engine; sessions that start before it
  /// are history and are never replaced.
  final int generatedAtUtcMs;

  /// `data_version.value` the inputs were read at.
  final int dataVersion;

  /// The horizon actually planned (inclusive civil dates).
  final CivilDate horizonStart;
  final CivilDate horizonEnd;

  /// The horizon as instants in the zone the plan was made in:
  /// `[windowStartUtcMs, windowEndUtcMs)`. Fixed at generation, so a time-zone
  /// change before Accept cannot change which sessions are replaced.
  final int windowStartUtcMs;
  final int windowEndUtcMs;

  /// How long after the first proposed start Accept is still allowed:
  /// `SchedulerConfig.startRoundingMinutes` in milliseconds, taken at
  /// generation. A plan made while study time is open starts at "now rounded
  /// up", so without it the proposal would be stale a moment after it appears.
  /// It applies to proposed sessions only; an existing planned session whose
  /// start has passed refuses at once.
  final int startGraceMs;

  /// What the engine returned: sessions without ids, unscheduled work,
  /// warnings and capacity.
  final sched.ScheduleResult result;

  /// Added, moved and removed sessions against what is planned now.
  final ProposalDiff diff;

  List<sched.ProposedSession> get sessions => result.sessions;

  /// Start of the first proposed session, or null for an empty proposal.
  int? get earliestProposedStartUtcMs {
    int? earliest;
    for (final s in result.sessions) {
      if (earliest == null || s.startUtcMs < earliest) earliest = s.startUtcMs;
    }
    return earliest;
  }
}

/// What Accept did: published on `PlanService.accepted` after the transaction
/// committed (the notification service re-plans from it, Phase 7).
final class PlanAccepted {
  const PlanAccepted({
    required this.proposalId,
    required this.acceptedAtUtcMs,
    required this.insertedSessionIds,
    required this.replacedSessionIds,
  });

  final String proposalId;
  final int acceptedAtUtcMs;

  /// Ids of the new planned sessions, in start order.
  final List<String> insertedSessionIds;

  /// Ids of the planned sessions that were soft-deleted.
  final List<String> replacedSessionIds;
}

/// Why an Accept call did nothing (no error: the plan is simply not touched).
enum AcceptIgnoredReason {
  /// Another Accept is still committing (a double tap).
  inFlight,

  /// This proposal was already accepted.
  alreadyAccepted,
}

/// Result of `PlanService.accept`: committed, or ignored. A refusal is not a
/// result but a [PlanChangedFailure] or [PlanTimePassedFailure] (the "Your plan
/// changed. Regenerate?" message).
sealed class AcceptOutcome {
  const AcceptOutcome();
}

final class AcceptCommitted extends AcceptOutcome {
  const AcceptCommitted(this.event);
  final PlanAccepted event;
}

final class AcceptIgnored extends AcceptOutcome {
  const AcceptIgnored(this.reason);
  final AcceptIgnoredReason reason;
}
