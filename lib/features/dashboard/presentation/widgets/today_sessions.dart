import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../app/router.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/domain/statuses.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/time/zone_converter.dart';
import '../../../../core/widgets/subject_swatch.dart';
import '../../../sessions/domain/session_timing.dart';
import '../../../sessions/domain/study_session.dart';
import '../../../subjects/domain/subject.dart';

/// Copy of the lists and progress on Today (UX_FLOWS §3, DESIGN_SYSTEM §11).
abstract final class TodaySectionsCopy {
  static const sessionsHeader = "Today's sessions";
  static const noSessionsToday = 'No sessions today.';
  static const unknownTask = 'A deleted task';

  /// "1 h 40 m of 3 h studied today"; with nothing planned, just what was
  /// studied ("2 h studied today"), never "0 of 0".
  static String progress(int studied, int planned) => planned > 0
      ? '${formatMinutes(studied)} of ${formatMinutes(planned)} studied today'
      : '${formatMinutes(studied)} studied today';

  /// Planned, Active, Paused, Completed, Skipped or Missed (DESIGN_SYSTEM §11).
  static String status(StudySession s, int nowUtcMs) {
    if (isMissed(s, nowUtcMs)) return 'Missed';
    if (isParkedPastEnd(s, nowUtcMs)) return 'Paused';
    return switch (s.status) {
      SessionStatus.planned => 'Planned',
      SessionStatus.active => 'Active',
      SessionStatus.paused => 'Paused',
      SessionStatus.completed => 'Completed',
      SessionStatus.skipped => 'Skipped',
    };
  }
}

/// Today's sessions in time order (DESIGN_SYSTEM §7 SessionListTile): time
/// range, task, subject and a status word with its icon, never colour alone.
/// A row opens the session's detail.
class TodaySessions extends StatelessWidget {
  const TodaySessions({
    super.key,
    required this.sessions,
    required this.titles,
    required this.subjects,
    required this.zone,
    required this.nowUtcMs,
  });

  final List<StudySession> sessions;
  final Map<String, String> titles;
  final Map<String, Subject?> subjects;
  final ZoneConverter zone;
  final int nowUtcMs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            TodaySectionsCopy.sessionsHeader,
            style: theme.textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: Space.xs),
        if (sessions.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.md),
            child: Text(
              TodaySectionsCopy.noSessionsToday,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final s in sessions) ...[
          _SessionTile(
            session: s,
            title: titles[s.taskId] ?? TodaySectionsCopy.unknownTask,
            subject: subjects[s.taskId],
            zone: zone,
            nowUtcMs: nowUtcMs,
          ),
          const Divider(),
        ],
      ],
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({
    required this.session,
    required this.title,
    required this.subject,
    required this.zone,
    required this.nowUtcMs,
  });

  final StudySession session;
  final String title;
  final Subject? subject;
  final ZoneConverter zone;
  final int nowUtcMs;

  String _clock(DateTime at) => formatMinuteOfDay(
    zone.fromInstant(at.millisecondsSinceEpoch).minuteOfDay,
  );

  IconData _icon(bool ios, String status) => switch (status) {
    'Active' => ios ? CupertinoIcons.play_circle : Icons.play_circle_outline,
    'Paused' => ios ? CupertinoIcons.pause_circle : Icons.pause_circle_outline,
    'Completed' =>
      ios ? CupertinoIcons.checkmark_circle : Icons.check_circle_outline,
    'Skipped' => ios ? CupertinoIcons.forward_end : Icons.skip_next_outlined,
    'Missed' => ios ? CupertinoIcons.calendar_badge_minus : Icons.event_busy,
    _ => ios ? CupertinoIcons.clock : Icons.schedule,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final muted = theme.colorScheme.onSurfaceVariant;
    final status = TodaySectionsCopy.status(session, nowUtcMs);
    final range =
        '${_clock(session.plannedStart)}–${_clock(session.plannedEnd)}';
    final spoken =
        '${_clock(session.plannedStart)} to ${_clock(session.plannedEnd)}, '
        '$title${subject == null ? '' : ', ${subject!.name}'}, $status';
    void open() => Routes.openSession(context, session.id);
    return Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        onTap: open,
        borderRadius: const BorderRadius.all(Radii.block),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: Space.md,
                runSpacing: Space.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(range, style: context.appText.numeric),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_icon(ios, status), size: 16, color: muted),
                      const SizedBox(width: Space.xs),
                      Flexible(
                        child: Text(
                          status,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              Text(title, style: theme.textTheme.bodyLarge),
              if (subject != null) ...[
                const SizedBox(height: Space.xs),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SubjectSwatch(colorIndex: subject!.colorIndex),
                    const SizedBox(width: Space.xs),
                    Flexible(
                      child: Text(
                        subject!.name,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "1 h 40 m of 3 h studied today" with a bar (DESIGN_SYSTEM §7: the same
/// bar as a task's progress). The bar never passes full; without a plan there
/// is no bar.
class TodayProgressView extends StatelessWidget {
  const TodayProgressView({
    super.key,
    required this.studiedMinutes,
    required this.plannedMinutes,
    required this.fraction,
  });

  final int studiedMinutes;
  final int plannedMinutes;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = TodaySectionsCopy.progress(studiedMinutes, plannedMinutes);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (plannedMinutes > 0) ...[
            ClipRRect(
              borderRadius: const BorderRadius.all(Radii.chip),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: Space.sm,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: Space.xs),
          ],
          Text(text, style: context.appText.numeric),
        ],
      ),
    );
  }
}
