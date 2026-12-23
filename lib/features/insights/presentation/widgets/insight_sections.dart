import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/time/civil_time.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/subject_swatch.dart';
import '../../../tasks/domain/task.dart';
import '../../application/insights_providers.dart';
import '../../domain/insights_figures.dart';
import '../insights_copy.dart';
import 'insight_parts.dart';

Widget _sentence(BuildContext context, String words) =>
    Text(words, style: Theme.of(context).textTheme.bodyLarge);

/// Planned against studied, seven paired bars.
class LastSevenSection extends StatelessWidget {
  const LastSevenSection(this.week, {super.key});

  final LastSevenDays week;

  static const chartHeight = 112.0;
  static const barWidth = 10.0;

  @override
  Widget build(BuildContext context) {
    final summary = InsightsCopy.lastSevenSummary(week);
    final empty = week.plannedMinutes == 0 && week.studiedMinutes == 0;
    return InsightSection(
      header: InsightsCopy.lastSevenHeader,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final theme = Theme.of(context);
            final bars = !empty && _labelsFit(context, constraints.maxWidth);
            final top = week.days.fold(
              1,
              (m, d) => math.max(m, math.max(d.planned, d.studied)),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The summary is the chart's label: one node, read once.
                Semantics(
                  container: true,
                  label: summary,
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sentence(context, summary),
                      if (bars) ...[
                        const SizedBox(height: Space.lg),
                        _Chart(week.days, top: top),
                      ],
                    ],
                  ),
                ),
                if (bars) ...[
                  const SizedBox(height: Space.sm),
                  const Legend([
                    (BarStyle.studied, InsightsCopy.studied),
                    (BarStyle.planned, InsightsCopy.planned),
                  ]),
                  const SizedBox(height: Space.xs),
                  Text(
                    InsightsCopy.tallest(top),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: Space.xs),
                Text(
                  InsightsCopy.finishedOnly,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            );
          },
        ),
        if (!empty)
          LayoutBuilder(
            builder: (context, constraints) {
              final rows = [
                for (final d in week.days)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.xs),
                    child: Text(
                      InsightsCopy.day(d),
                      style: context.appText.numericSmall,
                    ),
                  ),
              ];
              // Where the labels cannot fit, the text rows are the chart.
              if (!_labelsFit(context, constraints.maxWidth)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: rows,
                );
              }
              return Disclosure(
                id: 'daily',
                title: InsightsCopy.dailyValues,
                detail: null,
                children: rows,
              );
            },
          ),
      ],
    );
  }

  /// Whether a weekday name fits under its seventh of [width] at this text
  /// size.
  bool _labelsFit(BuildContext context, double width) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    );
    var widest = 0.0;
    for (final d in week.days) {
      for (final label in _Chart.labels(d.date)) {
        painter.text = TextSpan(
          text: label,
          style: Theme.of(context).textTheme.labelMedium,
        );
        painter.layout();
        widest = math.max(widest, painter.width);
      }
    }
    painter.dispose();
    return widest + Space.xs <= width / week.days.length;
  }
}

class _Chart extends StatelessWidget {
  const _Chart(this.days, {required this.top});

  final List<DayMinutes> days;
  final int top;

  /// "Mon" and "12 Oct" halves of [formatCivilDate].
  static List<String> labels(CivilDate date) {
    final words = formatCivilDate(date).split(' ');
    return [words.first, words[1]];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Any time at all stays visible beside a hundred hours.
    double height(int minutes) => minutes == 0
        ? 0
        : math.max(Bar.minExtent, LastSevenSection.chartHeight * minutes / top);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final d in days)
          Expanded(
            child: Column(
              children: [
                Container(
                  // The baseline takes one of these.
                  height: LastSevenSection.chartHeight + 1,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Bar(
                        key: ValueKey('planned ${d.date.toIso()}'),
                        style: BarStyle.planned,
                        width: LastSevenSection.barWidth,
                        height: height(d.planned),
                      ),
                      const SizedBox(width: Space.xxs),
                      Bar(
                        key: ValueKey('studied ${d.date.toIso()}'),
                        style: BarStyle.studied,
                        width: LastSevenSection.barWidth,
                        height: height(d.studied),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.xs),
                for (final label in labels(d.date))
                  Text(label, style: theme.textTheme.labelMedium),
              ],
            ),
          ),
      ],
    );
  }
}

/// Work ahead per subject, one horizontal bar each.
class WorkloadSection extends StatelessWidget {
  const WorkloadSection(this.work, {super.key});

