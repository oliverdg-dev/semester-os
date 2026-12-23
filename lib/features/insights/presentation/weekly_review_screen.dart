import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../planner/application/plan_providers.dart';
import '../../planner/presentation/plan_actions.dart';
import '../../sessions/application/session_providers.dart';
import '../../settings/application/settings_providers.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../application/insights_providers.dart';
import '../domain/insights_figures.dart';
import 'insights_copy.dart';
import 'widgets/figures_clock.dart';
import 'widgets/insight_parts.dart';

/// Below this height the button scrolls with the page: pinned, it would leave
/// next to nothing to read.
const _pinnedRoom = 320.0;

/// The weekly review (UX_FLOWS §8), pushed inside the Plan or Today tab. The
/// last seven days, what is coming up, and "Plan this week", which stays in
/// reach under however long a list.
class WeeklyReviewScreen extends ConsumerWidget {
  const WeeklyReviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DetailScaffold(
      title: ReviewCopy.title,
      body: SafeArea(
        top: false,
        child: FiguresClock(
          child: AsyncValueView<WeeklyReview>(
            value: ref.watch(weeklyReviewProvider),
            goToToday: true,
            onRetry: () {
              ref
                ..invalidate(taskListProvider)
                ..invalidate(studySessionsProvider)
                ..invalidate(planningDefaultsProvider);
            },
            data: (review) => _Review(review),
          ),
        ),
      ),
    );
  }
}

class _Review extends ConsumerWidget {
  const _Review(this.review);

  final WeeklyReview review;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final gutter = pageGutter(context);
    final week = review.lastSevenDays;
    final quiet = ReviewCopy.isQuiet(week);
    final busy = ref.watch(planGeneratingProvider);
    final button = Align(
      alignment: AlignmentDirectional.centerStart,
      child: AppButton.filled(
        label: ReviewCopy.planThisWeek,
        busy: busy,
        onPressed: busy
            ? null
            : () => startPlanning(
                GoRouter.of(context),
                ProviderScope.containerOf(context),
                thisWeek: true,
              ),
      ),
    );
    Widget words(String text) => Text(text, style: theme.textTheme.bodyLarge);
    Widget task(Task t) => TaskDeadlineRow(
      t,
      // A push lands on the current tab's navigator whichever branch names
      // the route, so Today's task form serves the Plan tab too.
      onTap: () =>
          context.pushNamed(Routes.todayTaskEdit, pathParameters: {'id': t.id}),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final pinned = box.maxHeight >= _pinnedRoom;
        final first = quiet
            ? const EmptyState(
                headline: ReviewCopy.quietHeadline,
                message: ReviewCopy.quietMessage,
              )
            : InsightSection(
                header: InsightsCopy.lastSevenHeader,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      words(InsightsCopy.lastSevenSummary(week, headed: true)),
                      const SizedBox(height: Space.xs),
                      Text(
                        InsightsCopy.finishedOnly,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ],
              );
        final page = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            if (!pinned) ...[const SizedBox(height: Space.lg), button],
            // A quiet week with nothing due says so once, not twice.
            if (!quiet || review.comingUp.isNotEmpty)
              InsightSection(
                header: ReviewCopy.comingUpHeader,
                children: [
                  words(ReviewCopy.due(review.comingUp.length)),
                  for (final t in review.comingUp) task(t),
                ],
              ),
            if (review.overdue.isNotEmpty)
              InsightSection(
                header: InsightsCopy.overdue,
                children: [
                  words(InsightsCopy.overdueTasks(review.overdue.length)),
                  for (final t in review.overdue) task(t),
                ],
              ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // As tall as its content, so the button follows a short page and
            // stays put under a long one.
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Space.lg),
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: Space.maxContentWidth,
                    ),
                    child: page,
                  ),
                ),
              ),
            ),
            if (pinned)
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Space.lg),
                child: button,
              ),
          ],
        );
      },
    );
  }
}
