import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../sessions/application/session_providers.dart';
import '../../sessions/domain/study_session.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../../tasks/presentation/quick_add_sheet.dart';
import '../application/plan_providers.dart';
import '../application/proposal_review.dart';
import '../domain/upcoming_agenda.dart';
import 'plan_attention_banner.dart';
import 'plan_copy.dart';
import 'proposal_review_screen.dart';

/// Plan (UX_FLOWS §6, §13). This batch: the persistent primary action
/// ("Generate plan" the first time, then "Update plan") with inline progress
/// while a plan is generated (navigation stays usable), the review of the
/// proposal, and a plain agenda of the sessions ahead, so the tab shows that a
/// plan exists after Accept. The 3-day and 7-day layouts and the unscheduled
/// tray come later.
///
/// The review is a full-screen route on compact and medium windows and a side
/// panel next to the plan on expanded ones (RESPONSIVE_DESIGN §2). The
/// proposal lives in [proposalReviewProvider], so it stays open when the
/// window changes between the two.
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

    final page = _page(context);
    if (!(hasProposal && expanded)) return page;
    return Row(
      children: [
        Expanded(flex: 5, child: page),
        const VerticalDivider(width: 1),
        const Expanded(flex: 6, child: ProposalSidePanel()),
      ],
    );
  }

  Widget _page(BuildContext context) {
    final review = ref.watch(proposalReviewProvider);
    final generating = ref.watch(planGeneratingProvider);
    final tasks = ref.watch(taskListProvider);
    final sessions = ref.watch(studySessionsProvider);
    final windows = ref.watch(studyWindowsProvider);
    final zone = ref.watch(zoneConverterProvider);
    final now = ref.watch(clockProvider).now();

    AsyncValue<Object?>? failed;
    for (final v in <AsyncValue<Object?>>[tasks, sessions, windows]) {
      if (v.hasError && !v.hasValue) failed = v;
    }
    final loading = !(tasks.hasValue && sessions.hasValue && windows.hasValue);

    final agenda = sessions.hasValue
        ? upcomingAgenda(
            sessions.requireValue,
            nowUtcMs: now.millisecondsSinceEpoch,
            zone: zone,
          )
        : const <AgendaDay>[];
    final hasPlan = agenda.isNotEmpty;
    // Study times matter once there is work to plan; with no tasks either,
    // "No plan yet" says what to add first.
    final noStudyTimes =
        windows.hasValue &&
        !windows.requireValue.any((w) => w.isEnabled) &&
        (tasks.value ?? const <TaskListItem>[]).any((i) => !i.task.isCompleted);
    final titles = {
      for (final i in tasks.value ?? const <TaskListItem>[]) i.task.id: i,
    };
    final today = zone.fromInstant(now.millisecondsSinceEpoch).date;
    final generate = ref.read(proposalReviewProvider.notifier).generate;

    final Widget state;
    if (failed != null) {
      state = ErrorState(
        error: failed.error!,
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
      state = EmptyState(
        headline: PlanCopy.noStudyTimesHeadline,
        message: PlanCopy.noStudyTimesMessage,
        actionLabel: PlanCopy.setStudyTimes,
        onAction: () => context.pushNamed(Routes.studyTimesHere(context)),
      );
    } else {
      state = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!hasPlan)
            const EmptyState(
              headline: PlanCopy.noPlanHeadline,
              message: PlanCopy.noPlanMessage,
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

    return PageScaffold.list(
      title: PlanCopy.title,
      // iOS "+" in the navigation bar; Android has the shell's button.
      addAction: PageAddAction(
        label: 'Quick add',
        showFabOnAndroid: false,
        onPressed: () => showQuickAdd(context),
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PlanAttentionBanner(withAction: false, topGap: Space.sm),
          state,
          if (hasPlan && failed == null)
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
        ],
      ),
      itemCount: failed == null ? agenda.length : 0,
      itemBuilder: (context, i) => _AgendaDayView(
        day: agenda[i],
        today: today,
        zone: zone,
        tasks: titles,
      ),
    );
  }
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

/// One day of the agenda: its heading and its sessions.
class _AgendaDayView extends StatelessWidget {
  const _AgendaDayView({
    required this.day,
    required this.today,
    required this.zone,
    required this.tasks,
  });

  final AgendaDay day;
  final CivilDate today;
  final ZoneConverter zone;
  final Map<String, TaskListItem> tasks;

  String get _heading {
    final date = formatCivilDate(day.date);
    if (day.date == today) return 'Today, $date';
    if (day.date == today.addDays(1)) return 'Tomorrow, $date';
    return date;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: Space.lg, bottom: Space.xs),
          child: Semantics(
            header: true,
            container: true,
            child: Text(_heading, style: theme.textTheme.titleSmall),
          ),
        ),
        for (final s in day.sessions) ...[
          const Divider(height: 1),
          _AgendaRow(session: s, zone: zone, item: tasks[s.taskId]),
        ],
      ],
    );
  }
}

class _AgendaRow extends StatelessWidget {
  const _AgendaRow({
    required this.session,
    required this.zone,
    required this.item,
  });

  final StudySession session;
  final ZoneConverter zone;
  final TaskListItem? item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final start = zone.fromInstant(session.plannedStart.millisecondsSinceEpoch);
    final end = zone.fromInstant(session.plannedEnd.millisecondsSinceEpoch);
    final detail = [
      '${PlanCopy.range(start, end)} · ${formatMinutes(session.plannedMinutes)}',
      ?item?.subject?.name,
    ].join(' · ');
    // One node per session, read as the title, then date and time.
    final label = [
      item?.task.title ?? PlanCopy.unknownTask,
      formatCivilDate(start.date),
      '${PlanCopy.clock(start.minuteOfDay)} to ${PlanCopy.clock(end.minuteOfDay)}',
      ?item?.subject?.name,
      if (session.isPinned) PlanCopy.pinned.toLowerCase(),
    ].join(', ');
    void open() => Routes.openSession(context, session.id);
    return Semantics(
      container: true,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item?.task.title ?? PlanCopy.unknownTask,
                style: theme.textTheme.bodyLarge,
              ),
              Text(
                detail,
                style: context.appText.numericSmall.copyWith(color: muted),
              ),
              if (session.isPinned)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isCupertinoPlatform(theme.platform)
                          ? CupertinoIcons.pin
                          : Icons.push_pin,
                      size: 16,
                      color: muted,
                    ),
                    const SizedBox(width: Space.xs),
                    Flexible(
                      child: Text(
                        PlanCopy.pinned,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
