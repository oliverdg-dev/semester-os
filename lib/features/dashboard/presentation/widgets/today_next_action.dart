import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/time/civil_time.dart';
import '../../../../core/time/zone_converter.dart';
import '../../../../core/widgets/clock_builder.dart';
import '../../../planner/presentation/plan_actions.dart';
import '../../../sessions/domain/session_day.dart';
import '../../../sessions/domain/session_timing.dart';
import '../../../sessions/domain/study_session.dart';
import '../../../sessions/presentation/session_actions.dart';
import '../../../sessions/presentation/session_copy.dart';
import '../../../tasks/domain/task.dart';
import '../../../tasks/presentation/quick_add_sheet.dart';
import '../../domain/next_action.dart';
import '../today_copy.dart';
import 'next_action_block.dart';

/// The next-action block for [action] (UX_FLOWS §3): one headline, one
/// supporting line and one primary button, with the secondary actions of the
/// state. Every button does something; while a session action runs they are
/// all disabled.
class TodayNextAction extends ConsumerWidget {
  const TodayNextAction({
    super.key,
    required this.action,
    required this.tasks,
    required this.studiedTodayMinutes,
    required this.today,
    required this.zone,
    required this.actions,
    required this.hadTask,
  });

  /// Whether a task was ever added, deleted ones included.
  final bool hadTask;

  final NextAction action;

  /// Every task by id (titles and subjects of sessions).
  final Map<String, TaskListItem> tasks;
  final int studiedTodayMinutes;
  final CivilDate today;
  final ZoneConverter zone;
  final SessionActions actions;

  String _title(StudySession s) =>
      tasks[s.taskId]?.task.title ?? 'a deleted task';

  String? _subject(StudySession s) => tasks[s.taskId]?.subject?.name;

  bool _done(StudySession s) => tasks[s.taskId]?.task.isCompleted ?? false;

