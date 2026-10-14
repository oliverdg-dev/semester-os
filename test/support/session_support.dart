import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/application/session_service.dart';

import 'plan_harness.dart';

/// Records what the session service reports, with the same "each reason once"
/// rule as the real banner state.
class RecordingAttention implements AttentionSink {
  final reasons = <AttentionReason>[];

  /// Every call, duplicates included.
  final calls = <AttentionReason>[];

  @override
  bool raise(AttentionKind kind, [String? subjectId]) {
    final reason = AttentionReason(kind, subjectId);
    calls.add(reason);
    if (reasons.contains(reason)) return false;
    reasons.add(reason);
    return true;
  }

  List<AttentionKind> get kinds => [for (final r in reasons) r.kind];
}

/// A [SessionService] on the harness's repositories, clock and zone.
SessionService sessionServiceFor(PlanHarness h, AttentionSink attention) =>
    SessionService(
      sessions: h.sessions,
      availability: h.availability,
      tasks: h.tasks,
      settings: h.settings,
      scheduling: h.scheduling,
      clock: h.clock,
      zone: h.zone,
      attention: attention,
    );
