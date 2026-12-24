import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/subject_swatch.dart';
import '../../sessions/domain/session_day.dart';
import '../../sessions/domain/study_session.dart';
import '../../sessions/presentation/session_status.dart';
import '../../tasks/domain/task.dart';
import '../domain/plan_days.dart';
import 'plan_copy.dart';

/// One day of an agenda: its heading, then its sessions (or [emptyText] when
/// the day has none and the caller wants the day shown anyway).
class PlanAgendaDay extends StatelessWidget {
  const PlanAgendaDay({
    super.key,
    required this.date,
    required this.sessions,
    required this.today,
    required this.zone,
    required this.nowUtcMs,
    required this.tasks,
    this.emptyText,
    this.plannedMinutes = 0,
    required this.dailyLimitMinutes,
  });

  final CivilDate date;
  final List<StudySession> sessions;
  final CivilDate today;
  final ZoneConverter zone;
  final int nowUtcMs;
  final Map<String, TaskListItem> tasks;
  final String? emptyText;

  /// The day's planned minutes beside the heading (the day chosen in the strip,
  /// whose bar alone gives no number, and any day over the limit); none when 0.
  final int plannedMinutes;
  final int dailyLimitMinutes;

  String get _heading {
    final text = formatCivilDate(date);
    if (date == today) return 'Today, $text';
    if (date == today.addDays(1)) return 'Tomorrow, $text';
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: Space.lg, bottom: Space.xs),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: Space.md,
            children: [
              Semantics(
                header: true,
                container: true,
                child: Text(_heading, style: theme.textTheme.titleSmall),
              ),
              if (plannedMinutes > 0)
                Text(
                  PlanCopy.load(plannedMinutes, dailyLimitMinutes),
                  semanticsLabel: spokenDurations(
                    PlanCopy.load(plannedMinutes, dailyLimitMinutes),
                  ),
                  style: context.appText.numericSmall.copyWith(
                    color: isOverDailyLimit(plannedMinutes, dailyLimitMinutes)
                        ? context.semantic.capacity
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        if (sessions.isEmpty && emptyText != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.md),
            child: Text(
              emptyText!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final s in sessions) ...[
          const Divider(height: 1),
          PlanSessionRow(
            session: s,
            zone: zone,
            nowUtcMs: nowUtcMs,
            item: tasks[s.taskId],
            day: date,
          ),
        ],
      ],
    );
  }
}

/// One session as a row: title, time range and length, subject, status with
/// its icon (never colour alone) and "Pinned". It is one node for a screen
/// reader and opens the session's detail.
class PlanSessionRow extends StatelessWidget {
  const PlanSessionRow({
    super.key,
    required this.session,
    required this.zone,
    required this.nowUtcMs,
    required this.item,
    this.day,
  });

  final StudySession session;
  final ZoneConverter zone;
  final int nowUtcMs;
  final TaskListItem? item;

  /// The day the row is listed under; a session that began on another says so.
  final CivilDate? day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final muted = theme.colorScheme.onSurfaceVariant;
    final span = sessionSpan(session);
    final start = zone.fromInstant(span.start.millisecondsSinceEpoch);
    final end = zone.fromInstant(span.end.millisecondsSinceEpoch);
    final status = sessionStatusLabel(session, nowUtcMs);
    final title = item?.task.title ?? PlanCopy.unknownTask;
    final from = day == null || start.date == day
        ? ''
        : '${formatCivilDate(start.date)}, ';
    final detail =
        '$from${PlanCopy.sessionRange(start, end)} · '
        '${formatMinutes(session.plannedMinutes)}';
    void open() => Routes.openSession(context, session.id);
    return Semantics(
      container: true,
      button: true,
      label: PlanCopy.sessionLabel(
        title: title,
        start: start,
        end: end,
        status: status,
        subject: item?.subject?.name,
        isPinned: session.isPinned,
      ),
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.bodyLarge),
              Text(
                detail,
                style: context.appText.numericSmall.copyWith(color: muted),
              ),
              if (item?.subject case final subject?)
                SubjectLine(name: subject.name, colorIndex: subject.colorIndex),
              Wrap(
                spacing: Space.md,
                children: [
                  _IconWord(
                    icon: sessionStatusIcon(ios: ios, status: status),
                    text: status,
                  ),
                  if (session.isPinned)
                    _IconWord(
                      icon: ios ? CupertinoIcons.pin : Icons.push_pin,
                      text: PlanCopy.pinned,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconWord extends StatelessWidget {
  const _IconWord({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: muted),
        const SizedBox(width: Space.xs),
        Flexible(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
      ],
    );
  }
}
