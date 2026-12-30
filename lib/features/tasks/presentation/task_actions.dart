import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/time/civil_format.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../planner/presentation/plan_actions.dart';
import '../application/task_providers.dart';
import '../domain/task.dart';
import 'task_form_copy.dart';

/// Copy for deleting a task (docs/UX_FLOWS.md §4).
abstract final class TaskDeleteCopy {
  static String title(String task) => 'Delete $task?';

  /// Null when nothing goes with the task.
  static String? message(TaskDeletionImpact impact) {
    final n = impact.sessionCount;
    final parts = [
      if (n > 0) n == 1 ? '1 study session' : '$n study sessions',
      if (impact.trackedMinutes > 0)
        '${formatMinutes(impact.trackedMinutes)} of tracked time',
    ];
    return parts.isEmpty ? null : 'This removes ${parts.join(' and ')}.';
  }

  static const confirm = 'Delete';
  static const liveSession = 'Finish or skip the current session first.';
  static const deleted = 'Task deleted';
}

/// Marks [task] completed.
Future<void> completeTaskFlow(
  BuildContext context,
  WidgetRef ref,
  Task task,
) async {
  try {
    await ref.read(taskRepositoryProvider).complete(task.id);
  } on Object catch (error, stack) {
    if (context.mounted) reportFailure(context, ref, error, stack);
  }
}

/// Returns [task] to Incomplete.
Future<void> reopenTaskFlow(
  BuildContext context,
  WidgetRef ref,
  Task task,
) async {
  try {
    await ref.read(taskRepositoryProvider).reopen(task.id);
  } on Object catch (error, stack) {
    if (context.mounted) reportFailure(context, ref, error, stack);
  }
}

/// Deletes [task]: refused while a session is live, otherwise confirmed with
/// what goes with it (sessions and tracked minutes), then deleted with Undo.
/// [release] closes whatever shows the task first; false keeps it.
Future<void> deleteTaskFlow(
  BuildContext context,
  WidgetRef ref,
  Task task, {
  Future<bool> Function()? release,
}) async {
  final repo = ref.read(taskRepositoryProvider);
  try {
    final impact = await repo.deletionImpact(task.id);
    if (!context.mounted) return;
    if (impact.hasLiveSession) {
      await showNoticeDialog(context, message: TaskDeleteCopy.liveSession);
      return;
    }
    final message = TaskDeleteCopy.message(impact);
    final ok = await showConfirmDialog(
      context,
      title: TaskDeleteCopy.title(task.title),
      message: message,
      spokenMessage: message == null ? null : spokenDurations(message),
      confirmLabel: TaskDeleteCopy.confirm,
    );
    if (!ok || !context.mounted) return;
    if (release != null && !await release()) return;
    if (!context.mounted) return;

    final token = await repo.delete(task.id);
    if (!context.mounted) return;
    showUndoSnackBar(
      context,
      ref,
      message: TaskDeleteCopy.deleted,
      token: token,
    );
  } on Object catch (error, stack) {
    if (context.mounted) reportFailure(context, ref, error, stack);
  }
}

/// The snackbar after tasks were created (UX_FLOWS §4): "Task added." with the
/// question "Schedule it now?" and a "Schedule" action that builds a plan and
/// opens its review in the Plan tab. [onSchedule] runs it. Never used for an
/// edit.
SnackBar taskAddedSnackBar({
  required int count,
  required VoidCallback onSchedule,
}) => actionSnackBar(
  content: snackActionContent(
    spoken: '${TaskFormCopy.added(count)}\n${TaskFormCopy.scheduleQuestion}',
    message: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(TaskFormCopy.added(count)),
        const Text(TaskFormCopy.scheduleQuestion),
      ],
    ),
    action: SnackBarAction(label: TaskFormCopy.schedule, onPressed: onSchedule),
  ),
  // It leaves on its own, unlike the Undo bar.
  persist: false,
);

/// Confirms that [count] tasks were saved (quick add, once it closes).
void showTaskAddedSnackBar(BuildContext context, {int count = 1}) {
  final router = GoRouter.of(context);
  final container = ProviderScope.containerOf(context);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      taskAddedSnackBar(
        count: count,
        onSchedule: () => startPlanning(router, container),
      ),
    );
}
