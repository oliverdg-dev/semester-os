import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show CapacitySummary;

import '../../../../app/router.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/time/civil_time.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/subject_swatch.dart';
import '../../../planner/presentation/plan_copy.dart';
import '../../../tasks/domain/task.dart';
import '../../application/insights_providers.dart';
import '../../domain/insights_figures.dart';
import '../insights_copy.dart';
import 'insight_parts.dart';

/// Words with a subject or task name in them bring their own [spoken] form.
Widget _sentence(BuildContext context, String words, {String? spoken}) => Text(
  words,
  semanticsLabel: spoken ?? spokenDurations(words),
  style: Theme.of(context).textTheme.bodyLarge,
);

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
      rows: [
        if (!empty)
          LayoutBuilder(
            builder: (context, constraints) {
              final inset = isCupertinoPlatform(Theme.of(context).platform)
                  ? Space.lg
                  : 0.0;
              final rows = [
                for (final d in week.days)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: inset,
                      vertical: Space.xs,
                    ),
                    child: Text(
                      InsightsCopy.day(d),
                      semanticsLabel: spokenDurations(InsightsCopy.day(d)),
                      style: context.appText.numericSmall,
                    ),
                  ),
              ];
              // Where the labels cannot fit, the text rows are the chart.
              if (!_labelsFit(context, constraints.maxWidth)) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: rows,
                  ),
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
                _sentence(context, summary),
                // Planned and nothing studied: somewhere to go from here.
                if (week.studiedMinutes == 0 && week.plannedMinutes > 0)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AppButton.text(
                      label: ReviewCopy.title,
                      onPressed: () =>
                          context.pushNamed(Routes.insightsWeeklyReview),
                    ),
                  ),
                if (bars) ...[
                  // The sentence above says it; the values are in text below.
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(top: Space.lg),
                      child: _Chart(week.days, top: top),
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  const Legend([
                    (BarStyle.planned, InsightsCopy.planned),
                    (BarStyle.studied, InsightsCopy.studied),
                  ]),
                  const SizedBox(height: Space.xs),
                  Text(
                    InsightsCopy.mostInDay(top),
                    semanticsLabel: spokenDurations(
                      InsightsCopy.mostInDay(top),
                    ),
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
            _sentence(
              context,
              InsightsCopy.workloadSummary(work),
              spoken: InsightsCopy.workloadSummary(work, spoken: true),
            ),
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
          : math.max(Bar.minExtent, constraints.maxWidth * minutes / of);
      var planned = width(work.scheduledMinutes);
      var unplanned = width(work.unplannedMinutes);
      final gap = planned > 0 && unplanned > 0 ? Space.xxs : 0.0;
      // The longer part gives up what the gap and a minimum added, so the
      // shorter one never shrinks and nothing overflows.
      final over = planned + gap + unplanned - constraints.maxWidth;
      if (over > 0) {
        planned >= unplanned ? planned -= over : unplanned -= over;
      }
      return Row(
        children: [
          Bar(style: BarStyle.planned, width: planned, height: Space.sm),
          SizedBox(width: gap),
          Bar(style: BarStyle.unplanned, width: unplanned, height: Space.sm),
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
    void open(Task t) => context.pushNamed(
      Routes.insightsTaskEdit,
      pathParameters: {'id': t.id},
    );

    return InsightSection(
      header: InsightsCopy.deadlinesHeader,
      rows: [
        if (deadlines.overdue.isNotEmpty)
          Disclosure(
            id: 'overdue',
            title: InsightsCopy.overdue,
            detail: InsightsCopy.overdueTasks(deadlines.overdue.length),
            children: [
              for (final t in deadlines.overdue)
                OverdueRow(
                  t,
                  today: today,
                  indent: Space.lg,
                  onTap: () => open(t),
                ),
            ],
          ),
        for (final week in deadlines.weeks)
          Disclosure(
            id: week.firstDay.toIso(),
            title: InsightsCopy.week(week, today),
            detail: InsightsCopy.deadlines(week.count),
            children: [
              for (final t in week.tasks)
                TaskDeadlineRow(t, indent: Space.lg, onTap: () => open(t)),
            ],
          ),
      ],
      children: [
        _sentence(context, InsightsCopy.deadlineSummary(deadlines, today)),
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
        _sentence(context, InsightsCopy.estimateFinding(estimates)),
        for (final e in estimates)
          Semantics(
            container: true,
            label: InsightsCopy.estimateLabel(e),
            excludeSemantics: true,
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

/// Minutes beyond the study time there is, or null while that is unknown.
int? shortfallOf(AsyncValue<CapacitySummary?> capacity) =>
    capacity.hasError ? null : capacity.value?.shortfallMinutes;

/// Work with no session, and work beyond the study time there is. The second
/// comes from the engine and has its own states. Its result is announced once
/// when it arrives after "Checking" or "Retry".
class UnplannedSection extends ConsumerStatefulWidget {
  const UnplannedSection({
    super.key,
    required this.tasks,
    required this.minutes,
  });

  final int tasks;
  final int minutes;

  @override
  ConsumerState<UnplannedSection> createState() => _UnplannedState();
}

class _UnplannedState extends ConsumerState<UnplannedSection> {
  bool _retrying = false;

  /// The first answer is still to come. An engine that throws is tried once
  /// more before it has said anything.
  bool _awaiting = false;

  /// A result has arrived that was waited for.
  bool _arrived = false;

  final _retryFocus = FocusNode();
  final _openPlanFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    final capacity = ref.read(capacityProvider);
    // A recheck that already has an answer is not waited for.
    _awaiting = capacity.isLoading && !capacity.hasValue;
  }

  @override
  void dispose() {
    _retryFocus.dispose();
    _openPlanFocus.dispose();
    super.dispose();
  }

  /// "Your open work fits" beside work that is not planned reads as a
  /// contradiction.
  bool _hidden(String words) => words == InsightsCopy.fits && widget.tasks > 0;

  String _words(AsyncValue<CapacitySummary?> capacity) {
    if (!capacity.hasValue && !capacity.hasError ||
        (_awaiting || _retrying) && capacity.isLoading) {
      return InsightsCopy.checking;
    }
    // A recheck keeps the last answer on screen.
    final short = shortfallOf(capacity);
    return short == null
        ? InsightsCopy.unknownCapacity
        : InsightsCopy.shortfall(short);
  }

  void _announce(
    AsyncValue<CapacitySummary?>? before,
    AsyncValue<CapacitySummary?> now,
  ) {
    // Retry goes once there is an answer: hand its focus on, or it is lost.
    if (!now.isLoading && shortfallOf(now) != null && _retryFocus.hasFocus) {
      _openPlanFocus.requestFocus();
    }
    if (now.isLoading || !(_awaiting || _retrying)) return;
    setState(() {
      _awaiting = false;
      _retrying = false;
      _arrived = true;
    });
    // Android reads the live region; iOS needs telling.
    if (isCupertinoPlatform(Theme.of(context).platform) &&
        !_hidden(_words(now))) {
      SemanticsService.sendAnnouncement(
        View.of(context),
        spokenDurations(_words(now)),
        Directionality.of(context),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(capacityProvider, _announce);
    final capacity = ref.watch(capacityProvider);
    final words = _words(capacity);
    final short = words == InsightsCopy.checking ? null : shortfallOf(capacity);
    final behind = (short ?? 0) > 0;
    return InsightSection(
      header: InsightsCopy.unscheduledHeader,
      children: [
        _sentence(
          context,
          InsightsCopy.unscheduled(widget.tasks, widget.minutes),
        ),
        // No child at all when hidden: it would leave an empty row.
        if (!_hidden(words) || _retrying)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_hidden(words))
                Semantics(
                  container: true,
                  liveRegion:
                      _arrived &&
                      !isCupertinoPlatform(Theme.of(context).platform),
                  child: behind
                      ? CapacityLine(short!)
                      : _sentence(context, words),
                ),
              // Stays while it retries, ignoring presses: taken away, it would
              // drop keyboard focus.
              if (words == InsightsCopy.unknownCapacity || _retrying)
                AppButton.text(
                  focusNode: _retryFocus,
                  label: InsightsCopy.retry,
                  onPressed: () {
                    if (_retrying) return;
                    setState(() {
                      _retrying = true;
                      _arrived = false;
                    });
                    ref.invalidate(insightsDataVersionProvider);
                    ref.invalidate(capacityProvider);
                  },
                ),
            ],
          ),
        Wrap(
          spacing: Space.lg,
          runSpacing: Space.sm,
          children: [
            // Keyed: the first button must not take the other one's focus.
            if (behind)
              AppButton.text(
                key: const ValueKey('add study time'),
                label: PlanCopy.addStudyTime,
                onPressed: () =>
                    context.pushNamed(Routes.studyTimesHere(context)),
              ),
            AppButton.text(
              key: const ValueKey('open plan'),
              focusNode: _openPlanFocus,
              label: InsightsCopy.openPlan,
              onPressed: () => goToTabRoot(GoRouter.of(context), Routes.plan),
            ),
          ],
        ),
      ],
    );
  }
}
