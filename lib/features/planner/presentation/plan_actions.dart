import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../../availability/domain/availability.dart';
import '../../sessions/application/session_providers.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../application/plan_providers.dart';
import '../application/proposal_review.dart';
import '../domain/upcoming_agenda.dart';

/// Work waits to be planned and there is no study time to put it in.
bool needsStudyTimes(List<StudyWindow> windows, List<TaskListItem> tasks) =>
    !windows.any((w) => w.isEnabled) && tasks.any((i) => !i.task.isCompleted);

/// Builds a plan and opens the Plan tab, where its review appears. Used by the
/// banner on Today, by "Schedule it now?" after saving a task and, with
/// [thisWeek], by the weekly review's "Plan this week" (today..today+6).
/// Taking the router and the container (not a context) lets a snackbar action
/// run it after the page that showed the snackbar is gone.
///
/// "Plan this week" where the Plan tab asks for study times only goes there:
/// that page's "Set study times" is the way on.
Future<void> startPlanning(
  GoRouter router,
  ProviderContainer container, {
  bool thisWeek = false,
}) {
  final review = container.read(proposalReviewProvider.notifier);
  return goToTabRoot(
    router,
    Routes.plan,
    onGo: () {
      if (thisWeek && _planAsksForStudyTimes(container)) {
        review.dismiss();
        return Routes.plan;
      }
      unawaited(review.generate(thisWeek: thisWeek));
      // Going to the Plan root would remove a review route that is already
      // open and look like a Back; its own location keeps the one open page.
      return review.routeOpen ? Routes.planReview : Routes.plan;
    },
  );
}

/// The Plan screen's "When can you study?" state, from what is loaded.
bool _planAsksForStudyTimes(ProviderContainer container) {
  final windows = container.read(studyWindowsProvider).value;
  final tasks = container.read(taskListProvider).value;
  final sessions = container.read(studySessionsProvider).value;
  if (windows == null || tasks == null || sessions == null) return false;
  return needsStudyTimes(windows, tasks) &&
      upcomingAgenda(
        sessions,
        nowUtcMs: container
            .read(clockProvider)
            .now()
            .toUtc()
            .millisecondsSinceEpoch,
        zone: container.read(zoneConverterProvider),
      ).isEmpty;
}
