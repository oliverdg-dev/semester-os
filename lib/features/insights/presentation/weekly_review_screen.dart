import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/reading_width_sliver.dart';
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
import 'widgets/insight_sections.dart' show shortfallOf;

/// Below this height (at text size 1.0, more with larger text) the action
/// scrolls with the page: pinned, it would leave next to nothing to read.
const _pinnedRoom = 320.0;

/// The weekly review (UX_FLOWS §8), pushed inside the tab it was opened from.
/// The last seven days, what is coming up, and "Plan this week", which stays
/// in reach under however long a list. Expanded windows show two columns, each
/// scrolling on its own, so the action needs no pinning there.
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
    final today = week.days.last.date;
    final quiet = ReviewCopy.isQuiet(week);
    final busy = ref.watch(planGeneratingProvider);
    final short = shortfallOf(ref.watch(capacityProvider)) ?? 0;
    // The engine's answer may come late, change or go: it sits on the side of
    // the button that is free to move, so the button never does. Above it in
    // the bar pinned to the bottom, under it everywhere else.
    Widget action({required bool pinned}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pinned && short > 0) ...[
          CapacityLine(short),
          const SizedBox(height: Space.sm),
        ],
        Text(ReviewCopy.planDates(today), style: theme.textTheme.bodySmall),
        const SizedBox(height: Space.sm),
        AppButton.filled(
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
        if (!pinned && short > 0) ...[
          const SizedBox(height: Space.sm),
          CapacityLine(short),
        ],
      ],
    );
    Widget words(String text) => Text(
      text,
      semanticsLabel: spokenDurations(text),
      style: theme.textTheme.bodyLarge,
    );
    // A push lands on the current tab's navigator whichever branch names the
    // route, so Today's task form serves the other tabs too.
    void open(Task t) =>
        context.pushNamed(Routes.todayTaskEdit, pathParameters: {'id': t.id});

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
    final lists = <Widget>[
      // A quiet week with nothing due says so once, not twice.
      if (!quiet || review.comingUp.isNotEmpty)
        SliverInsightSection(
          header: ReviewCopy.comingUpHeader,
          lead: words(ReviewCopy.due(review.comingUp.length)),
          count: review.comingUp.length,
          row: (i) {
            final t = review.comingUp[i];
            return TaskDeadlineRow(t, onTap: () => open(t));
          },
        ),
      if (review.overdue.isNotEmpty)
        SliverInsightSection(
          header: InsightsCopy.overdue,
          lead: words(InsightsCopy.overdueSentence(review.overdue.length)),
          count: review.overdue.length,
          row: (i) {
            final t = review.overdue[i];
            return OverdueRow(t, today: today, onTap: () => open(t));
          },
        ),
    ];

    Widget column(Widget child) => Expanded(
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: FocusTraversalGroup(child: child),
      ),
    );

    if (lists.isNotEmpty &&
        WidthClass.ofSize(MediaQuery.sizeOf(context)) == WidthClass.expanded) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: Space.maxContentWidth * 3 / 2,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                column(
                  SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.only(bottom: Space.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        first,
                        const SizedBox(height: Space.lg),
                        action(pinned: false),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: Space.xl),
                column(
                  CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.only(bottom: Space.lg),
                        sliver: SliverMainAxisGroup(slivers: lists),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
    return LayoutBuilder(
      builder: (context, box) {
        // An expanded window is here only with nothing to list: pinned, the
        // button would sit alone at the foot of an empty screen.
        final pinned =
            box.maxHeight >= _pinnedRoom * scale &&
            WidthClass.ofSize(MediaQuery.sizeOf(context)) !=
                WidthClass.expanded;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Space.lg),
                    sliver: SliverReadingWidth(
                      maxExtent: Space.maxContentWidth,
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                first,
                                if (!pinned) ...[
                                  const SizedBox(height: Space.lg),
                                  action(pinned: false),
                                ],
                              ],
                            ),
                          ),
                          ...lists,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (pinned)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: theme.colorScheme.outlineVariant),
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    Space.sm,
                    gutter,
                    Space.lg,
                  ),
                  child: action(pinned: true),
                ),
              ),
          ],
        );
      },
    );
  }
}
