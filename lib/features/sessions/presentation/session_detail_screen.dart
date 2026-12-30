import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/clock_builder.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/grouped_list.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../dashboard/presentation/widgets/today_sessions.dart';
import '../../planner/domain/stored_reasons.dart';
import '../../planner/presentation/why_here.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../application/session_providers.dart';
import '../domain/session_allows.dart';
import '../domain/session_day.dart';
import '../domain/session_timing.dart';
import '../domain/study_session.dart';
import 'session_actions.dart';
import 'session_copy.dart';

/// "Tue 13 Oct, 16:00–17:00" in the student's zone (a session that crosses
/// midnight names both days, joined by "to"), by [sessionSpan].
String sessionWhen(StudySession s, ZoneConverter zone) {
  final span = sessionSpan(s);
  final start = zone.fromInstant(span.start.millisecondsSinceEpoch);
  final end = zone.fromInstant(span.end.millisecondsSinceEpoch);
  final times = end.date == start.date
      ? formatMinuteRange(start.minuteOfDay, end.minuteOfDay)
      : '${formatMinuteOfDay(start.minuteOfDay)} to '
            '${formatCivilDate(end.date)} ${formatMinuteOfDay(end.minuteOfDay)}';
  return '${formatCivilDate(start.date)}, $times';
}

/// The detail of one session (UX_FLOWS §6 "Session detail"): the task, when,
/// how long, its status and what it allows right now ([SessionAllows]).
///
/// - Upcoming: Start now, Pin or Unpin, Edit time, Skip, Remove session.
/// - Missed: the same without Pin.
/// - Parked (studied in part, switched away): Resume, Complete, Skip.
/// - Running or paused: Pause or Resume, Complete, Skip, Open timer.
/// - Completed and skipped: what was studied, nothing to change.
///
/// One filled button leads; Pin, Edit time and Open timer are rows; Skip is a
/// quiet text button (its sheet asks before anything changes); Remove session
/// sits apart at the bottom.
///
/// Every action goes through [SessionActions], so it is single-flight and
/// reports a failure with its code. The screen closes by itself when the
/// session is removed (or its task is deleted) meanwhile.
class SessionDetailScreen extends ConsumerStatefulWidget {
  const SessionDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<SessionDetailScreen> createState() =>
      _SessionDetailScreenState();
}

class _SessionDetailScreenState extends ConsumerState<SessionDetailScreen> {
  bool _seen = false;
  bool _closing = false;

