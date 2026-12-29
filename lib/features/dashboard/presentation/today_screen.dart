import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/recompute_service.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/attention_banner.dart';
import '../../../core/widgets/clock_builder.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../backup/application/backup_providers.dart';
import '../../backup/domain/backup_nudge.dart';
import '../../backup/presentation/backup_nudge_banner.dart';
import '../../insights/presentation/widgets/figures_clock.dart';
import '../../insights/presentation/widgets/weekly_review_card.dart';
import '../../onboarding/application/onboarding_providers.dart';
import '../../onboarding/presentation/edit_study_times_link.dart';
import '../../planner/application/plan_attention.dart';
import '../../planner/application/plan_providers.dart';
import '../../planner/domain/plan_attention.dart';
import '../../planner/presentation/plan_actions.dart';
import '../../planner/presentation/plan_attention_banner.dart';
import '../../sessions/application/session_providers.dart';
import '../../sessions/domain/session_timing.dart';
import '../../sessions/domain/study_session.dart';
import '../../sessions/presentation/session_actions.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../../tasks/presentation/quick_add_sheet.dart';
import '../../tasks/presentation/widgets/task_tile.dart';
import '../domain/next_action.dart';
import '../domain/today_summary.dart';
import 'today_copy.dart';
import 'widgets/today_next_action.dart';
import 'widgets/today_sessions.dart';

/// Today (UX_FLOWS §3). Top to bottom on a phone: the next-action block (the
/// only primary button), at most one attention banner, today's sessions, the
/// progress line and the next five deadlines. Wider windows put the first
/// three in one column and progress and deadlines beside them. The weekly
/// review card closes the page on the first day of the week (a region of its
/// own on a very wide window).
///
/// Nothing shows until tasks, sessions and study times have loaded: a
/// half-loaded screen would say "No sessions planned yet" about a plan that
/// is there.
class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  /// Sessions the long-running prompt already asked about while this screen
  /// is open (asking again would nag).
  final _asked = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _firstDeadline());
  }

  /// Onboarding's last step (UX_FLOWS §2): quick add, opened once from here
  /// so the sheet, its snackbar and "More options" all live in the shell.
  void _firstDeadline() {
    if (!mounted || !ref.read(quickAddAfterOnboardingProvider)) return;
    ref.read(quickAddAfterOnboardingProvider.notifier).set(false);
    showQuickAdd(context);
  }

  /// The long-running guard (UX_FLOWS §7): ask when Today opens, also after a
  /// restart, and when a running session crosses the line.
  void _checkGuard(
    List<StudySession> sessions,
    Map<String, TaskListItem> tasks,
  ) {
    // A hidden tab never opens a dialog; it asks when it is shown again.
    if (!TickerMode.valuesOf(context).enabled) return;
    for (final s in sessions) {
      if (_asked.contains(s.id)) continue;
      final nowMs = ref
          .read(clockProvider)
          .now()
          .toUtc()
          .millisecondsSinceEpoch;
      if (longRunningGuard(s, nowMs) == null) continue;
      _asked.add(s.id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Marked asked once the dialog really ran; a busy flag means later.
        _actions(tasks).confirmIfLong(s).then((ran) {
          if (!ran) _asked.remove(s.id);
        });
      });
    }
  }

  SessionActions _actions(Map<String, TaskListItem> tasks) =>
      SessionActions(context, ref, (taskId) => tasks[taskId]?.task.title);

  @override
  Widget build(BuildContext context) {
    // A date, zone or resume recompute starts a new build with the new "now".
    ref.watch(recomputeRevisionProvider);
    // An action that held the flag may have kept the guard dialog waiting.
    ref.watch(sessionBusyProvider);
    final tasks = ref.watch(taskListProvider);
    final sessions = ref.watch(studySessionsProvider);
    final windows = ref.watch(studyWindowsProvider);
    // Waited for too, or the reminder would push a page already drawn. When it
    // cannot be read, Today shows without it.
    final backup = ref.watch(backupNudgeFactsProvider);

    final failed = [
      tasks,
      sessions,
      windows,
    ].where((v) => v.hasError && !v.hasValue);
    final loaded =
        tasks.hasValue &&
        sessions.hasValue &&
        windows.hasValue &&
        (backup.hasValue || backup.hasError);
    final zone = ref.watch(zoneConverterProvider);
    final list = sessions.value ?? const <StudySession>[];
    final items = <String, TaskListItem>{
      for (final i in tasks.value ?? const <TaskListItem>[]) i.task.id: i,
    };

    final expanded =
        WidthClass.ofSize(MediaQuery.sizeOf(context)) == WidthClass.expanded;
    final clocked = ClockBuilder(
      // Midnight, the moment a planned session becomes missed and the moment a
      // running session crosses the long-running guard.
      wake: (now) => nextWakeUtcMs(
        list,
        nowUtcMs: now.toUtc().millisecondsSinceEpoch,
        zone: zone,
      ),
      onTick: (_) => _checkGuard(list, items),
      builder: (context, now) {
        final Widget body;
        if (failed.isNotEmpty) {
          body = ErrorState(
            gutter: false,
            error: failed.first.error!,
            onRetry: () {
              ref.invalidate(taskListProvider);
              ref.invalidate(studySessionsProvider);
              ref.invalidate(studyWindowsProvider);
            },
          );
        } else if (!loaded) {
          body = const DelayedProgress();
        } else {
          _checkGuard(list, items);
          body = _TodayBody(
            now: now,
            zone: zone,
            tasks: items,
            sessions: list,
            hasStudyTimes: windows.requireValue.any((w) => w.isEnabled),
            backup: backup.value,
            actions: _actions(items),
          );
        }
        return PageScaffold(
          title: 'Today',
          // Room for a third region beside the two columns.
          fullWidth: expanded,
          // The date in the student's zone, so it changes at local midnight.
          dateLine: DateFormat('EEEE d MMMM').format(_civil(zone, now)),
          // iOS "+" in the navigation bar; Android has the shell's button.
          addAction: PageAddAction(
            label: TodayCopy.quickAdd,
            showFabOnAndroid: false,
            onPressed: () => showQuickAdd(context),
          ),
          // The loaded body caps itself; loading and errors are capped here.
          body: !expanded || body is _TodayBody ? body : _capped(body),
        );
      },
    );
    // The weekly review card shows figures, and appears at midnight.
    return FiguresClock(child: clocked);
  }

  DateTime _civil(ZoneConverter zone, DateTime now) {
    final date = zone.fromInstant(now.toUtc().millisecondsSinceEpoch).date;
    return DateTime(date.year, date.month, date.day);
  }
}

