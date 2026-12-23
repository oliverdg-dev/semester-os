import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/subject_swatch.dart';
import '../../sessions/domain/study_session.dart';
import '../../tasks/domain/task.dart';
import '../domain/remaining_effort.dart';
import 'plan_agenda.dart';
import 'plan_copy.dart';

/// The tray beside the 7-day grid, and below the plan in the other layouts: open tasks with work no session covers
/// ([unscheduledWork], the same test as Today's overdue banner), each with the
/// minutes left to plan.
class UnscheduledTray extends StatelessWidget {
  const UnscheduledTray({
    super.key,
    required this.work,
    required this.items,
    this.showHeader = true,
    this.offerAddTime = true,
  });

  final List<UnscheduledWork> work;
  final Map<String, TaskListItem> items;
  final bool showHeader;

  /// False where the page already offers study times as its action.
  final bool offerAddTime;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeader) ...[
            Semantics(
              header: true,
              container: true,
              child: Text(
                PlanCopy.trayHeader,
                style: theme.textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: Space.xs),
          ],
          if (work.isNotEmpty && offerAddTime)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton.text(
                label: PlanCopy.addStudyTime,
                onPressed: () =>
                    context.pushNamed(Routes.studyTimesHere(context)),
              ),
            ),
          if (work.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Text(
                PlanCopy.trayEmpty,
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
          for (final w in work) ...[
            const Divider(height: 1),
            _TrayRow(
              work: w,
              subject: items[w.task.id]?.subject?.name,
              item: items[w.task.id],
            ),
          ],
        ],
      ),
    );
  }
}

class _TrayRow extends StatelessWidget {
  const _TrayRow({
    required this.work,
    required this.subject,
    required this.item,
  });

  final UnscheduledWork work;
  final String? subject;
  final TaskListItem? item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: PlanCopy.trayLabel(work.task.title, work.minutes, subject),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(work.task.title, style: theme.textTheme.bodyLarge),
            Text(
              PlanCopy.notPlanned(work.minutes),
              style: context.appText.numericSmall.copyWith(color: muted),
            ),
            if (item?.subject != null)
              Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SubjectSwatch(colorIndex: item!.subject!.colorIndex),
                    const SizedBox(width: Space.xs),
                    Flexible(
                      child: Text(
                        item!.subject!.name,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The missed history: sessions that ended without being started, most recent
/// first, behind a header that says how many. Collapsed until opened; a row
/// opens the session's detail, where Start now, Edit time, Skip and Remove
/// wait. No motion, so reduced motion needs nothing.
class MissedHistoryGroup extends StatefulWidget {
  const MissedHistoryGroup({
    super.key,
    required this.sessions,
    required this.tasks,
    required this.zone,
    required this.nowUtcMs,
  });

  final List<StudySession> sessions;
  final Map<String, TaskListItem> tasks;
  final ZoneConverter zone;
  final int nowUtcMs;

  @override
  State<MissedHistoryGroup> createState() => _MissedHistoryGroupState();
}

class _MissedHistoryGroupState extends State<MissedHistoryGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final title = PlanCopy.missedTitle(widget.sessions.length);
    void toggle() => setState(() => _open = !_open);
    return Padding(
      padding: const EdgeInsets.only(top: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            container: true,
            button: true,
            expanded: _open,
            label: title,
            excludeSemantics: true,
            onTap: toggle,
            child: InkWell(
              onTap: toggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Space.minTarget),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(title, style: theme.textTheme.titleMedium),
                    ),
                    Icon(
                      _open
                          ? (ios
                                ? CupertinoIcons.chevron_up
                                : Icons.expand_less)
                          : (ios
                                ? CupertinoIcons.chevron_down
                                : Icons.expand_more),
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_open)
            for (final s in widget.sessions) ...[
              const Divider(height: 1),
              PlanSessionRow(
                session: s,
                zone: widget.zone,
                nowUtcMs: widget.nowUtcMs,
                item: widget.tasks[s.taskId],
              ),
            ],
        ],
      ),
    );
  }
}
