import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
import 'quick_add_sheet.dart';
import 'task_actions.dart';
import 'widgets/task_tile.dart';

/// The two halves of the Tasks destination (UX_FLOWS §1, §4).
enum TasksSegment { tasks, subjects }

/// Tasks destination: a "Tasks | Subjects" segment over the task list or the
/// subject list, with an add action for whichever is showing (a "+" in the
/// navigation bar on iOS, a FAB on Android).
class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  TasksSegment _segment = TasksSegment.tasks;

  @override
  Widget build(BuildContext context) {
    final showingTasks = _segment == TasksSegment.tasks;
    final content = showingTasks ? _tasks(context) : _subjects(context);
    return PageScaffold.list(
      title: 'Tasks',
      addAction: PageAddAction(
        label: showingTasks ? 'Add task' : 'Add subject',
        // The task add action is quick add; its "More options" opens the full
        // form.
        onPressed: () => showingTasks
            ? showQuickAdd(context)
            : context.pushNamed(Routes.subjectNew),
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: AdaptiveSegmentedControl<TasksSegment>(
              semanticLabel: 'Show',
              selected: _segment,
              onChanged: (value) => setState(() => _segment = value),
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
  _Segment _tasks(BuildContext context) {
    final async = ref.watch(taskListProvider);
    final today = CivilDate.fromDateTime(ref.watch(clockProvider).now());
    return async.when(
      loading: () => const _Segment.state(DelayedProgress()),
      error: (error, _) => _Segment.state(
        ErrorState(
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
            child: TaskTile(
              item: item,
              today: today,
              onOpen: () => context.pushNamed(
                Routes.taskEdit,
                pathParameters: {'id': task.id},
              ),
              onToggleComplete: () => task.isCompleted
                  ? reopenTaskFlow(context, ref, task)
                  : completeTaskFlow(context, ref, task),
              onMore: () => _taskMenu(context, task),
            ),
          );
        });
      },
    );
  }

  Future<void> _taskMenu(BuildContext context, Task task) async {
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
        await context.pushNamed(
          Routes.taskEdit,
          pathParameters: {'id': task.id},
        );
      case _TaskAction.complete:
        await completeTaskFlow(context, ref, task);
      case _TaskAction.reopen:
        await reopenTaskFlow(context, ref, task);
      case _TaskAction.delete:
        await deleteTaskFlow(context, ref, task);
    }
  }

  // The subject list.
  _Segment _subjects(BuildContext context) {
    final async = ref.watch(subjectSummariesProvider);
    return async.when(
      loading: () => const _Segment.state(DelayedProgress()),
      error: (error, _) => _Segment.state(
        ErrorState(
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
              onAction: () => context.pushNamed(Routes.subjectNew),
            ),
          );
        }
        return _Segment.list(summaries.length, (context, i) {
          final summary = summaries[i];
          final subject = summary.subject;
          return _Row(
            child: SubjectTile(
              summary: summary,
              onOpen: () => context.pushNamed(
                Routes.subjectEdit,
                pathParameters: {'id': subject.id},
              ),
              onMore: () => _subjectMenu(context, subject),
            ),
          );
        });
      },
    );
  }

  Future<void> _subjectMenu(BuildContext context, Subject subject) async {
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
        await context.pushNamed(
          Routes.subjectEdit,
          pathParameters: {'id': subject.id},
        );
      case _SubjectAction.delete:
        await deleteSubjectFlow(context, ref, subject);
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
  const _Row({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [child, const Divider()],
  );
}
