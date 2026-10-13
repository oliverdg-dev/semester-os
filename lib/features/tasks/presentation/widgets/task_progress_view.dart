import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/time/civil_format.dart';
import '../../domain/task_progress.dart';

/// Copy of the progress lines (UX_FLOWS §4).
abstract final class TaskProgressCopy {
  /// "1 h of 2 h tracked (50%)"; above the estimate the percentage passes
  /// 100, the bar stays full.
  static String tracked(TaskProgress p) =>
      '${formatMinutes(p.trackedMinutes)} of '
      '${formatMinutes(p.estimatedMinutes)} tracked (${p.percent}%)';

  /// "2 of 5 done": milestones, counted on their own.
  static String milestones(TaskProgress p) =>
      '${p.milestonesDone} of ${p.milestonesTotal} done';
}

/// Tracked study time against the estimate as a bar with its numbers, and the
/// milestone count beside it, never mixed (UX_FLOWS §4). Hidden parts: no
/// tracked time (unless [alwaysShowTracked]) and no milestones.
class TaskProgressView extends StatelessWidget {
  const TaskProgressView({
    super.key,
    required this.progress,
    this.alwaysShowTracked = false,
  });

  final TaskProgress progress;

  /// Show "0 m of 2 h tracked" even before any session (the detail view).
  final bool alwaysShowTracked;

  @override
  Widget build(BuildContext context) {
    final showTracked = alwaysShowTracked || progress.hasTrackedTime;
    if (!showTracked && !progress.hasMilestones) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final cupertino = isCupertinoPlatform(theme.platform);
    final muted = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showTracked) ...[
          Semantics(
            label: TaskProgressCopy.tracked(progress),
            excludeSemantics: true,
            child: ClipRRect(
              borderRadius: const BorderRadius.all(Radii.chip),
              child: LinearProgressIndicator(
                value: progress.fraction,
                minHeight: 6,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
          const SizedBox(height: Space.xs),
          Text(TaskProgressCopy.tracked(progress), style: small),
        ],
        if (progress.hasMilestones) ...[
          if (showTracked) const SizedBox(height: Space.xs),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                progress.milestonesComplete
                    ? (cupertino
                          ? CupertinoIcons.checkmark_circle
                          : Icons.task_alt)
                    : (cupertino
                          ? CupertinoIcons.list_bullet
                          : Icons.checklist),
                size: 16,
                color: muted,
              ),
              const SizedBox(width: Space.xs),
              Flexible(
                child: Text(
                  TaskProgressCopy.milestones(progress),
                  style: small,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
