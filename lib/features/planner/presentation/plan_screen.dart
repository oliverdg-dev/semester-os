import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/recompute_service.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/clock_builder.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../dashboard/domain/today_summary.dart';
import '../../sessions/application/session_providers.dart';
import '../../sessions/domain/study_session.dart';
import '../../settings/application/settings_providers.dart';
import '../../settings/domain/planning_defaults.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../../tasks/presentation/quick_add_sheet.dart';
import '../application/plan_focus.dart';
import '../application/plan_providers.dart';
import '../application/proposal_review.dart';
import '../domain/plan_days.dart';
import '../domain/remaining_effort.dart';
import '../domain/scheduling_settings.dart';
import '../domain/upcoming_agenda.dart';
import 'plan_agenda.dart';
import 'plan_attention_banner.dart';
import 'plan_copy.dart';
import 'plan_extras.dart';
import 'plan_grid.dart';
import 'plan_layout.dart';
import 'plan_strip.dart';
import 'proposal_review_screen.dart';

/// Plan (UX_FLOWS §6, §13). The persistent primary action ("Generate plan"
/// the first time, then "Update plan") with inline progress while a plan is
/// generated (navigation stays usable), the review of the proposal, and the
/// sessions in the layout of the window (RESPONSIVE_DESIGN §2, [PlanLayout]):
/// a day strip over the chosen day's agenda on compact windows, a 3-day grid
/// on medium, a 7-day grid with the unscheduled tray on expanded, and the
/// agenda of upcoming sessions at text scale 1.3 and up. The missed history
/// closes every layout. Nothing drags.
///
/// The review is a full-screen route on compact and medium windows and a side
/// panel next to the plan on expanded ones (RESPONSIVE_DESIGN §2). The
/// proposal lives in [proposalReviewProvider], so it stays open when the
/// window changes between the two. While the panel is open the page is about
/// the width of a phone, so it takes the compact layout.
class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({super.key});

  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen> {
  /// Opens the review route when a proposal exists and the window is not
  /// expanded and no route shows it yet. Runs after every build, so a proposal
  /// that arrived before this screen existed, or a window that shrank, is
  /// picked up too.
  void _syncRoute({required bool hasProposal, required bool expanded}) {
    final controller = ref.read(proposalReviewProvider.notifier);
    if (!hasProposal || expanded || controller.routeOpen) return;
    controller.routeOpen = true;
    context.pushNamed(Routes.planReview);
  }

  @override
  Widget build(BuildContext context) {
    final hasProposal = ref.watch(
      proposalReviewProvider.select((s) => s.hasProposal),
    );
    final expanded =
        WidthClass.ofSize(MediaQuery.sizeOf(context)) == WidthClass.expanded;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncRoute(hasProposal: hasProposal, expanded: expanded);
    });

    final panelOpen = hasProposal && expanded;
    final page = _page(context, panelOpen: panelOpen);
    if (!panelOpen) return page;
    return Row(
      children: [
        Expanded(flex: 5, child: page),
        const VerticalDivider(width: 1),
        const Expanded(flex: 6, child: ProposalSidePanel()),
      ],
    );
  }

  /// The page, rebuilt at the instants the sessions change by themselves (a
  /// session slipping into the missed history, midnight, a parked session
  /// reading as paused).
  Widget _page(BuildContext context, {required bool panelOpen}) {
    ref.watch(recomputeRevisionProvider);
    return ClockBuilder(
      wake: (now) => nextWakeUtcMs(
        ref.read(studySessionsProvider).value ?? const [],
        nowUtcMs: now.toUtc().millisecondsSinceEpoch,
        zone: ref.read(zoneConverterProvider),
      ),
      builder: (context, now) => _content(context, now, panelOpen: panelOpen),
    );
  }

  Widget _content(
    BuildContext context,
    DateTime now, {
    required bool panelOpen,
  }) {
    final review = ref.watch(proposalReviewProvider);
    final generating = ref.watch(planGeneratingProvider);
    final tasks = ref.watch(taskListProvider);
    final sessions = ref.watch(studySessionsProvider);
    final windows = ref.watch(studyWindowsProvider);
    final zone = ref.watch(zoneConverterProvider);
    final nowMs = now.toUtc().millisecondsSinceEpoch;

    AsyncValue<Object?>? failed;
    for (final v in <AsyncValue<Object?>>[tasks, sessions, windows]) {
      if (v.hasError && !v.hasValue) failed = v;
    }
    final loading = !(tasks.hasValue && sessions.hasValue && windows.hasValue);

    final agenda = sessions.hasValue
        ? upcomingAgenda(sessions.requireValue, nowUtcMs: nowMs, zone: zone)
        : const <AgendaDay>[];
    final hasPlan = agenda.isNotEmpty;
    // Study times matter once there is work to plan; with no tasks either,
    // "No plan yet" says what to add first.
    final hasStudyTimes =
        windows.hasValue && windows.requireValue.any((w) => w.isEnabled);
    final hasOpenTask = (tasks.value ?? const <TaskListItem>[]).any(
      (i) => !i.task.isCompleted,
    );
    final noStudyTimes = windows.hasValue && !hasStudyTimes && hasOpenTask;
    final titles = {
      for (final i in tasks.value ?? const <TaskListItem>[]) i.task.id: i,
    };
    final today = zone.fromInstant(now.millisecondsSinceEpoch).date;
    final generate = ref.read(proposalReviewProvider.notifier).generate;

    var hidesFirstPlan = false;
    final Widget state;
    if (failed != null) {
      state = ErrorState(
        error: failed.error!,
        goToToday: true,
        onRetry: () {
          ref.invalidate(taskListProvider);
          ref.invalidate(studySessionsProvider);
          ref.invalidate(studyWindowsProvider);
        },
      );
    } else if (loading) {
      state = const DelayedProgress();
    } else if (review.generationFailure != null && !review.hasProposal) {
      // SEM-PLAN-003 (or a database failure): what happened, a way forward.
      state = ErrorState(
        error: review.generationFailure!,
        onRetry: generating ? null : generate,
        onGoToToday: () {
          ref.read(proposalReviewProvider.notifier).dismiss();
          context.goNamed(Routes.today);
        },
      );
    } else if (!hasPlan && noStudyTimes) {
      hidesFirstPlan = true;
      state = EmptyState(
        headline: PlanCopy.noStudyTimesHeadline,
        message: PlanCopy.noStudyTimesMessage,
        actionLabel: PlanCopy.setStudyTimes,
        onAction: () => context.pushNamed(Routes.studyTimesHere(context)),
      );
    } else {
      hidesFirstPlan = !hasPlan;
      state = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!hasPlan)
            EmptyState(
              headline: PlanCopy.noPlanHeadline,
              message: hasOpenTask
                  ? PlanCopy.noPlanReadyMessage
                  : hasStudyTimes
                  ? PlanCopy.noPlanNeedsTaskMessage
                  : PlanCopy.noPlanMessage,
            ),
          Padding(
            padding: const EdgeInsets.only(top: Space.lg),
            child: _PlanButton(
              label: hasPlan ? PlanCopy.updatePlan : PlanCopy.generatePlan,
              busy: generating,
              onPressed: generate,
            ),
          ),
        ],
      );
    }

    final showLayout =
        failed == null && sessions.hasValue && sessions.requireValue.isNotEmpty;
    final layout = planLayoutFor(
      width: panelOpen
          ? WidthClass.compact
          : WidthClass.ofSize(MediaQuery.sizeOf(context)),
      textScale: MediaQuery.textScalerOf(context).scale(1),
    );
    final body = showLayout
        ? _layoutBody(
            context,
            layout,
            sessions: sessions.requireValue,
            tasks: tasks.value ?? const [],
            titles: titles,
            agenda: agenda,
            today: today,
            zone: zone,
            nowMs: nowMs,
          )
        : const _LayoutBody();

    return PageScaffold.list(
      title: PlanCopy.title,
      fullWidth: layout == PlanLayout.weekGrid && showLayout,
      // iOS "+" in the navigation bar; Android has the shell's button.
      addAction: PageAddAction(
        label: 'Quick add',
        showFabOnAndroid: false,
        onPressed: () => showQuickAdd(context),
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlanAttentionBanner(
            nowUtcMs: nowMs,
            withAction: false,
            topGap: Space.sm,
            firstPlan: !hidesFirstPlan,
          ),
          state,
          if (hasPlan && failed == null && layout == PlanLayout.agenda)
            Padding(
              padding: const EdgeInsets.only(top: Space.xl),
              child: Semantics(
                header: true,
                child: Text(
                  PlanCopy.upcomingHeader,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
          ?body.header,
        ],
      ),
      itemCount: body.items.length,
      itemBuilder: (context, i) => body.items[i],
    );
  }

  /// What sits under the primary action for [layout]: a header (range bar,
  /// day strip) and the list items (agenda days, the grid, the missed
  /// history).
  _LayoutBody _layoutBody(
    BuildContext context,
    PlanLayout layout, {
    required List<StudySession> sessions,
    required List<TaskListItem> tasks,
    required Map<String, TaskListItem> titles,
    required List<AgendaDay> agenda,
    required CivilDate today,
    required ZoneConverter zone,
    required int nowMs,
  }) {
    final weekStart =
        ref.watch(planningDefaultsProvider).value?.weekStartDay ??
        PlanningDefaults.standard.weekStartDay;
    final dailyLimit =
        ref.watch(schedulingSettingsProvider).value?.dailyLimitMinutes ??
        SchedulingSettings.standard.dailyLimitMinutes;
    final focus = ref.watch(planFocusDayProvider) ?? today;
    final focusNotifier = ref.read(planFocusDayProvider.notifier);
    final open = [
      for (final i in tasks)
        if (!i.task.isCompleted) i.task,
    ];
    final missed = missedHistory(
      sessions,
      nowMs,
      openTaskIds: {for (final t in open) t.id},
    );
    final missedItem = missed.isEmpty
        ? null
        : MissedHistoryGroup(
            sessions: missed,
            tasks: titles,
            zone: zone,
            nowUtcMs: nowMs,
          );

    if (layout == PlanLayout.agenda) {
      return _LayoutBody(
        items: [
          for (final day in agenda)
            PlanAgendaDay(
              date: day.date,
              sessions: day.sessions,
              today: today,
              zone: zone,
              nowUtcMs: nowMs,
              tasks: titles,
            ),
          ?missedItem,
        ],
      );
    }

    final step = layout.days;
    final days = daysFrom(
      layout == PlanLayout.threeDay ? focus : weekStartOf(focus, weekStart),
      step,
    );
    final bar = Padding(
      padding: const EdgeInsets.only(top: Space.lg),
      child: PlanRangeBar(
        title: PlanCopy.rangeTitle(days.first, days.last),
        step: step,
        showToday: layout == PlanLayout.dayStrip
            ? focus != today
            : !days.contains(today),
        onPrevious: () => focusNotifier.select(focus.addDays(-step)),
        onNext: () => focusNotifier.select(focus.addDays(step)),
        onToday: focusNotifier.followToday,
      ),
    );

    switch (layout) {
      case PlanLayout.dayStrip:
        int planned(CivilDate d) => todayProgress(
          sessions,
          today: d,
          zone: zone,
          nowUtcMs: nowMs,
        ).plannedMinutes;
        return _LayoutBody(
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bar,
              DayStrip(
                days: days,
                selected: focus,
                today: today,
                dailyLimitMinutes: dailyLimit,
                onSelect: focusNotifier.select,
                loads: {
                  for (final d in days)
                    d: DayLoad(
                      sessions: sessionsOnDay(sessions, d, zone).length,
                      plannedMinutes: planned(d),
                    ),
                },
              ),
            ],
          ),
          items: [
            PlanAgendaDay(
              date: focus,
              sessions: sessionsOnDay(sessions, focus, zone),
              today: today,
              zone: zone,
              nowUtcMs: nowMs,
              tasks: titles,
              emptyText: PlanCopy.nothingPlannedDay,
              plannedMinutes: planned(focus),
            ),
            ?missedItem,
          ],
        );
      case PlanLayout.threeDay:
        return _LayoutBody(
          header: bar,
          items: [
            Padding(
              padding: const EdgeInsets.only(top: Space.md),
              child: PlanTimeGrid(
                days: days,
                sessions: sessions,
                tasks: titles,
                zone: zone,
                today: today,
                nowUtcMs: nowMs,
              ),
            ),
            ?missedItem,
          ],
        );
      case PlanLayout.weekGrid:
        return _LayoutBody(
          header: bar,
          items: [
            Padding(
              padding: const EdgeInsets.only(top: Space.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: PlanTimeGrid(
                      days: days,
                      sessions: sessions,
                      tasks: titles,
                      zone: zone,
                      today: today,
                      nowUtcMs: nowMs,
                    ),
                  ),
                  const SizedBox(width: Space.lg),
                  SizedBox(
                    width: _trayWidth,
                    child: UnscheduledTray(
                      work: unscheduledWork(open, sessions, nowUtcMs: nowMs),
                      items: titles,
                    ),
                  ),
                ],
              ),
            ),
            ?missedItem,
          ],
        );
      case PlanLayout.agenda:
        throw StateError('handled above');
    }
  }
}

const _trayWidth = 200.0;

/// The header and list items one layout contributes under the primary action.
class _LayoutBody {
  const _LayoutBody({this.header, this.items = const []});

  final Widget? header;
  final List<Widget> items;
}

/// The page's one primary action. While a plan is generating it shows inline
/// progress and is disabled; the rest of the app stays usable.
class _PlanButton extends StatelessWidget {
  const _PlanButton({
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ios = isCupertinoPlatform(Theme.of(context).platform);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              SizedBox.square(
                dimension: Space.lg,
                child: ios
                    ? const CupertinoActivityIndicator()
                    : const CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: Space.sm),
            ],
            Flexible(child: Text(label)),
          ],
        ),
      ),
    );
  }
}
