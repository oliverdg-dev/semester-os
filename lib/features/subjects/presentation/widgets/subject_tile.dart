import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/widgets/subject_swatch.dart';
import '../../domain/subject.dart';

/// One subject in the Subjects list (DESIGN_SYSTEM §7 SubjectRow): swatch,
/// name, course code, task counts and next deadline, and a "more actions"
/// button.
class SubjectTile extends StatelessWidget {
  const SubjectTile({
    super.key,
    required this.summary,
    required this.onOpen,
    required this.onMore,
    this.selected = false,
  });

  final SubjectSummary summary;
  final VoidCallback onOpen;
  final VoidCallback onMore;

  /// Open in the detail pane; announced with the row's tap target.
  final bool selected;

  /// "No tasks yet", "3 tasks, all done" or "2 open · next due Wed 14 Oct".
  static String countsLine(SubjectSummary s) {
    if (s.taskCount == 0) return 'No tasks yet';
    if (s.openTaskCount == 0) {
      return s.taskCount == 1
          ? '1 task, done'
          : '${s.taskCount} tasks, all done';
    }
    final next = s.nextDeadline;
    return '${s.openTaskCount} open'
        '${next == null ? '' : ' · next due ${formatCivilDate(next.date)}'}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subject = summary.subject;
    final muted = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Semantics(
            selected: selected ? true : null,
            child: InkWell(
              onTap: onOpen,
              borderRadius: const BorderRadius.all(Radii.block),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      // Centers the swatch on the first line of the name.
                      padding: const EdgeInsets.only(top: Space.xs),
                      child: SubjectSwatch(
                        colorIndex: subject.colorIndex,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(subject.name, style: theme.textTheme.bodyLarge),
                          if (subject.courseCode != null)
                            Text(
                              subject.courseCode!,
                              style: theme.textTheme.bodySmall,
                            ),
                          const SizedBox(height: Space.xs),
                          Text(
                            countsLine(summary),
                            style: context.appText.numericSmall.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'More actions for ${subject.name}',
          onPressed: onMore,
          icon: Icon(
            isCupertinoPlatform(theme.platform)
                ? CupertinoIcons.ellipsis
                : Icons.more_vert,
            color: muted,
          ),
        ),
      ],
    );
  }
}