  final List<SubjectWorkload> work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InsightSection(
      header: InsightsCopy.workloadHeader,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sentence(context, InsightsCopy.workloadSummary(work)),
            if (work.isNotEmpty) ...[
              const SizedBox(height: Space.sm),
              Legend([
                if (work.any((w) => w.scheduledMinutes > 0))
                  (BarStyle.planned, InsightsCopy.planned),
                if (work.any((w) => w.unplannedMinutes > 0))
                  (BarStyle.unplanned, InsightsCopy.unplanned),
              ]),
            ],
          ],
        ),
        for (final w in work)
          Semantics(
            container: true,
            label: InsightsCopy.subjectLabel(w),
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The total drops under the name when both do not fit.
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: Space.sm,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (w.subject case final subject?) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: Space.xs),
                            child: SubjectSwatch(
                              colorIndex: subject.colorIndex,
                            ),
                          ),
                          const SizedBox(width: Space.sm),
                        ],
                        Flexible(
                          child: Text(
                            InsightsCopy.subjectName(w),
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      InsightsCopy.minutes(w.totalMinutes),
                      style: context.appText.numeric,
                    ),
                  ],
                ),
                const SizedBox(height: Space.xs),
                // The first row is the largest: every bar is a share of it.
                _SplitBar(w, of: work.first.totalMinutes),
                const SizedBox(height: Space.xs),
                Text(
                  InsightsCopy.subjectValues(w),
                  style: context.appText.numericSmall,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SplitBar extends StatelessWidget {
  const _SplitBar(this.work, {required this.of});

  final SubjectWorkload work;
  final int of;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      double width(int minutes) => minutes == 0
          ? 0
          : math.max(Bar.minExtent, constraints.maxWidth * minutes / of - 1);
      return Row(
        children: [
          Bar(
            style: BarStyle.planned,
            width: width(work.scheduledMinutes),
            height: Space.sm,
          ),
          if (work.scheduledMinutes > 0 && work.unplannedMinutes > 0)
            const SizedBox(width: Space.xxs),
          Flexible(
            child: Bar(
              style: BarStyle.unplanned,
              width: width(work.unplannedMinutes),
              height: Space.sm,
            ),
          ),
        ],
      );
    },
  );
}

/// Open deadlines by week, overdue ones first and apart.
class DeadlinesSection extends StatelessWidget {
  const DeadlinesSection(this.deadlines, {super.key, required this.today});

  final DeadlineConcentration deadlines;
  final CivilDate today;

  @override
  Widget build(BuildContext context) {
    Widget task(Task t) => TapRow(
      label: '${t.title}, ${formatDue(t.deadline)}',
      onTap: () => context.pushNamed(
        Routes.insightsTaskEdit,
        pathParameters: {'id': t.id},
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: Space.lg,
          top: Space.xs,
          bottom: Space.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t.title, style: Theme.of(context).textTheme.bodyLarge),
            Text(formatDue(t.deadline), style: context.appText.numericSmall),
          ],
        ),
      ),
    );

    return InsightSection(
      header: InsightsCopy.deadlinesHeader,
      children: [
        _sentence(context, InsightsCopy.deadlineSummary(deadlines, today)),
        if (deadlines.overdue.isNotEmpty)
          Disclosure(
            id: 'overdue',
            title: InsightsCopy.overdue,
            detail: InsightsCopy.overdueTasks(deadlines.overdue.length),
            children: [for (final t in deadlines.overdue) task(t)],
          ),
        for (final week in deadlines.weeks)
          Disclosure(
            id: week.firstDay.toIso(),
            title: InsightsCopy.week(week, today),
            detail: InsightsCopy.deadlines(week.count),
            children: [for (final t in week.tasks) task(t)],
          ),
      ],
    );
  }
}

/// Estimated against studied time per type, in plain text.
class EstimatesSection extends StatelessWidget {
  const EstimatesSection(this.estimates, {super.key});

  final List<TypeEstimate> estimates;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InsightSection(
      header: InsightsCopy.estimatesHeader,
      children: [
        _sentence(
          context,
          estimates.isEmpty
              ? InsightsCopy.noEstimates
              : InsightsCopy.estimatesIntro,
        ),
        for (final e in estimates)
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  InsightsCopy.typePlural(e.type),
                  style: theme.textTheme.bodyLarge,
                ),
                Text(
                  InsightsCopy.estimate(e),
                  style: context.appText.numericSmall,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Work with no session, and work beyond the study time there is. The second
/// comes from the engine and has its own states.
class UnplannedSection extends ConsumerWidget {
  const UnplannedSection({
    super.key,
    required this.tasks,
    required this.minutes,
  });

  final int tasks;
  final int minutes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capacity = ref.watch(capacityProvider);
    // A recheck keeps the last answer on screen.
    final summary = capacity.hasError ? null : capacity.value;
    final checking = !capacity.hasValue && !capacity.hasError;
    final unknown = !checking && summary == null;
    return InsightSection(
      header: InsightsCopy.unscheduledHeader,
      children: [
        _sentence(context, InsightsCopy.unscheduled(tasks, minutes)),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sentence(
              context,
              checking
                  ? InsightsCopy.checking
                  : unknown
                  ? InsightsCopy.unknownCapacity
                  : InsightsCopy.shortfall(summary!.shortfallMinutes),
            ),
            if (unknown)
              AppButton.text(
                label: InsightsCopy.retry,
                onPressed: () {
                  ref.invalidate(insightsDataVersionProvider);
                  ref.invalidate(capacityProvider);
                },
              ),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppButton.text(
            label: InsightsCopy.openPlan,
            onPressed: () => goToTabRoot(GoRouter.of(context), Routes.plan),
          ),
        ),
      ],
    );
  }
}