  void _closeWhenGone() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.canPop()) context.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(studySessionsProvider);
    final tasks = ref.watch(taskListProvider);
    final zone = ref.watch(zoneConverterProvider);
    final busy = ref.watch(sessionBusyProvider);

    final Widget body;
    final failed = [sessions, tasks].where((v) => v.hasError && !v.hasValue);
    if (failed.isNotEmpty) {
      body = ErrorState(
        error: failed.first.error!,
        goToToday: true,
        onRetry: () {
          ref.invalidate(studySessionsProvider);
          ref.invalidate(taskListProvider);
        },
      );
    } else if (!sessions.hasValue || !tasks.hasValue) {
      body = const DelayedProgress();
    } else {
      StudySession? session;
      for (final s in sessions.requireValue) {
        if (s.id == widget.id) session = s;
      }
      TaskListItem? item;
      for (final i in tasks.requireValue) {
        if (session != null && i.task.id == session.taskId) item = i;
      }
      if (session == null) {
        if (_seen) _closeWhenGone();
        body = const EmptyStatePage(
          headline: SessionCopy.gone,
          message: SessionCopy.goneHint,
        );
      } else {
        _seen = true;
        final found = session;
        body = ClockBuilder(
          // The moment it reads as missed, or a parked one as paused.
          wake: (now) {
            final nowMs = now.toUtc().millisecondsSinceEpoch;
            final missed = nextMissedAtUtcMs([found], nowMs);
            // "Due in 2 days" counts from today and goes at the deadline.
            final today = zone.fromInstant(nowMs).date;
            final deadline = item?.task.deadline;
            final due = deadline == null
                ? null
                : zone.toInstant(deadline) + Duration.millisecondsPerMinute;
            final next = [
              if (missed != null) missed + 1,
              ?nextParkedPastEndUtcMs([found], nowMs),
              if (due != null) ...[
                zone.toInstant(CivilDateTime(today.addDays(1), 0)),
                if (due > nowMs) due,
              ],
            ]..sort();
            return next.firstOrNull;
          },
          builder: (context, now) => _DetailBody(
            session: found,
            item: item,
            zone: zone,
            nowUtcMs: now.toUtc().millisecondsSinceEpoch,
            busy: busy,
          ),
        );
      }
    }
    return DetailScaffold(title: SessionCopy.detailTitle, body: body);
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({
    required this.session,
    required this.item,
    required this.zone,
    required this.nowUtcMs,
    required this.busy,
  });

  final StudySession session;
  final TaskListItem? item;
  final ZoneConverter zone;
  final int nowUtcMs;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ios = isCupertinoPlatform(Theme.of(context).platform);
    final title = item?.task.title ?? TodaySectionsCopy.unknownTask;
    final when = sessionWhen(session, zone);
    final allows = SessionAllows.of(
      session,
      nowUtcMs,
      taskCompleted: item?.task.isCompleted ?? false,
    );
    final status = TodaySectionsCopy.status(session, nowUtcMs);
    final actions = SessionActions(context, ref, (_) => title);
    final inProgress = session.isLive || isParkedPastEnd(session, nowUtcMs);
    final studied = switch (session.status) {
      SessionStatus.completed ||
      SessionStatus.skipped => formatMinutes(session.actualMinutes ?? 0),
      SessionStatus.paused => formatMinutes(
        elapsedSeconds(session, nowUtcMs) ~/ 60,
      ),
      SessionStatus.planned when session.isParked => formatMinutes(
        elapsedSeconds(session, nowUtcMs) ~/ 60,
      ),
      _ => null,
    };

    VoidCallback? run(VoidCallback f) => busy ? null : f;
    final branchIndex = StatefulNavigationShell.of(context).currentIndex;
    final branch = Routes.branches[branchIndex];

    // One filled action for the state, at most one secondary beside it, and
    // Skip as text.
    final (String, VoidCallback)? primary = allows.pause
        ? (SessionCopy.pause, () => actions.pause(session.id))
        : allows.resume || (allows.start && session.isParked)
        ? (SessionCopy.resume, () => actions.resume(session))
        : allows.start
        ? (SessionCopy.startNow, () => actions.resume(session))
        : null;
    final buttons = [
      if (primary != null)
        AppButton.filled(label: primary.$1, onPressed: run(primary.$2)),
      if (allows.complete)
        AppButton.secondary(
          label: SessionCopy.complete,
          onPressed: run(() => actions.complete(session)),
        ),
      if (allows.skip)
        AppButton.text(
          label: SessionCopy.skip,
          onPressed: run(() => actions.skip(session)),
        ),
    ];

    final rows = [
      if (inProgress)
        _ActionRow(
          label: SessionCopy.openTimer,
          icon: Icons.timer_outlined,
          iosIcon: CupertinoIcons.timer,
          opens: true,
          onTap: run(() => context.pushNamed<void>(Routes.timer(branch))),
        ),
      if (allows.pin)
        _ActionRow(
          label: session.isPinned ? SessionCopy.unpin : SessionCopy.pin,
          icon: session.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
          iosIcon: session.isPinned
              ? CupertinoIcons.pin_fill
              : CupertinoIcons.pin,
          onTap: run(() => actions.togglePin(session)),
        ),
      if (allows.editTime)
        _ActionRow(
          label: SessionCopy.editTime,
          icon: Icons.edit_calendar_outlined,
          iosIcon: CupertinoIcons.calendar,
          opens: true,
          onTap: run(
            () => context.pushNamed<void>(
              Routes.sessionEdit(branch),
              pathParameters: {'id': session.id},
            ),
          ),
        ),
    ];

    final today = zone.fromInstant(nowUtcMs).date;
    // Reasons explain a slot the planner chose and that is still ahead of the
    // student: not one already studied, finished or skipped.
    final task = item?.task;
    final reasons =
        task == null ||
            task.isCompleted ||
            session.status != SessionStatus.planned ||
            session.hasBegun
        ? const <sched.SessionReason>[]
        : sessionReasons(
            session.reasons,
            task: task,
            sessionDate: zone
                .fromInstant(session.plannedStart.millisecondsSinceEpoch)
                .date,
            now: zone.fromInstant(nowUtcMs),
          );

    return FormPage(
      children: [
        FormSection(
          children: [
            _InfoRow(
              label: SessionCopy.task,
              value: title,
              ios: ios,
              numeric: false,
            ),
            if (item?.subject != null)
              _InfoRow(
                label: SessionCopy.subject,
                value: item!.subject!.name,
                ios: ios,
                numeric: false,
              ),
            _InfoRow(label: SessionCopy.when, value: when, ios: ios),
            _InfoRow(
              label: SessionCopy.length,
              value: formatMinutes(session.plannedMinutes),
              ios: ios,
            ),
            _InfoRow(
              label: SessionCopy.status,
              value: status,
              ios: ios,
              numeric: false,
            ),
            if (studied != null)
              _InfoRow(label: SessionCopy.studied, value: studied, ios: ios),
            if (session.status == SessionStatus.planned && !session.isParked)
              _InfoRow(
                label: SessionCopy.pinnedRow,
                value: session.isPinned ? SessionCopy.yes : SessionCopy.no,
                ios: ios,
              ),
          ],
        ),
        if (reasons.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
              ios ? pageGutter(context) : 0,
              0,
              ios ? pageGutter(context) : 0,
              0,
            ),
            child: WhyHere(
              key: ValueKey('why-${session.id}'),
              reasons: reasons,
              subject: '$title, ${spokenRange(when)}',
              dueToday: task != null && !task.isOverdueOn(today),
            ),
          ),
        if (buttons.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
              ios ? pageGutter(context) : 0,
              ios ? Space.lg : 0,
              ios ? pageGutter(context) : 0,
              0,
            ),
            child: Wrap(
              spacing: Space.lg,
              runSpacing: Space.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: buttons,
            ),
          ),
        if (rows.isNotEmpty) FormSection(children: rows),
        // Set apart from everything else, at the bottom.
        if (allows.remove)
          Padding(
            padding: const EdgeInsets.only(top: Space.xl),
            child: FormSection(
              children: [
                _ActionRow(
                  label: SessionCopy.removeSession,
                  icon: Icons.delete_outline,
                  iosIcon: CupertinoIcons.delete,
                  destructive: true,
                  onTap: run(() => actions.remove(session, when: when)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A tappable row: a grouped row on iOS, a list tile on Android. [opens] marks
/// one that leads to another screen.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.label,
    required this.icon,
    required this.iosIcon,
    required this.onTap,
    this.opens = false,
    this.destructive = false,
  });

  final String label;
  final IconData icon;
  final IconData iosIcon;
  final VoidCallback? onTap;
  final bool opens;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final danger = destructive ? destructiveColor(context) : null;
    if (isCupertinoPlatform(theme.platform)) {
      return GroupedRow(
        title: label,
        tinted: !opens,
        tint: danger,
        chevron: opens,
        leading: Icon(
          iosIcon,
          size: 20,
          color: danger ?? theme.colorScheme.primary,
        ),
        onTap: onTap,
      );
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(label),
      trailing: opens ? const Icon(Icons.chevron_right) : null,
      iconColor: danger,
      textColor: danger,
      enabled: onTap != null,
      onTap: onTap,
    );
  }
}

/// A read-only label and value: a grouped row on iOS, a stacked pair on
/// Android. Read as one phrase, "Status, Planned".
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.ios,
    this.numeric = true,
  });

  final String label;
  final String value;
  final bool ios;

  /// Times and lengths use tabular figures.
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    // Only the numeric values are the app's own words; a title or a subject
    // is read as typed.
    final spoken =
        '$label, ${numeric ? spokenDurations(spokenRange(value)) : value}';
    if (ios) {
      return GroupedRow(title: label, value: value, semanticLabel: spoken);
    }
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: spoken,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: numeric
                ? context.appText.numeric
                : theme.textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}
