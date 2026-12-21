import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/config/app_limits.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../planner/presentation/plan_attention_banner.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../../tasks/presentation/quick_add_sheet.dart';
import '../../tasks/presentation/widgets/deadline_fields.dart'
    show DeadlineCopy;
import '../../tasks/presentation/widgets/task_tile.dart';
import 'widgets/next_action_block.dart';

/// Copy of the Today next-action states (UX_FLOWS §3).
abstract final class TodayCopy {
  static const noTasksHeadline = 'Add your first deadline';
  static const noTasksSupporting = 'SemesterOS plans the rest.';
  static const quickAdd = 'Quick add';
  static const noSessionsHeadline = 'No sessions planned yet';
  static const deadlinesHeader = 'Next deadlines';

  /// Heading when every listed task is already late: none is "next".
  static const allOverdueHeader = 'Deadlines';

  /// How many open tasks "Next deadlines" lists.
  static const deadlineCount = 5;

  /// A day-level test, the same as the Tasks row's "Overdue since": a task due
  /// today is not overdue until today is over.
  static bool isOverdue(Task task, CivilDate today) =>
      task.deadline.date.isBefore(today);

  /// First supporting line: the task. A late task is "Overdue", not "next".
  static String nextDeadline(Task task, CivilDate today) =>
      isOverdue(task, today)
      ? 'Overdue: ${task.title}'
      : 'Next deadline: ${task.title}';

  /// Second supporting line: "Sun 18 Oct · in 5 days", with the time when the
  /// deadline has one ("Sun 18 Oct, 09:00 · in 5 days").
  static String nextDeadlineWhen(Task task, CivilDate today) {
    final deadline = task.deadline;
    final time = deadline.minuteOfDay == AppLimits.endOfDayMinute
        ? ''
        : ', ${DeadlineCopy.clock(deadline.minuteOfDay)}';
    return '${formatCivilDate(deadline.date)}$time · '
        '${distance(deadline.date, today)}';
  }

  /// "today", "tomorrow", "in 5 days", "overdue by 2 days".
  static String distance(CivilDate date, CivilDate today) {
    final days = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    if (days == 0) return 'today';
    if (days == 1) return 'tomorrow';
    if (days > 1) return 'in $days days';
    return days == -1 ? 'overdue by 1 day' : 'overdue by ${-days} days';
  }
}

/// Today (UX_FLOWS §3). The next-action block leads; sessions, progress and
/// deadlines follow as their features land. Until sessions exist (Phase 4)
/// two of its states apply: "No tasks" (no open task) with a working Quick
/// add button, and "No sessions planned yet" when tasks are open, naming the
/// next deadline and listing the next five. Study now and Open Plan arrive
/// with planning (Phase 4) and are left out until they work.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider).now();
    final today = CivilDate.fromDateTime(now);
    final tasks = ref.watch(taskListProvider);
    return PageScaffold(
      title: 'Today',
      dateLine: DateFormat('EEEE d MMMM').format(now),
      // iOS "+" in the navigation bar; Android has the shell's button.
      addAction: PageAddAction(
        label: TodayCopy.quickAdd,
        showFabOnAndroid: false,
        onPressed: () => showQuickAdd(context),
      ),
      body: tasks.when(
        loading: () => const DelayedProgress(),
        error: (error, _) => ErrorState(
          error: error,
          onRetry: () => ref.invalidate(taskListProvider),
        ),
        data: (items) {
          // Open tasks come first, by deadline.
          final open = [
            for (final item in items)
              if (!item.task.isCompleted) item,
          ];
          if (open.isEmpty) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NextActionBlock(
                  headline: TodayCopy.noTasksHeadline,
                  supporting: TodayCopy.noTasksSupporting,
                  primaryLabel: TodayCopy.quickAdd,
                  onPrimary: () => showQuickAdd(context),
                ),
                const PlanAttentionBanner(),
              ],
            );
          }
          final next = open.first.task;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NextActionBlock(
                headline: TodayCopy.noSessionsHeadline,
                supporting: TodayCopy.nextDeadline(next, today),
                detail: TodayCopy.nextDeadlineWhen(next, today),
              ),
              const PlanAttentionBanner(),
              const SizedBox(height: Space.xl),
              _NextDeadlines(
                items: open.take(TodayCopy.deadlineCount).toList(),
                today: today,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The earliest open tasks, read-only; a tap opens the task to edit.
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
                child: TaskSummary(item: item, today: today),
              ),
            ),
          ),
          const Divider(),
        ],
      ],
    );
  }
}
