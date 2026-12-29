import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/statuses.dart';
import '../../../core/widgets/clock_builder.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../application/session_providers.dart';
import '../domain/session_timing.dart';
import '../domain/study_session.dart';

/// The session being worked on with its task, for the mini session bar and the
/// timer screen.
final class WorkingView {
  const WorkingView(this.session, this.item);

  final StudySession session;

  /// Null when the task list has not caught up.
  final TaskListItem? item;

  String get title => item?.task.title ?? 'a deleted task';
  String? get subject => item?.subject?.name;

  /// A paused session of a completed task is only finished, never resumed
  /// ([workingSession] already leaves out parked ones).
  bool get canResume => !(item?.task.isCompleted ?? false);
}

/// Builds from the session the student is working on ([workingSession]: the
/// running or paused one, or a parked one past its end) and the app clock.
///
/// It owns the one timer of its screen (a [ClockBuilder]): a tick a second
/// while a session runs, otherwise one wake for the moment a parked session
/// starts reading as paused. Nothing ticks while the widget is hidden or the
/// app is in the background, and nothing is written per tick. [loaded] is
/// false until the sessions and tasks have arrived, so a screen never shows
/// "no session" for one that is simply still loading.
class WorkingSessionBuilder extends ConsumerWidget {
  const WorkingSessionBuilder({
    super.key,
    required this.builder,
    this.onTick,
    this.ticks = true,
  });

  /// False for a builder that only asks which session there is: it wakes when a
  /// parked one starts reading as paused, not every second.
  final bool ticks;

  final Widget Function(
    BuildContext context,
    DateTime now,
    WorkingView? working,
    bool loaded,
  )
  builder;

  /// Runs on every wake with the session at that time (or null).
  final void Function(DateTime now, WorkingView? working)? onTick;

  WorkingView? _find(WidgetRef ref, DateTime now) {
    final sessions = ref.read(studySessionsProvider).value;
    final tasks = ref.read(taskListProvider).value;
    if (sessions == null || tasks == null) return null;
    final session = workingSession(
      sessions,
      now.toUtc().millisecondsSinceEpoch,
      openTaskIds: {
        for (final i in tasks)
          if (!i.task.isCompleted) i.task.id,
      },
    );
    if (session == null) return null;
    TaskListItem? item;
    for (final i in tasks) {
      if (i.task.id == session.taskId) item = i;
    }
    return WorkingView(session, item);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(studySessionsProvider);
    final tasks = ref.watch(taskListProvider);
    final loaded = sessions.hasValue && tasks.hasValue;
    return ClockBuilder(
      wake: (now) {
        final nowMs = now.toUtc().millisecondsSinceEpoch;
        final working = _find(ref, now);
        if (ticks && working?.session.status == SessionStatus.active) {
          return nowMs + 1000;
        }
        return nextParkedPastEndUtcMs(sessions.value ?? const [], nowMs);
      },
      onTick: onTick == null ? null : (now) => onTick!(now, _find(ref, now)),
      builder: (context, now) => builder(context, now, _find(ref, now), loaded),
    );
  }
}
