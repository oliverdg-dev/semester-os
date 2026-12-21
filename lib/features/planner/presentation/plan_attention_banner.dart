import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/attention_banner.dart';
import '../application/plan_attention.dart';
import '../application/plan_providers.dart';
import 'plan_actions.dart';
import 'plan_copy.dart';

/// "Your plan needs attention" (UX_FLOWS §6): one banner whatever the number of
/// reasons behind it, nothing when there are none. It never changes a session:
/// the action only builds a proposal to review.
///
/// [withAction] is false on the Plan screen, where the persistent "Update plan"
/// button sits right under the banner.
class PlanAttentionBanner extends ConsumerWidget {
  const PlanAttentionBanner({
    super.key,
    this.withAction = true,
    this.topGap = Space.lg,
  });

  final bool withAction;

  /// Space above the banner; none is taken while the banner is hidden.
  final double topGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(planAttentionProvider).needsAttention) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: AttentionBanner(
        title: PlanCopy.attentionTitle,
        message: PlanCopy.attentionMessage,
        actionLabel: withAction ? PlanCopy.updatePlan : null,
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
