import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../application/proposal_review.dart';
import 'plan_copy.dart';
import 'proposal_review_body.dart';

/// The proposal review as a full-screen route (compact and medium windows).
///
/// Leaving it by Back, the chevron or the edge swipe drops the proposal and
/// writes nothing. It closes itself when the proposal is gone (accepted or
/// rejected) and when the window grows to the expanded class, where the Plan
/// screen shows the same proposal as a side panel; that close keeps the
/// proposal.
class ProposalReviewScreen extends ConsumerStatefulWidget {
  const ProposalReviewScreen({super.key});

  @override
  ConsumerState<ProposalReviewScreen> createState() =>
      _ProposalReviewScreenState();
}

class _ProposalReviewScreenState extends ConsumerState<ProposalReviewScreen> {
  late final ProposalReviewController _controller;
  bool _closing = false;
  bool _handingOver = false;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(proposalReviewProvider.notifier)..routeOpen = true;
  }

  @override
  void dispose() {
    _controller.routeOpen = false;
    super.dispose();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.of(context).pop();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final has = ref.watch(
      proposalReviewProvider.select((state) => state.hasProposal),
    );
    final expanded =
        WidthClass.ofSize(MediaQuery.sizeOf(context)) == WidthClass.expanded;
    if (!has) {
      _close();
    } else if (expanded) {
      _handingOver = true;
      _close();
    }
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_handingOver) _controller.dismiss();
      },
      child: const DetailScaffold(
        title: PlanCopy.reviewTitle,
        // Clear of side insets (the side panel has its own).
        body: SafeArea(top: false, bottom: false, child: ProposalReviewBody()),
      ),
    );
  }
}

/// The proposal review next to the plan (expanded windows).
class ProposalSidePanel extends StatelessWidget {
  const ProposalSidePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        left: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                pageGutter(context),
                Space.lg,
                pageGutter(context),
                0,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  PlanCopy.reviewTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ),
            const Expanded(child: ProposalReviewBody()),
          ],
        ),
      ),
    );
  }
}
