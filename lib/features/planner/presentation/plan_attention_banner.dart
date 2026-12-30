import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/attention_banner.dart';
import '../../sessions/application/session_providers.dart';
import '../../tasks/application/task_providers.dart';
import '../application/plan_attention.dart';
import '../application/plan_providers.dart';
import '../domain/plan_attention.dart';
import 'plan_actions.dart';
import 'plan_copy.dart';

/// "Your plan needs attention" (UX_FLOWS §6): one banner whatever the number of
/// reasons behind it, nothing when there are none. It never changes a session:
/// the action only builds a proposal to review.
///
/// With no plan yet it asks for a first one instead, and with nothing open to
/// plan either it stays out.
///
/// [withAction] is false on the Plan screen, where the persistent "Update plan"
/// button sits right under the banner.
class PlanAttentionBanner extends ConsumerWidget {
  const PlanAttentionBanner({
    super.key,
    required this.nowUtcMs,
    this.withAction = true,
    this.topGap = Space.lg,
    this.firstPlan = true,
  });

  /// The caller's "now", so the wording changes on the same tick as the screen
  /// around it (a plan ends by the clock alone).
  final int nowUtcMs;

  final bool withAction;

  /// False while the screen already says there is no plan, or offers no way to
  /// make one.
  final bool firstPlan;

  /// Space above the banner; none is taken while the banner is hidden.
  final double topGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attention = ref.watch(planAttentionProvider);
    if (!attention.needsAttention) return const SizedBox.shrink();
    final sessions = ref.watch(studySessionsProvider).value;
    final tasks = ref.watch(taskListProvider).value;
    if (sessions == null || tasks == null) return const SizedBox.shrink();
    if (!planBannerShows(
      attention,
      sessions: sessions,
      tasks: [for (final i in tasks) i.task],
      nowUtcMs: nowUtcMs,
      firstPlan: firstPlan,
    )) {
      return const SizedBox.shrink();
    }
    final planned = planExists(sessions, nowUtcMs);
    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: AttentionBanner(
        subject: BannerSubject.planAttention,
        title: planned ? PlanCopy.attentionTitle : PlanCopy.firstPlanTitle,
        message: planned
            ? PlanCopy.attentionMessage
            : PlanCopy.firstPlanMessage,
        actionLabel: !withAction
            ? null
            : planned
            ? PlanCopy.updatePlan
            : PlanCopy.generatePlan,
        onAction: withAction
            ? () => startPlanning(
                GoRouter.of(context),
                ProviderScope.containerOf(context),
              )
            : null,
        busy: ref.watch(planGeneratingProvider),
      ),
    );
  }
}
