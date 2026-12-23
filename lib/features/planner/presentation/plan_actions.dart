import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../application/proposal_review.dart';

/// Builds a plan and opens the Plan tab, where its review appears. Used by the
/// banner on Today and by "Schedule it now?" after saving a task. Taking the
/// router and the container (not a context) lets a snackbar action run it
/// after the page that showed the snackbar is gone.
Future<void> startPlanning(GoRouter router, ProviderContainer container) {
  final review = container.read(proposalReviewProvider.notifier);
  return goToTabRoot(
    router,
    Routes.plan,
    onGo: () {
      unawaited(review.generate(thisWeek: false));
      // Going to the Plan root would remove a review route that is already
      // open and look like a Back; its own location keeps the one open page.
      return review.routeOpen ? Routes.planReview : Routes.plan;
    },
  );
}
