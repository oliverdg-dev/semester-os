import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/recompute_service.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/clock_builder.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../dashboard/domain/today_summary.dart' show nextWakeUtcMs;
import '../../insights/presentation/insights_copy.dart' show ReviewCopy;
import '../../sessions/application/session_providers.dart';
import '../../sessions/domain/session_day.dart';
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
import 'plan_actions.dart';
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
/// closes every layout. Unplanned work is listed whenever there is any: beside
/// the 7-day grid, else below the plan or the empty state. Nothing drags.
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
  /// The grid opens on today's next session once per range the student chose.
  /// Kept here: the grid itself is rebuilt by layout changes and the review.
  final _reveal = PlanReveal();
  ({CivilDate? day})? _revealedFor;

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
    final noStudyTimes =
        windows.hasValue &&
        needsStudyTimes(windows.requireValue, tasks.value ?? const []);
    final titles = {
      for (final i in tasks.value ?? const <TaskListItem>[]) i.task.id: i,
    };
    final today = zone.fromInstant(now.millisecondsSinceEpoch).date;
    final generate = ref.read(proposalReviewProvider.notifier).generate;

    // Reachable in every state and layout, never as loud as the plan button.
    final weeklyReview = AppButton.text(
      label: ReviewCopy.title,
      onPressed: () => context.pushNamed(Routes.planWeeklyReview),
    );
    var hasPlanButton = false;
    var hidesFirstPlan = false;
    var offersStudyTimes = false;
    final Widget state;
    if (failed != null) {
      state = ErrorState(
        gutter: false,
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
        gutter: false,
        error: review.generationFailure!,
        onRetry: generating ? null : generate,
        onGoToToday: () => goToTabRoot(
          GoRouter.of(context),
          Routes.today,
          onGo: () {
            ref.read(proposalReviewProvider.notifier).dismiss();
            return Routes.today;
          },
        ),
      );
    } else if (!hasPlan && noStudyTimes && !panelOpen) {
      hidesFirstPlan = true;
      offersStudyTimes = true;
      state = EmptyState(
        headline: PlanCopy.noStudyTimesHeadline,
        message: PlanCopy.noStudyTimesMessage,
        actionLabel: PlanCopy.setStudyTimes,
        onAction: () => context.pushNamed(Routes.studyTimesHere(context)),
      );
    } else {
      hidesFirstPlan = !hasPlan;
      hasPlanButton = true;
      state = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!hasPlan)
            EmptyState(
              // Beside an open review "No plan yet" would contradict it.
              headline: panelOpen
                  ? PlanCopy.reviewOpenHeadline
                  : PlanCopy.noPlanHeadline,
              message: panelOpen
                  ? PlanCopy.reviewOpenMessage
                  : hasOpenTask
                  ? PlanCopy.noPlanReadyMessage
                  : hasStudyTimes
                  ? PlanCopy.noPlanNeedsTaskMessage
                  : PlanCopy.noPlanMessage,
            ),
          Padding(
            padding: const EdgeInsets.only(top: Space.lg),
            child: Wrap(
              spacing: Space.lg,
              runSpacing: Space.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _PlanButton(
                  label: hasPlan ? PlanCopy.updatePlan : PlanCopy.generatePlan,
                  busy: generating,
                  // A new plan from here uses the default range, also beside
                  // an open week review (UX_FLOWS §8). Retry keeps the kind.
                  onPressed: () => generate(thisWeek: false),
                  // The review's Accept is then the one filled button.
                  primary: !panelOpen,
                ),
                weeklyReview,
              ],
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
    final grid =
        showLayout &&
        (layout == PlanLayout.threeDay || layout == PlanLayout.weekGrid);
    if (failed == null && !loading) {
      final chosen = (day: ref.watch(planFocusDayProvider));
      if (_revealedFor != chosen) {
        _revealedFor = chosen;
        _reveal.pending = grid;
      } else if (!grid) {
        _reveal.pending = false;
      }
    }
    // With no session at all there is no layout: the unplanned work goes under
    // the empty state, or under a failed generation.
    final waiting = !showLayout && failed == null && !loading
        ? unscheduledWork(
            [
              for (final i in tasks.requireValue)
                if (!i.task.isCompleted) i.task,
            ],
            sessions.requireValue,
            nowUtcMs: nowMs,
          )
        : const <UnscheduledWork>[];
    // One way there: the state above offers "Set study times", and an open
    // review panel its own "Add study time" (which rebuilds the proposal).
    final offerAddTime = !offersStudyTimes && !panelOpen;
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
            offerAddTime: offerAddTime,
          )
        : const _LayoutBody();

    return PageScaffold.list(
      title: PlanCopy.title,
      fullWidth: grid,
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
          if (!hasPlanButton)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: weeklyReview,
            ),
          // No heading: "No plan yet" above and "not planned" on each row
          // already say it.
          if (waiting.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.lg),
              child: UnscheduledTray(
                work: waiting,
                items: titles,
                showHeader: false,
                offerAddTime: offerAddTime,
              ),
            ),
          ?body.header,
        ],
      ),
      sliver: body.sliver,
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
    required bool offerAddTime,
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

    int load(CivilDate d) => dayLoadMinutes(sessions, d, zone, nowUtcMs: nowMs);
    // Unplanned work below the plan; only the 7-day layout has room beside it,
    // and only there is an empty tray worth its "Nothing is waiting.".
    final unplanned = unscheduledWork(open, sessions, nowUtcMs: nowMs);
    final tray = unplanned.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: Space.xl),
            child: UnscheduledTray(
              work: unplanned,
              items: titles,
              offerAddTime: offerAddTime,
            ),
          );

    if (layout == PlanLayout.agenda) {
      final upcoming = {for (final day in agenda) day.date: day.sessions};
      // A day over the limit is said even with nothing left to come on it.
      final over = overLimitDays(
        sessions,
        today,
        zone,
        nowUtcMs: nowMs,
        dailyLimitMinutes: dailyLimit,
      ).toSet();
      final dates = {...upcoming.keys, ...over}.toList()..sort();
      // An over day lists everything that makes up its load, past or ahead.
      final rows = {
        for (final date in dates)
          date: !over.contains(date)
              ? upcoming[date]!
              : ({
                  ...?upcoming[date],
                  for (final s in sessions)
                    if (dayLoadMinutes([s], date, zone, nowUtcMs: nowMs) > 0) s,
                }.toList()..sort(compareSessionStarts)),
      };
      final ahead = {
        for (final day in agenda)
          for (final s in day.sessions) s.id,
      };
      final onlyAhead = rows.values.every(
        (day) => day.every((s) => ahead.contains(s.id)),
      );
      return _LayoutBody(
        header: dates.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: Space.xl),
                child: Semantics(
                  header: true,
                  child: Text(
                    onlyAhead
                        ? PlanCopy.upcomingHeader
                        : PlanCopy.sessionsHeader,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
        items: [
          for (final date in dates)
            PlanAgendaDay(
              date: date,
              sessions: rows[date]!,
              today: today,
              zone: zone,
              nowUtcMs: nowMs,
              tasks: titles,
              // The agenda says a day's load only when it is too much.
              plannedMinutes: over.contains(date) ? load(date) : 0,
              dailyLimitMinutes: dailyLimit,
            ),
          ?tray,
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
                      plannedMinutes: load(d),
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
              emptyText: load(focus) > 0
                  ? PlanCopy.carriedOver
                  : PlanCopy.nothingPlannedDay,
              plannedMinutes: load(focus),
              dailyLimitMinutes: dailyLimit,
            ),
            ?tray,
            ?missedItem,
          ],
        );
      case PlanLayout.threeDay:
      case PlanLayout.weekGrid:
        final beside = layout == PlanLayout.weekGrid;
        // A short window keeps its height for the hours: days only.
        final pinBar = MediaQuery.sizeOf(context).height >= _pinBarHeight;
        return _LayoutBody(
          header: pinBar ? null : bar,
          sliver: PlanTimeGrid(
            days: days,
            sessions: sessions,
            tasks: titles,
            zone: zone,
            today: today,
            nowUtcMs: nowMs,
            dailyLimitMinutes: dailyLimit,
            reveal: _reveal,
            pinnedBar: pinBar ? bar : null,
            trayWidth: _trayWidth,
            tray: !beside
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: Space.sm),
                    child: UnscheduledTray(
                      work: unplanned,
                      items: titles,
                      offerAddTime: offerAddTime,
                    ),
                  ),
          ),
          items: [if (!beside) ?tray, ?missedItem],
        );
      case PlanLayout.agenda:
        throw StateError('handled above');
    }
  }
}

const _trayWidth = 200.0;

/// The least window height at which the range bar is pinned with the days.
const _pinBarHeight = 600.0;

/// The header and list items one layout contributes under the primary action.
class _LayoutBody {
  const _LayoutBody({this.header, this.sliver, this.items = const []});

  final Widget? header;
  final Widget? sliver;
  final List<Widget> items;
}

/// The page's one primary action (secondary while a review is open beside
/// it). While a plan is generating it shows inline progress and is disabled;
/// the rest of the app stays usable.
class _PlanButton extends StatelessWidget {
  const _PlanButton({
    required this.label,
    required this.busy,
    required this.onPressed,
    required this.primary,
  });

  final String label;
  final bool busy;
  final VoidCallback onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final action = busy ? null : onPressed;
    return primary
        ? AppButton.filled(label: label, busy: busy, onPressed: action)
        : AppButton.secondary(label: label, busy: busy, onPressed: action);
  }
}
