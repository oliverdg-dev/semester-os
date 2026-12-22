import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/clock_builder.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/grouped_list.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../dashboard/presentation/widgets/today_sessions.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../application/session_providers.dart';
import '../domain/session_allows.dart';
import '../domain/session_timing.dart';
import '../domain/study_session.dart';
import 'session_actions.dart';
import 'session_copy.dart';

/// "Tue 13 Oct, 16:00 to 17:00" in the student's zone (a session that crosses
/// midnight names both days).
String sessionWhen(StudySession s, ZoneConverter zone) {
  final start = zone.fromInstant(s.plannedStart.millisecondsSinceEpoch);
  final end = zone.fromInstant(s.plannedEnd.millisecondsSinceEpoch);
  final endText = end.date == start.date
      ? formatMinuteOfDay(end.minuteOfDay)
      : '${formatCivilDate(end.date)} ${formatMinuteOfDay(end.minuteOfDay)}';
  return '${formatCivilDate(start.date)}, '
      '${formatMinuteOfDay(start.minuteOfDay)} to $endText';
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
        body = const Padding(
          padding: EdgeInsets.symmetric(horizontal: Space.gutterCompact),
          child: EmptyState(
            headline: SessionCopy.gone,
            message: SessionCopy.goneHint,
          ),
        );
      } else {
        _seen = true;
        final found = session;
        body = ClockBuilder(
          // The moment it reads as missed, or a parked one as paused.
          wake: (now) {
            final nowMs = now.toUtc().millisecondsSinceEpoch;
            final missed = nextMissedAtUtcMs([found], nowMs);
            final parked = nextParkedPastEndUtcMs([found], nowMs);
            final at = missed == null ? null : missed + 1;
            if (at == null) return parked;
            return parked == null || at < parked ? at : parked;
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
    final allows = SessionAllows.of(session, nowUtcMs);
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
    Widget action(
      String label,
      IconData icon,
      IconData iosIcon,
      VoidCallback f,
    ) => InlineActionButton(
      label: label,
      icon: icon,
      iosIcon: iosIcon,
      onPressed: run(f),
    );

    final branchIndex = StatefulNavigationShell.of(context).currentIndex;
    final branch = Routes.branches[branchIndex];

    final buttons = [
      if (allows.start)
        action(
          session.isParked ? SessionCopy.resume : SessionCopy.startNow,
          Icons.play_arrow,
          CupertinoIcons.play_fill,
          () => actions.resume(session),
        ),
      if (allows.pause)
        action(
          SessionCopy.pause,
          Icons.pause,
          CupertinoIcons.pause_fill,
          () => actions.pause(session.id),
        ),
      if (allows.resume)
        action(
          SessionCopy.resume,
          Icons.play_arrow,
          CupertinoIcons.play_fill,
          () => actions.resume(session),
        ),
      if (allows.complete)
        action(
          SessionCopy.complete,
          Icons.check,
          CupertinoIcons.checkmark,
          () => actions.complete(session),
        ),
      if (inProgress)
        action(
          SessionCopy.openTimer,
          Icons.timer_outlined,
          CupertinoIcons.timer,
          () => context.pushNamed<void>(Routes.timer(branch)),
        ),
      if (allows.pin)
        action(
          session.isPinned ? SessionCopy.unpin : SessionCopy.pin,
          session.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
          session.isPinned ? CupertinoIcons.pin_fill : CupertinoIcons.pin,
          () => actions.togglePin(session),
        ),
      if (allows.editTime)
        action(
          SessionCopy.editTime,
          Icons.edit_calendar_outlined,
          CupertinoIcons.calendar,
          () => context.pushNamed<void>(
            Routes.sessionEdit(branch),
            pathParameters: {'id': session.id},
          ),
        ),
      if (allows.skip)
        action(
          SessionCopy.skip,
          Icons.skip_next_outlined,
          CupertinoIcons.forward_end,
          () => actions.skip(session),
        ),
      if (allows.remove)
        action(
          SessionCopy.removeSession,
          Icons.delete_outline,
          CupertinoIcons.delete,
          () => actions.remove(session, when: when),
        ),
    ];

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
        if (buttons.isNotEmpty) FormSection(children: buttons),
      ],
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
    if (ios) {
      return GroupedRow(
        title: label,
        value: value,
        semanticLabel: '$label, $value',
      );
    }
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: '$label, $value',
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
