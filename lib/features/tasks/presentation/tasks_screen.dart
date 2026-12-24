import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/adaptive_segmented.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../subjects/application/subject_providers.dart';
import '../../subjects/domain/subject.dart';
import '../../subjects/presentation/subject_actions.dart';
import '../../subjects/presentation/widgets/subject_tile.dart';
import '../application/task_providers.dart';
import '../domain/task.dart';
import 'master_detail.dart';
import 'quick_add_sheet.dart';
import 'task_actions.dart';
import 'widgets/task_tile.dart';

/// The two halves of the Tasks destination (UX_FLOWS §1, §4).
enum TasksSegment { tasks, subjects }

/// Tasks destination: a "Tasks | Subjects" segment over the task list or the
/// subject list, with an add action for whichever is showing (a "+" in the
/// navigation bar on iOS; on Android a FAB, except for tasks on medium and
/// expanded windows, where the shell's "Quick add" is that action).
/// On an expanded window it is the list pane (RESPONSIVE_DESIGN §2), and the
/// row open beside it is marked.
class TasksScreen extends ConsumerWidget {
  const TasksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final panes = TasksPanes.of(context);
    final showingTasks = panes.segment == TasksSegment.tasks;
    final content = showingTasks
        ? _tasks(context, ref, panes)
        : _subjects(context, ref, panes);
    return PageScaffold.list(
      title: 'Tasks',
      addAction: PageAddAction(
        label: showingTasks ? 'Add task' : 'Add subject',
        // The task add action is quick add; its "More options" opens the full
        // form.
        onPressed: () => showingTasks
            ? showQuickAdd(context)
            : panes.show(Routes.subjectNew),
        // From 600 dp the rail or drawer's "Quick add" already adds a task;
        // nothing else there adds a subject.
        showFabOnAndroid:
            !showingTasks ||
            WidthClass.ofSize(MediaQuery.sizeOf(context)) == WidthClass.compact,
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: AdaptiveSegmentedControl<TasksSegment>(
              semanticLabel: 'Show',
              selected: panes.segment,
              onChanged: panes.selectSegment,
              segments: const [
                (TasksSegment.tasks, 'Tasks'),
                (TasksSegment.subjects, 'Subjects'),
              ],
            ),
          ),
          ?content.state,
        ],
      ),
      itemCount: content.count,
      itemBuilder: content.builder,
    );
  }

  // The task list.
  _Segment _tasks(BuildContext context, WidgetRef ref, TasksPanes panes) {
    final async = ref.watch(taskListProvider);
    final today = CivilDate.fromDateTime(ref.watch(clockProvider).now());
    return async.when(
      loading: () => const _Segment.state(DelayedProgress()),
      error: (error, _) => _Segment.state(
        ErrorState(
          gutter: false,
          error: error,
          goToToday: true,
          onRetry: () => ref.invalidate(taskListProvider),
        ),
      ),
      data: (items) {
        if (items.isEmpty) {
          return _Segment.state(
            EmptyState(
              headline: 'Nothing due yet',
              message: 'Add assignments, exams and readings as they come up.',
              actionLabel: 'Quick add',
              onAction: () => showQuickAdd(context),
            ),
          );
        }
        return _Segment.list(items.length, (context, i) {
          final item = items[i];
          final task = item.task;
          return _Row(
            selected: panes.twoPane && panes.selectedId == task.id,
            child: TaskTile(
              item: item,
              today: today,
              selected: panes.twoPane && panes.selectedId == task.id,
              onOpen: () => panes.show(Routes.taskEdit, id: task.id),
              onToggleComplete: () => task.isCompleted
                  ? reopenTaskFlow(context, ref, task)
                  : completeTaskFlow(context, ref, task),
              onMore: () => _taskMenu(context, ref, panes, task),
            ),
          );
        });
      },
    );
  }

  Future<void> _taskMenu(
    BuildContext context,
    WidgetRef ref,
    TasksPanes panes,
    Task task,
  ) async {
    final choice = await showActionList<_TaskAction>(
      context,
      title: task.title,
      actions: [
        const AdaptiveAction(label: 'Edit', value: _TaskAction.edit),
        AdaptiveAction(
          label: task.isCompleted ? 'Reopen' : 'Mark complete',
          value: task.isCompleted ? _TaskAction.reopen : _TaskAction.complete,
        ),
        const AdaptiveAction(
          label: 'Delete',
          value: _TaskAction.delete,
          isDestructive: true,
        ),
      ],
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case _TaskAction.edit:
        await panes.show(Routes.taskEdit, id: task.id);
      case _TaskAction.complete:
        await completeTaskFlow(context, ref, task);
      case _TaskAction.reopen:
        await reopenTaskFlow(context, ref, task);
      case _TaskAction.delete:
        await deleteTaskFlow(
          context,
          ref,
          task,
          release: () => panes.release(task.id),
        );
    }
  }

  // The subject list.
  _Segment _subjects(BuildContext context, WidgetRef ref, TasksPanes panes) {
    final async = ref.watch(subjectSummariesProvider);
    return async.when(
      loading: () => const _Segment.state(DelayedProgress()),
      error: (error, _) => _Segment.state(
        ErrorState(
          gutter: false,
          error: error,
          goToToday: true,
          onRetry: () => ref.invalidate(subjectSummariesProvider),
        ),
      ),
      data: (summaries) {
        if (summaries.isEmpty) {
          return _Segment.state(
            EmptyState(
              headline: 'No subjects yet',
              message: 'Subjects group your tasks by course.',
              actionLabel: 'Add subject',
              onAction: () => panes.show(Routes.subjectNew),
            ),
          );
        }
        return _Segment.list(summaries.length, (context, i) {
          final summary = summaries[i];
          final subject = summary.subject;
          final selected = panes.twoPane && panes.selectedId == subject.id;
          return _Row(
            selected: selected,
            inset: panes.twoPane,
            child: SubjectTile(
              summary: summary,
              selected: selected,
              onOpen: () => panes.show(Routes.subjectEdit, id: subject.id),
              onMore: () => _subjectMenu(context, ref, panes, subject),
            ),
          );
        });
      },
    );
  }

  Future<void> _subjectMenu(
    BuildContext context,
    WidgetRef ref,
    TasksPanes panes,
    Subject subject,
  ) async {
    final choice = await showActionList<_SubjectAction>(
      context,
      title: subject.name,
      actions: const [
        AdaptiveAction(label: 'Edit', value: _SubjectAction.edit),
        AdaptiveAction(
          label: 'Delete',
          value: _SubjectAction.delete,
          isDestructive: true,
        ),
      ],
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case _SubjectAction.edit:
        await panes.show(Routes.subjectEdit, id: subject.id);
      case _SubjectAction.delete:
        await deleteSubjectFlow(
          context,
          ref,
          subject,
          release: () => panes.release(subject.id),
        );
    }
  }
}

enum _TaskAction { edit, complete, reopen, delete }

enum _SubjectAction { edit, delete }

/// What one segment contributes under the segmented control: a state widget
/// (empty or error) and/or lazily built rows.
class _Segment {
  const _Segment.state(Widget this.state) : count = 0, builder = _none;
  const _Segment.list(this.count, this.builder) : state = null;

  final Widget? state;
  final int count;
  final IndexedWidgetBuilder builder;

  static Widget _none(BuildContext context, int index) =>
      const SizedBox.shrink();
}

/// A list row followed by the hairline divider.
class _Row extends StatelessWidget {
  const _Row({required this.selected, required this.child, this.inset = false});

  final bool selected;
  final bool inset;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SelectableRow(selected: selected, inset: inset, child: child),
      const Divider(),
    ],
  );
}
