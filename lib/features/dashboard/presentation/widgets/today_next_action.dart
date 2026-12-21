import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/time/civil_time.dart';
import '../../../../core/time/zone_converter.dart';
import '../../../../core/widgets/clock_builder.dart';
import '../../../planner/presentation/plan_actions.dart';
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
  });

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

  /// "18:00", "Tomorrow 18:00" or "Wed 14 Oct 18:00".
  String _when(StudySession s) {
    final at = zone.fromInstant(s.plannedStart.millisecondsSinceEpoch);
    final clock = formatMinuteOfDay(at.minuteOfDay);
    if (at.date == today) return clock;
    if (at.date == today.addDays(1)) return 'Tomorrow $clock';
    return '${formatCivilDate(at.date)} $clock';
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
          button(SessionCopy.openTimer, openTimer),
        ],
      ),
      PausedNext(:final session) => NextActionBlock(
        headline: TodayCopy.paused(_title(session)),
        supportingWidget: _ElapsedLine(
          session: session,
          subject: _subject(session),
          paused: true,
        ),
        primary: button(SessionCopy.resume, () => actions.resume(session)),
        secondary: [
          button(SessionCopy.complete, () => actions.complete(session)),
          button(SessionCopy.skip, () => actions.skip(session)),
          button(SessionCopy.openTimer, openTimer),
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
          button(TodayCopy.openPlan, () => context.goNamed(Routes.plan)),
        ],
      ),
      NoTasksNext() => NextActionBlock(
        headline: TodayCopy.noTasksHeadline,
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
        detail: next == null
            ? null
            : TodayCopy.nextSession(_title(next), _when(next)),
        primary: next == null
            ? button(TodayCopy.planTomorrow, plan)
            : button(TodayCopy.openPlan, () => context.goNamed(Routes.plan)),
      ),
    };
  }
}

/// A supporting line with tabular figures.
class _Numeric extends StatelessWidget {
  const _Numeric(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: context.appText.numeric.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// "12:34 of 50 m · Biology" while running (one timer, a tick a second),
/// "12:34 so far · Biology" paused (no timer at all). A screen reader hears the
/// whole minutes only, so it is not told every second: the ticking text is
/// hidden from it and the label changes once a minute.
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
        return Semantics(
          label: paused ? '$minutes so far$tail' : '$minutes of $planned$tail',
          excludeSemantics: true,
          child: _Numeric(
            paused
                ? '${TodayCopy.soFar(seconds)}$tail'
                : '${formatClock(seconds)} of $planned$tail',
          ),
        );
      },
    );
  }
}