  /// "18:00", "Tomorrow 18:00" or "Wed 14 Oct 18:00". A session that has begun
  /// (parked) says so, with when it did: "Started Mon 12 Oct 19:54".
  String _when(StudySession s) {
    final at = zone.fromInstant(sessionSpan(s).start.millisecondsSinceEpoch);
    final clock = formatMinuteOfDay(at.minuteOfDay);
    final when = at.date == today
        ? clock
        : at.date == today.addDays(1)
        ? 'Tomorrow $clock'
        : '${formatCivilDate(at.date)} $clock';
    return s.startedAt == null ? when : TodayCopy.started(when);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(sessionBusyProvider);
    VoidCallback? run(VoidCallback f) => busy ? null : f;
    NextActionButton button(String label, VoidCallback f) =>
        NextActionButton(label, run(f));
    void openTimer() => context.pushNamed<void>(Routes.timerHere(context));
    void plan() =>
        startPlanning(GoRouter.of(context), ProviderScope.containerOf(context));

    // The two-column layout of a medium window is too narrow for three buttons.
    final narrowColumn =
        WidthClass.ofSize(MediaQuery.sizeOf(context)) == WidthClass.medium;

    return switch (action) {
      ActiveNext(:final session) => NextActionBlock(
        headline: TodayCopy.studying(_title(session)),
        supportingWidget: _ElapsedLine(
          session: session,
          subject: _subject(session),
        ),
        primary: button(SessionCopy.pause, () => actions.pause(session.id)),
        secondary: [
          button(SessionCopy.complete, () => actions.complete(session)),
          narrowColumn
              ? button(
                  SessionCopy.more,
                  () => actions.more(session, openTimer: openTimer),
                )
              : button(SessionCopy.openTimer, openTimer),
        ],
      ),
      PausedNext(:final session) => NextActionBlock(
        headline: TodayCopy.paused(_title(session)),
        supportingWidget: _ElapsedLine(
          session: session,
          subject: _subject(session),
          paused: true,
        ),
        // A completed task's session is only finished, never resumed.
        primary: _done(session)
            ? button(SessionCopy.complete, () => actions.complete(session))
            : button(SessionCopy.resume, () => actions.resume(session)),
        secondary: [
          if (!_done(session))
            button(SessionCopy.complete, () => actions.complete(session)),
          // "Open timer" is inside More here: three buttons would wrap on a
          // phone.
          button(
            SessionCopy.more,
            () => actions.more(session, openTimer: openTimer),
          ),
        ],
      ),
      UpcomingNext(:final session) => NextActionBlock(
        headline: TodayCopy.next(_title(session)),
        supportingWidget: _Numeric(
          [
            _when(session),
            formatMinutes(session.plannedMinutes),
            ?_subject(session),
          ].join(' · '),
          spoken: [
            _when(session),
            spokenDurations(formatMinutes(session.plannedMinutes)),
            ?_subject(session),
          ].join(' · '),
        ),
        primary: button(SessionCopy.startNow, () => actions.start(session.id)),
        secondary: [
          button(
            SessionCopy.details,
            () => Routes.openSession(context, session.id),
          ),
        ],
      ),
      WelcomeBackNext(:final task) => NextActionBlock(
        headline: TodayCopy.welcomeBackHeadline,
        supporting: TodayCopy.welcomeBackSupporting,
        primary: button(TodayCopy.replan, plan),
        // A re-plan that can place nothing must not be the only way out.
        secondary: [
          button(TodayCopy.studyNow, () => actions.studyNow(task.id)),
        ],
      ),
      SlippedNext() => NextActionBlock(
        headline: TodayCopy.slippedHeadline,
        supporting: TodayCopy.slippedSupporting,
        primary: button(TodayCopy.replan, plan),
      ),
      NoSessionsNext(:final task) => NextActionBlock(
        headline: TodayCopy.noSessionsHeadline,
        supporting: TodayCopy.nextDeadline(task, today),
        detail: TodayCopy.nextDeadlineWhen(task, today),
        primary: button(TodayCopy.studyNow, () => actions.studyNow(task.id)),
        secondary: [
          button(
            TodayCopy.openPlan,
            () => goToTabRoot(GoRouter.of(context), Routes.plan),
          ),
        ],
      ),
      NoTasksNext() => NextActionBlock(
        headline: hadTask
            ? TodayCopy.noOpenTasksHeadline
            : TodayCopy.noTasksHeadline,
        supporting: TodayCopy.noTasksSupporting,
        primary: button(TodayCopy.quickAdd, () => showQuickAdd(context)),
      ),
      NoStudyTimesNext() => NextActionBlock(
        headline: TodayCopy.noStudyTimesHeadline,
        supporting: TodayCopy.noStudyTimesSupporting,
        primary: button(
          TodayCopy.setStudyTimes,
          () => context.pushNamed(Routes.studyTimesHere(context)),
        ),
      ),
      AllDoneNext(:final next) => NextActionBlock(
        headline: TodayCopy.allDoneHeadline,
        supporting: TodayCopy.studiedToday(studiedTodayMinutes),
        spokenSupporting: spokenDurations(
          TodayCopy.studiedToday(studiedTodayMinutes),
        ),
        detail: next == null
            ? null
            : TodayCopy.nextSession(_title(next), _when(next)),
        primary: next == null
            ? button(TodayCopy.planTomorrow, plan)
            : button(
                TodayCopy.openPlan,
                () => goToTabRoot(GoRouter.of(context), Routes.plan),
              ),
      ),
    };
  }
}

/// A supporting line with tabular figures.
class _Numeric extends StatelessWidget {
  const _Numeric(this.text, {required this.spoken});

  final String text;

  /// [text] with its durations in words, the subject's name as typed.
  final String spoken;

  @override
  Widget build(BuildContext context) => Text(
    text,
    semanticsLabel: spoken,
    style: context.appText.numeric.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// "12 m of 50 m · Biology" while running (one timer), "12 m so far · Biology"
/// paused (no timer at all). Whole minutes: a clock form would read as seconds
/// beside a timer.
class _ElapsedLine extends StatelessWidget {
  const _ElapsedLine({
    required this.session,
    required this.subject,
    this.paused = false,
  });

  final StudySession session;
  final String? subject;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    return ClockBuilder(
      // A running session ticks each second; a paused one never.
      wake: (now) => paused ? null : now.toUtc().millisecondsSinceEpoch + 1000,
      builder: (context, now) {
        final seconds = elapsedSeconds(
          session,
          now.toUtc().millisecondsSinceEpoch,
        );
        final planned = formatMinutes(session.plannedMinutes);
        final tail = subject == null ? '' : ' · $subject';
        final minutes = formatMinutes(seconds ~/ 60);
        final line = paused ? '$minutes so far' : '$minutes of $planned';
        return _Numeric('$line$tail', spoken: '${spokenDurations(line)}$tail');
      },
    );
  }
}
