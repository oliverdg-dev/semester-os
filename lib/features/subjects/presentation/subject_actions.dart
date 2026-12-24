import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../application/subject_providers.dart';
import '../domain/subject.dart';

/// Copy for deleting a subject (docs/UX_FLOWS.md §4).
abstract final class SubjectDeleteCopy {
  static String title(String name) => 'Delete $name?';
  static const keepTasks = 'Keep its tasks without a subject';
  static const deleteTasks = 'Delete its tasks too';
  static const confirm = 'Delete';
  static const noTasks = 'This subject has no tasks.';
  static String taskCount(int n) =>
      n == 1 ? 'It has 1 task.' : 'It has $n tasks.';
  static const deleted = 'Subject deleted';
}

/// Deletes [subject] after asking what to do with its tasks, and offers Undo.
/// A subject with no tasks gets a plain confirmation: there is nothing to
/// choose (UX_FLOWS §4). [release] closes whatever shows the subject first;
/// false keeps it.
Future<void> deleteSubjectFlow(
  BuildContext context,
  WidgetRef ref,
  Subject subject, {
  Future<bool> Function()? release,
}) async {
  final repo = ref.read(subjectRepositoryProvider);
  try {
    final tasks = await repo.taskCount(subject.id);
    if (!context.mounted) return;

    final SubjectTasksFate? fate;
    if (tasks == 0) {
      final ok = await showConfirmDialog(
        context,
        title: SubjectDeleteCopy.title(subject.name),
        message: SubjectDeleteCopy.noTasks,
        confirmLabel: SubjectDeleteCopy.confirm,
      );
      fate = ok ? SubjectTasksFate.keep : null;
    } else {
      fate = await _askTasksFate(context, subject, tasks);
    }
    if (fate == null || !context.mounted) return;
    if (release != null && !await release()) return;
    if (!context.mounted) return;

    final token = await repo.delete(subject.id, tasks: fate);
    if (!context.mounted) return;
    showUndoSnackBar(
      context,
      ref,
      message: SubjectDeleteCopy.deleted,
      token: token,
    );
  } on Object catch (error, stack) {
    if (context.mounted) reportFailure(context, ref, error, stack);
  }
}

/// iOS: an action sheet with the two options and Cancel. Android: a dialog
/// with a radio choice (Keep selected) and Cancel / Delete.
Future<SubjectTasksFate?> _askTasksFate(
  BuildContext context,
  Subject subject,
  int taskCount,
) {
  if (isCupertinoPlatform(Theme.of(context).platform)) {
    return showActionList<SubjectTasksFate>(
      context,
      title: SubjectDeleteCopy.title(subject.name),
      message: SubjectDeleteCopy.taskCount(taskCount),
      actions: const [
        AdaptiveAction(
          label: SubjectDeleteCopy.keepTasks,
          value: SubjectTasksFate.keep,
          isDefault: true,
        ),
        AdaptiveAction(
          label: SubjectDeleteCopy.deleteTasks,
          value: SubjectTasksFate.deleteToo,
          isDestructive: true,
        ),
      ],
    );
  }
  return showDialog<SubjectTasksFate>(
    context: context,
    builder: (context) => _TasksFateDialog(
      title: SubjectDeleteCopy.title(subject.name),
      message: SubjectDeleteCopy.taskCount(taskCount),
    ),
  );
}

class _TasksFateDialog extends StatefulWidget {
  const _TasksFateDialog({required this.title, required this.message});

  final String title;
  final String message;

  @override
  State<_TasksFateDialog> createState() => _TasksFateDialogState();
}

class _TasksFateDialogState extends State<_TasksFateDialog> {
  SubjectTasksFate _fate = SubjectTasksFate.keep;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          RadioGroup<SubjectTasksFate>(
            groupValue: _fate,
            onChanged: (value) => setState(() => _fate = value ?? _fate),
            child: const Column(
              children: [
                RadioListTile<SubjectTasksFate>(
                  contentPadding: EdgeInsets.zero,
                  value: SubjectTasksFate.keep,
                  title: Text(SubjectDeleteCopy.keepTasks),
                ),
                RadioListTile<SubjectTasksFate>(
                  contentPadding: EdgeInsets.zero,
                  value: SubjectTasksFate.deleteToo,
                  title: Text(SubjectDeleteCopy.deleteTasks),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => Navigator.of(context).pop(_fate),
          child: const Text(SubjectDeleteCopy.confirm),
        ),
      ],
    );
  }
}
