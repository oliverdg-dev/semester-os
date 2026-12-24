import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
    final value = ref.watch(insightsProvider);
    final figures = value.when(
      data: (f) => f.hasStudied ? f : null,
      error: (_, _) => null,
      loading: () => null,
    );
    return PageScaffold.list(
      title: InsightsCopy.title,
      fullWidth: true,
      // The page is the header and the figures sliver: no list of its own.
      itemCount: 0,
      itemBuilder: (_, _) => const SizedBox.shrink(),
      header: FiguresClock(
        child: AsyncValueView<InsightsFigures>(
          value: value,
          goToToday: true,
          gutter: false,
          onRetry: () {
            ref
              ..invalidate(taskListProvider)
              ..invalidate(studySessionsProvider)
              ..invalidate(planningDefaultsProvider);
          },
          data: (f) => f.hasStudied
              ? _Capped(_group(const EstimateSuggestionSlot()))
              : EmptyState(
                  headline: InsightsCopy.emptyHeadline,
                  message: InsightsCopy.emptyMessage,
                  actionLabel: InsightsCopy.goToToday,
                  onAction: () =>
                      goToTabRoot(GoRouter.of(context), Routes.today),
                ),
        ),
      ),
      sliver: figures == null ? null : _Figures(figures),
    );
  }
}

/// One section as a group of its own, read and tabbed through whole before
/// the next: side by side, their lines would otherwise interleave.
Widget _group(Widget section) => Semantics(
  container: true,
  explicitChildNodes: true,
  child: FocusTraversalGroup(child: section),
);

/// At most this many columns, none narrower than the second number at 1.0
/// text size.
(int, double) _columnRule(BuildContext context) =>
    switch (WidthClass.ofSize(MediaQuery.sizeOf(context))) {
      WidthClass.compact => (1, 0.0),
      WidthClass.medium => (2, 220.0),
      WidthClass.expanded => (3, 270.0),
    };

/// What spans the columns, no wider than they can get together.
class _Capped extends StatelessWidget {
  const _Capped(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.topStart,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: _columnRule(context).$1 == 3
            ? Space.maxContentWidth * 3 / 2
            : Space.maxContentWidth,
      ),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class _Figures extends ConsumerStatefulWidget {
  const _Figures(this.figures);

  final InsightsFigures figures;

  @override
  ConsumerState<_Figures> createState() => _FiguresState();
}

class _FiguresState extends ConsumerState<_Figures> {
  /// The section moves to the top while work is beyond the study time; the key
  /// takes its state and focus along.
  final _unplanned = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final f = widget.figures;
    final behind = (shortfallOf(ref.watch(capacityProvider)) ?? 0) > 0;
    final unplanned = KeyedSubtree(
      key: _unplanned,
      child: _group(
        UnplannedSection(
          tasks: f.unscheduled.length,
          minutes: f.unscheduledMinutes,
        ),
      ),
    );
    final sections = <Widget>[
      _group(LastSevenSection(f.lastSevenDays)),
      _group(WorkloadSection(f.workload)),
      _group(
        DeadlinesSection(f.deadlines, today: f.lastSevenDays.days.last.date),
      ),
      _group(EstimatesSection(f.estimates)),
      if (!behind) unplanned,
    ];
    final (most, narrowest) = _columnRule(context);
    final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
    return SliverMainAxisGroup(
      slivers: [
        _AnchoredSliver(
          child: behind ? _Capped(unplanned) : const SizedBox.shrink(),
        ),
        SliverToBoxAdapter(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = most == 1
                  ? 1
                  : (constraints.maxWidth / (narrowest * scale)).floor().clamp(
                      1,
                      most,
                    );
              final width = math.min(
                constraints.maxWidth,
                columns == 1
                    ? Space.maxContentWidth
                    : columns * Space.maxContentWidth / 2,
              );
              final column = (width - (columns - 1) * Space.xl) / columns;
              // Rows, not columns that flow: the reading order stays 1 to 5.
              // The last section takes the rest of its row.
              return Align(
                alignment: AlignmentDirectional.topStart,
                child: SizedBox(
                  width: width,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < sections.length; i += columns)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var c = 0; c < columns; c++)
                              if (i + c < sections.length) ...[
                                if (c > 0) const SizedBox(width: Space.xl),
                                SizedBox(
                                  width: i + c == sections.length - 1
                                      ? width - c * (column + Space.xl)
                                      : column,
                                  child: sections[i + c],
                                ),
                              ],
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A box that keeps what the reader is looking at in place when its height
/// changes above them: the scroll offset moves by the same amount.
class _AnchoredSliver extends SingleChildRenderObjectWidget {
  const _AnchoredSliver({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAnchoredSliver();
}

class _RenderAnchoredSliver extends RenderSliverToBoxAdapter {
  double? _height;
  double? _width;

  @override
  void performLayout() {
    super.performLayout();
    final height = geometry!.scrollExtent;
    final was = _height;
    // A new width reflows the whole page: nothing to hold on to.
    final reflow = _width != constraints.crossAxisExtent;
    _height = height;
    _width = constraints.crossAxisExtent;
    final scrolled = constraints.scrollOffset;
    if (was == null || reflow || height == was || scrolled <= 0) return;
    geometry = SliverGeometry(
      scrollOffsetCorrection: math.max(height - was, -scrolled),
    );
  }
}
