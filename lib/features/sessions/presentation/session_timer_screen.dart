import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/subject_swatch.dart';
import '../../tasks/application/task_providers.dart';
import '../application/session_providers.dart';
import '../domain/session_timing.dart';
import 'session_actions.dart';
import 'session_copy.dart';
import 'working_session_builder.dart';

/// The session timer (UX_FLOWS §7, RESPONSIVE_DESIGN §2): the studied time in
/// large tabular figures against the planned time, the task and subject,
/// Pause or Resume, Complete and Skip. A column on the page margin, centered at most 560 wide.
///
/// It shows the session the student is working on (running, paused, or parked
/// past its end, which reads as paused), the same one as the mini session bar.
/// The clock keeps counting past the planned time and says so once ("Planned
/// time reached", then how far over); nothing stops or completes by itself.
/// The long-running guard asks when the session has run more than an hour past
/// its plan, also on opening after a restart, exactly as on Today. When the
/// session ends (completed or skipped here or elsewhere) the screen closes.
///
/// A screen reader hears the state change (Studying, Paused, Planned time
/// reached) once and the studied time in whole minutes, never every second.
class SessionTimerScreen extends ConsumerStatefulWidget {
  const SessionTimerScreen({super.key});

  @override
  ConsumerState<SessionTimerScreen> createState() => _SessionTimerScreenState();
}

class _SessionTimerScreenState extends ConsumerState<SessionTimerScreen> {
  /// Sessions the long-running prompt already asked about while this screen is
  /// open.
  final _asked = <String>{};

  /// A session was shown at some point, so its absence means it ended.
  bool _seen = false;
  bool _closing = false;

  void _checkGuard(WorkingView working) {
    // Under another route (a sheet's page, the detail) it asks when it is
    // visible again.
    if (!TickerMode.valuesOf(context).enabled) return;
    final session = working.session;
    if (_asked.contains(session.id)) return;
    final nowMs = ref.read(clockProvider).now().toUtc().millisecondsSinceEpoch;
    if (longRunningGuard(session, nowMs) == null) return;
    _asked.add(session.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      SessionActions(
        context,
        ref,
        (_) => working.title,
      ).confirmIfLong(session).then((ran) {
        if (!ran) _asked.remove(session.id);
      });
    });
  }

  void _closeWhenEnded() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.canPop()) context.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    // An action that held the flag may have kept the guard dialog waiting.
    ref.watch(sessionBusyProvider);
    final failed = [
      ref.watch(studySessionsProvider),
      ref.watch(taskListProvider),
    ].where((v) => v.hasError && !v.hasValue);
    if (failed.isNotEmpty) {
      return DetailScaffold(
        title: SessionCopy.timerTitle,
        body: ErrorState(
          error: failed.first.error!,
          goToToday: true,
          onRetry: () {
            ref.invalidate(studySessionsProvider);
            ref.invalidate(taskListProvider);
          },
        ),
      );
    }
    return DetailScaffold(
      title: SessionCopy.timerTitle,
      body: WorkingSessionBuilder(
        onTick: (_, working) {
          if (working != null) _checkGuard(working);
        },
        builder: (context, now, working, loaded) {
          if (!loaded) return const DelayedProgress();
          if (working == null) {
            if (_seen) _closeWhenEnded();
            return const _NoSession();
          }
          _seen = true;
          _checkGuard(working);
          return _TimerBody(working: working, now: now);
        },
      ),
    );
  }
}

class _NoSession extends StatelessWidget {
  const _NoSession();

  @override
  Widget build(BuildContext context) => const SingleChildScrollView(
    padding: EdgeInsets.symmetric(horizontal: Space.gutterCompact),
    child: EmptyState(
      headline: SessionCopy.noSessionHeadline,
      message: SessionCopy.noSessionMessage,
    ),
  );
}

class _TimerBody extends ConsumerWidget {
  const _TimerBody({required this.working, required this.now});

  final WorkingView working;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = working.session;
    final nowMs = now.toUtc().millisecondsSinceEpoch;
    final running = session.status == SessionStatus.active;
    final seconds = elapsedSeconds(session, nowMs);
    final reached = plannedTimeReached(session, nowMs);
    final over = secondsOverPlanned(session, nowMs) ~/ 60;
    final planned = formatMinutes(session.plannedMinutes);
    final theme = Theme.of(context);
    final busy = ref.watch(sessionBusyProvider);
    final actions = SessionActions(context, ref, (_) => working.title);
    final state = !running
        ? SessionCopy.paused
        : reached
        ? SessionCopy.plannedTimeReached
        : SessionCopy.studying;
    final muted = theme.colorScheme.onSurfaceVariant;
    final gutter = pageGutter(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(gutter, Space.lg, gutter, Space.xxl),
        child: Align(
          alignment: AlignmentDirectional.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Space.timerMaxWidth),
            // Stretched, so the content sits on the page margin and no label
            // or state can move it sideways.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    working.title,
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                if (working.item?.subject != null) ...[
                  const SizedBox(height: Space.xs),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SubjectSwatch(
                        colorIndex: working.item!.subject!.colorIndex,
                      ),
                      const SizedBox(width: Space.sm),
                      Flexible(
                        child: Text(
                          working.item!.subject!.name,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: Space.xl),
                // The digits change every second and are hidden from screen
                // readers; the label beside them changes by whole minutes.
                ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          formatClock(seconds),
                          style: context.appText.timer,
                          maxLines: 1,
                        ),
                      ),
                      Text(
                        seconds < Duration.secondsPerHour
                            ? SessionCopy.clockMinutes
                            : SessionCopy.clockHours,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.sm),
                Semantics(
                  container: true,
                  label: spokenDurations(
                    [
                      SessionCopy.spokenProgress(
                        formatMinutes(seconds ~/ 60),
                        planned,
                      ),
                      if (over >= 1) SessionCopy.overLine(formatMinutes(over)),
                    ].join(', '),
                  ),
                  excludeSemantics: true,
                  child: Text(
                    [
                      SessionCopy.plannedLine(planned),
                      if (over >= 1) SessionCopy.overLine(formatMinutes(over)),
                    ].join(' · '),
                    style: context.appText.numeric.copyWith(color: muted),
                  ),
                ),
                const SizedBox(height: Space.md),
                // The state, announced when it changes (not every second).
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Stack(
                    children: [
                      // Room for the longest state, so pausing moves nothing
                      // below. A RichText: not a second "Planned time reached"
                      // for a screen reader or a finder.
                      Visibility(
                        visible: false,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: RichText(
                          textScaler: MediaQuery.textScalerOf(context),
                          text: TextSpan(
                            text: SessionCopy.plannedTimeReached,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                      Text(state, style: theme.textTheme.titleMedium),
                    ],
                  ),
                ),
                const SizedBox(height: Space.xl),
                // Full width, so "Pause" and "Resume" are the same button in
                // the same place.
                AppButton.filled(
                  label: running ? SessionCopy.pause : SessionCopy.resume,
                  expand: true,
                  onPressed: busy
                      ? null
                      : () => running
                            ? actions.pause(session.id)
                            : actions.resume(session),
                ),
                const SizedBox(height: Space.sm),
                Wrap(
                  spacing: Space.lg,
                  runSpacing: Space.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppButton.secondary(
                      label: SessionCopy.complete,
                      onPressed: busy ? null : () => actions.complete(session),
                    ),
                    AppButton.text(
                      label: SessionCopy.skip,
                      onPressed: busy ? null : () => actions.skip(session),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
