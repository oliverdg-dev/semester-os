import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/civil_format.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../application/task_providers.dart';
import '../domain/task.dart';
import 'task_form_copy.dart';

/// Copy for deleting a task (docs/UX_FLOWS.md §4).
abstract final class TaskDeleteCopy {
  static String title(String task) => 'Delete $task?';
  static String message(TaskDeletionImpact impact) {
    final n = impact.sessionCount;
    final sessions = n == 1 ? '1 study session' : '$n study sessions';
    return 'This removes $sessions and '
        '${formatMinutes(impact.trackedMinutes)} of tracked time.';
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
Future<void> deleteTaskFlow(
  BuildContext context,
  WidgetRef ref,
  Task task,
) async {
  final repo = ref.read(taskRepositoryProvider);
  try {
    final impact = await repo.deletionImpact(task.id);
    if (!context.mounted) return;
    if (impact.hasLiveSession) {
      await showNoticeDialog(context, message: TaskDeleteCopy.liveSession);
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: TaskDeleteCopy.title(task.title),
      message: TaskDeleteCopy.message(impact),
      confirmLabel: TaskDeleteCopy.confirm,
    );
    if (!ok || !context.mounted) return;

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

/// Confirms that [count] tasks were saved (quick add and the full form).
///
/// TODO(phase-4): UX_FLOWS §4 ends this snackbar with "Schedule it now?" and a
/// "Schedule" action that opens a proposal. PlanService does not exist before
/// Phase 4 ("Schedule it now?" after saving a task), so the action is left out
/// until it works: every visible control works.
void showTaskAddedSnackBar(BuildContext context, {int count = 1}) =>
    showConfirmationSnackBar(context, TaskFormCopy.added(count));