class _TodayBody extends ConsumerWidget {
  const _TodayBody({
    required this.now,
    required this.zone,
    required this.tasks,
    required this.sessions,
    required this.hasStudyTimes,
    required this.actions,
    required this.backup,
  });

  final DateTime now;
  final ZoneConverter zone;
  final Map<String, TaskListItem> tasks;
  final List<StudySession> sessions;
  final bool hasStudyTimes;
  final SessionActions actions;

  /// Null when it could not be read.
  final BackupNudgeFacts? backup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nowMs = now.toUtc().millisecondsSinceEpoch;
    final today = zone.fromInstant(nowMs).date;
    // Open tasks come first, by deadline (the list's order).
    final open = [
      for (final i in tasks.values)
        if (!i.task.isCompleted) i,
    ];
    final action = chooseNextAction(
      sessions: sessions,
      openTasks: [for (final i in open) i.task],
      hasStudyTimes: hasStudyTimes,
      nowUtcMs: nowMs,
      zone: zone,
    );
    final progress = todayProgress(
      sessions,
      today: today,
      zone: zone,
      nowUtcMs: nowMs,
    );
    final todays = sessionsOnDay(sessions, today, zone);
    // Only overdue tasks with effort nobody planned get the banner; the
    // Deadlines rows carry every overdue marker regardless.
    final overdue = overdueNeedingPlan(
      [
        for (final i in open)
          if (TodayCopy.isOverdue(i.task, today)) i.task,
      ],
      sessions,
      nowUtcMs: nowMs,
    );
    if (overdue.isEmpty) {
      ref.read(bannerAnnouncementsProvider).forget(BannerSubject.overdue);
    }
    final facts = backup;
    final backupDue =
        facts != null &&
        backupNudgeDue(
          tasks: tasks.length,
          facts: facts,
          nowUtcMs: nowMs,
          zone: zone,
        );
    if (facts != null && !backupDue) {
      ref
          .read(bannerAnnouncementsProvider)
          .forget(BannerSubject.backupReminder);
    }
    final planBanner = planBannerShows(
      ref.watch(planAttentionProvider),
      sessions: sessions,
      tasks: [for (final i in tasks.values) i.task],
      nowUtcMs: nowMs,
    );
    if (!planBanner) {
      ref.read(bannerAnnouncementsProvider).forget(BannerSubject.planAttention);
    }
    final banner = chooseBanner({
      if (planBanner) TodayBanner.planAttention,
      if (overdue.isNotEmpty) TodayBanner.overdue,
      if (backupDue) TodayBanner.backupReminder,
    }).shown;

    final block = TodayNextAction(
      action: action,
      tasks: tasks,
      // Deleted tasks count: only a new student adds a "first" deadline.
      hadTask: tasks.isNotEmpty || backup?.firstTaskAt != null,
      studiedTodayMinutes: progress.studiedMinutes,
      today: today,
      zone: zone,
      actions: actions,
    );
    final bannerView = switch (banner) {
      // One way to re-plan: not twice on one screen.
      TodayBanner.planAttention => PlanAttentionBanner(
        nowUtcMs: nowMs,
        withAction: action is! WelcomeBackNext && action is! SlippedNext,
      ),
      TodayBanner.overdue => Padding(
        padding: const EdgeInsets.only(top: Space.lg),
        child: AttentionBanner(
          subject: BannerSubject.overdue,
          title: TodayCopy.overdueTitle(overdue.length),
          message: TodayCopy.overdueMessage,
          actionLabel: TodayCopy.planItNow,
          onAction: () => startPlanning(
            GoRouter.of(context),
            ProviderScope.containerOf(context),
          ),
          icon: Icons.error_outline,
          iosIcon: CupertinoIcons.exclamationmark_circle,
          busy: ref.watch(planGeneratingProvider),
        ),
      ),
      TodayBanner.backupReminder => const BackupNudgeBanner(),
      _ => const SizedBox.shrink(),
    };

