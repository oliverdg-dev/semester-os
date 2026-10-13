import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/time/civil_format.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../../tasks/presentation/quick_add_sheet.dart';
import 'widgets/next_action_block.dart';

/// Copy of the Today next-action states (UX_FLOWS §3).
abstract final class TodayCopy {
  static const noTasksHeadline = 'Add your first deadline';
  static const noTasksSupporting = 'SemesterOS plans the rest.';
  static const quickAdd = 'Quick add';
  static const nothingPlannedHeadline = 'Nothing planned today';

  static String nextDeadline(Task task) =>
      'Next deadline: ${task.title}, ${formatCivilDate(task.deadline.date)}';
}

/// Today (UX_FLOWS §3). The next-action block leads; sessions, progress and
/// deadlines follow as their features land. Until sessions exist (Phase 4)
/// two of its states apply: "No tasks" (no open task) with a working Quick
/// add button, and "Nothing planned today" when tasks are open, naming the
/// next deadline. Study now and Open Plan arrive with planning (Phase 4) and
/// are left out until they work.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider).now();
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
          final next = items
              .where((item) => !item.task.isCompleted)
              .map((item) => item.task)
              .firstOrNull;
          if (next == null) {
            return NextActionBlock(
              headline: TodayCopy.noTasksHeadline,
              supporting: TodayCopy.noTasksSupporting,
              primaryLabel: TodayCopy.quickAdd,
              onPrimary: () => showQuickAdd(context),
            );
          }
          return NextActionBlock(
            headline: TodayCopy.nothingPlannedHeadline,
            supporting: TodayCopy.nextDeadline(next),
          );
        },
      ),
    );
  }
}
