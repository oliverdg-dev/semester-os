import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../sessions/application/session_providers.dart';
import '../../settings/application/settings_providers.dart';
import '../../tasks/application/task_providers.dart';
import '../application/insights_providers.dart';
import '../domain/insights_figures.dart';
import 'insights_copy.dart';
import 'widgets/estimate_suggestion.dart';
import 'widgets/figures_clock.dart';
import 'widgets/insight_sections.dart';

/// Insights (UX_FLOWS §9). Every number comes from the insights providers.
/// Nothing animates.
class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PageScaffold(
      title: InsightsCopy.title,
      fullWidth: true,
      body: FiguresClock(
        child: AsyncValueView<InsightsFigures>(
          value: ref.watch(insightsProvider),
          goToToday: true,
          onRetry: () {
            ref
              ..invalidate(taskListProvider)
              ..invalidate(studySessionsProvider)
              ..invalidate(planningDefaultsProvider);
          },
          data: (figures) => figures.hasStudied
              ? _figures(context, figures)
              : EmptyState(
                  headline: InsightsCopy.emptyHeadline,
                  message: InsightsCopy.emptyMessage,
                  actionLabel: InsightsCopy.goToToday,
                  onAction: () =>
                      goToTabRoot(GoRouter.of(context), Routes.today),
                ),
        ),
      ),
    );
  }

  /// One section as a group of its own, read and tabbed through whole before
  /// the next: side by side, their lines would otherwise interleave.
  Widget _group(Widget section) => Semantics(
    container: true,
    explicitChildNodes: true,
    child: FocusTraversalGroup(child: section),
  );

  Widget _figures(BuildContext context, InsightsFigures f) {
    final sections = <Widget>[
      LastSevenSection(f.lastSevenDays),
      WorkloadSection(f.workload),
      DeadlinesSection(f.deadlines, today: f.lastSevenDays.days.last.date),
      EstimatesSection(f.estimates),
      UnplannedSection(
        tasks: f.unscheduled.length,
        minutes: f.unscheduledMinutes,
      ),
    ];
    // At most this many columns, none narrower than the second number at 1.0
    // text size.
    final (most, narrowest) = switch (WidthClass.ofSize(
      MediaQuery.sizeOf(context),
    )) {
      WidthClass.compact => (1, 0.0),
      WidthClass.medium => (2, 220.0),
      WidthClass.expanded => (3, 270.0),
    };
    final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = most == 1
            ? 1
            : (constraints.maxWidth / (narrowest * scale)).floor().clamp(
                1,
                most,
              );
        // Rows, not columns that flow: the reading order stays 1 to 5.
        return Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: columns == 1
                  ? Space.maxContentWidth
                  : columns * Space.maxContentWidth / 2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _group(const EstimateSuggestionSlot()),
                for (var i = 0; i < sections.length; i += columns)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var c = 0; c < columns; c++) ...[
                        if (c > 0) const SizedBox(width: Space.xl),
                        Expanded(
                          child: i + c < sections.length
                              ? _group(sections[i + c])
                              : const SizedBox(),
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