    final width = WidthClass.ofSize(MediaQuery.sizeOf(context));
    // Last on the page, or in a region of its own where there is room.
    const key = ValueKey('weekly review card');
    const card = WeeklyReviewCard(key: key);
    if (open.isEmpty && todays.isEmpty) {
      return _page(width, [
        block,
        bannerView,
        const EditStudyTimesLink(),
      ], card);
    }
    final titles = {for (final i in tasks.values) i.task.id: i.task.title};
    final subjects = {for (final i in tasks.values) i.task.id: i.subject};
    final sessionsView = TodaySessions(
      sessions: todays,
      titles: titles,
      subjects: subjects,
      zone: zone,
      nowUtcMs: nowMs,
    );
    final progressView = progress.isEmpty
        ? null
        : TodayProgressView(
            studiedMinutes: progress.studiedMinutes,
            plannedMinutes: progress.plannedMinutes,
            fraction: progress.fraction,
          );
    final deadlines = open.isEmpty
        ? null
        : _NextDeadlines(
            items: open.take(TodayCopy.deadlineCount).toList(),
            today: today,
          );

    const gap = SizedBox(height: Space.xl);
    if (width == WidthClass.compact) {
      return _page(width, [
        block,
        bannerView,
        const EditStudyTimesLink(),
        gap,
        sessionsView,
        if (progressView != null) ...[gap, progressView],
        if (deadlines != null) ...[gap, deadlines],
      ], card);
    }
    // Medium and expanded: the action and the day on one side, progress and
    // deadlines on the other (RESPONSIVE_DESIGN §2).
    final columns = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              block,
              bannerView,
              const EditStudyTimesLink(),
              gap,
              sessionsView,
            ],
          ),
        ),
        const SizedBox(width: Space.xl),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (progressView != null) ...[progressView, gap],
              ?deadlines,
            ],
          ),
        ),
      ],
    );
    return _page(width, [columns], card);
  }

  /// [content] with [card] after it, or, on a window wide enough, beside the
  /// content in a third region (RESPONSIVE_DESIGN §2). The content is never
  /// wider than the reading width.
  Widget _page(WidthClass width, List<Widget> content, Widget card) {
    Widget stacked(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    if (width != WidthClass.expanded) return stacked([...content, card]);
    return LayoutBuilder(
      builder: (context, constraints) {
        const room = Space.maxContentWidth + Space.xl + _cardRegion;
        if (constraints.maxWidth < room) {
          return _capped(stacked([...content, card]));
        }
        // Each region is read and tabbed through whole, the card last.
        Widget group(Widget child) => Semantics(
          container: true,
          explicitChildNodes: true,
          child: FocusTraversalGroup(child: child),
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: Space.maxContentWidth,
              child: group(stacked(content)),
            ),
            const SizedBox(width: Space.xl),
            SizedBox(
              width: _cardRegion,
              // Level with the top of the page: nothing stands above it.
              child: group(const WeeklyReviewCard(topGap: 0)),
            ),
          ],
        );
      },
    );
  }
}

const _cardRegion = 280.0;

Widget _capped(Widget child) => Align(
  alignment: AlignmentDirectional.topStart,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: Space.maxContentWidth),
    child: child,
  ),
);

/// The earliest open tasks; a tap opens the task to edit.
class _NextDeadlines extends StatelessWidget {
  const _NextDeadlines({required this.items, required this.today});

  final List<TaskListItem> items;
  final CivilDate today;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            items.every((i) => TodayCopy.isOverdue(i.task, today))
                ? TodayCopy.allOverdueHeader
                : TodayCopy.deadlinesHeader,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: Space.xs),
        for (final item in items) ...[
          Semantics(
            button: true,
            child: InkWell(
              onTap: () => context.pushNamed(
                Routes.todayTaskEdit,
                pathParameters: {'id': item.task.id},
              ),
              borderRadius: const BorderRadius.all(Radii.block),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.md),
                child: Row(
                  children: [
                    Expanded(
                      child: TaskSummary(item: item, today: today),
                    ),
                    const SizedBox(width: Space.sm),
                    // The cue Insights and the weekly review give these rows.
                    Icon(
                      isCupertinoPlatform(Theme.of(context).platform)
                          ? CupertinoIcons.chevron_forward
                          : Icons.chevron_right,
                      size: 18,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(),
        ],
      ],
    );
  }
}
