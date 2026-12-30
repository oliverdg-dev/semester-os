import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/time/civil_time.dart';
import '../../../../core/widgets/subject_swatch.dart';
import '../../domain/task.dart';
import 'task_progress_view.dart';

/// One task in the Tasks list (DESIGN_SYSTEM §7 TaskListTile): a complete /
/// reopen toggle, the title with its subject and deadline, and a "more
/// actions" button. Status is always text as well as an icon: "Completed" or
/// "Overdue since Tue", never color alone.
class TaskTile extends StatelessWidget {
  const TaskTile({
    super.key,
    required this.item,
    required this.today,
    required this.onOpen,
    required this.onToggleComplete,
    required this.onMore,
    this.selected = false,
  });

  final TaskListItem item;

  /// The student's local date, for the overdue label.
  final CivilDate today;
  final VoidCallback onOpen;
  final VoidCallback onToggleComplete;
  final VoidCallback onMore;

  /// Open in the detail pane; announced with the row's tap target.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cupertino = isCupertinoPlatform(theme.platform);
    final task = item.task;
    final muted = theme.colorScheme.onSurfaceVariant;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          tooltip: task.isCompleted
              ? 'Reopen ${task.title}'
              : 'Mark ${task.title} complete',
          onPressed: onToggleComplete,
          icon: Icon(
            task.isCompleted
                ? (cupertino
                      ? CupertinoIcons.checkmark_circle_fill
                      : Icons.check_circle)
                : (cupertino ? CupertinoIcons.circle : Icons.circle_outlined),
            color: task.isCompleted
                ? theme.colorScheme.primary
                : theme.colorScheme.outline,
          ),
        ),
        Expanded(
          child: Semantics(
            selected: selected ? true : null,
            child: InkWell(
              onTap: onOpen,
              borderRadius: const BorderRadius.all(Radii.block),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.md),
                child: TaskSummary(item: item, today: today, onFill: selected),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'More actions for ${task.title}',
          onPressed: onMore,
          icon: Icon(
            cupertino ? CupertinoIcons.ellipsis : Icons.more_vert,
            color: muted,
          ),
        ),
      ],
    );
  }
}

/// "Overdue since Tue 6 Oct".
String overdueSince(CivilDate date) => 'Overdue since ${formatCivilDate(date)}';

/// The text of a task row: title, subject, deadline, status and progress. The
/// Tasks list wraps it with the complete toggle and the menu; Today's "Next
/// deadlines" shows it read-only.
class TaskSummary extends StatelessWidget {
  const TaskSummary({
    super.key,
    required this.item,
    required this.today,
    this.onFill = false,
  });

  final TaskListItem item;
  final CivilDate today;

  /// On the selected row's fill, which is the progress track's own color.
  final bool onFill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cupertino = isCupertinoPlatform(theme.platform);
    final task = item.task;
    final subject = item.subject;
    final overdue = task.isOverdueOn(today);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          task.title,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: task.isCompleted ? muted : null,
            decoration: task.isCompleted ? TextDecoration.lineThrough : null,
          ),
        ),
        const SizedBox(height: Space.xs),
        Wrap(
          spacing: Space.md,
          runSpacing: Space.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (subject != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SubjectSwatch(colorIndex: subject.colorIndex),
                  const SizedBox(width: Space.xs),
                  Flexible(
                    child: Text(subject.name, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            // "Overdue since" names the date itself.
            if (task.isCompleted || !overdue)
              Text(
                formatDue(task.deadline),
                style: context.appText.numericSmall.copyWith(color: muted),
              ),
            if (task.isCompleted)
              Text('Completed', style: theme.textTheme.bodySmall)
            else if (overdue)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    cupertino
                        ? CupertinoIcons.exclamationmark_circle
                        : Icons.error_outline,
                    size: 16,
                    color: context.semantic.attention,
                  ),
                  const SizedBox(width: Space.xs),
                  Flexible(
                    child: Text(
                      overdueSince(task.deadline.date),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: context.semantic.attention,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
        if (item.progress.hasTrackedTime || item.progress.hasMilestones) ...[
          const SizedBox(height: Space.sm),
          TaskProgressView(progress: item.progress, onFill: onFill),
        ],
      ],
    );
  }
}
