import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../application/session_providers.dart';
import '../application/session_service.dart';
import '../domain/session_state_machine.dart';
import '../domain/session_timing.dart';
import '../domain/study_session.dart';
import 'session_copy.dart';
import 'session_sheets.dart';

/// True while a session action runs: every session button is disabled and a
/// second tap starts nothing (the flag is taken before the first await).
final sessionBusyProvider = NotifierProvider<SessionBusy, bool>(
  SessionBusy.new,
);

class SessionBusy extends Notifier<bool> {
  @override
  bool build() => false;

  /// Takes the flag; false when an action already holds it.
  bool acquire() {
    if (state) return false;
    state = true;
    return true;
  }

  void release() {
    if (ref.mounted) state = false;
  }
}

/// What the buttons of Today do to sessions: start, pause, resume, complete,
/// skip and "Study now", with the prompts each needs (UX_FLOWS §7). The
/// service holds the rules; this asks the student and reports a failure with
/// its code. One action runs at a time.
///
/// [titles] names a task for the prompts (the live session's task).
class SessionActions {
  SessionActions(this.context, this.ref, this.titles);

  final BuildContext context;
  final WidgetRef ref;
  final String? Function(String taskId) titles;

  SessionService get _service => ref.read(sessionServiceProvider);

  /// Runs [body] unless an action runs (then false); a failure is told with
  /// its code and leaves everything as it was.
  Future<bool> _exclusive(Future<void> Function() body) async {
    final busy = ref.read(sessionBusyProvider.notifier);
    if (!busy.acquire()) return false;
    try {
      await body();
    } on Object catch (error, stack) {
      if (context.mounted) reportFailure(context, ref, error, stack);
    } finally {
      busy.release();
    }
    return true;
  }

  /// Starts a planned session ("Start now").
  Future<void> start(String sessionId) => _exclusive(
    () => _startFlow(
      (mode, minutes) =>
          _service.start(sessionId, switchMode: mode, finishedMinutes: minutes),
    ),
  );

  /// "Study now": an ad-hoc session for [taskId], starting now.
  Future<void> studyNow(String taskId) => _exclusive(
    () => _startFlow(
      (mode, minutes) =>
          _service.studyNow(taskId, switchMode: mode, finishedMinutes: minutes),
    ),
  );

  Future<void> pause(String sessionId) =>
      _exclusive(() => _service.pause(sessionId));

  /// Resumes [session]. A parked one (planned, studied time kept) continues by
  /// starting again, with the same switch prompt as any start.
  Future<void> resume(StudySession session) =>
      session.status == SessionStatus.planned
      ? start(session.id)
      : _exclusive(() => _service.resume(session.id));

  /// Completes [session]: the long-running guard asks first when it applies,
  /// otherwise the Complete sheet with the elapsed minutes.
  Future<void> complete(StudySession session) => _exclusive(() async {
    final guard = await _service.guardFor(session.id);
    if (!context.mounted) return;
    if (guard != null) {
      final minutes = await _askLongSession(session, guard);
      if (minutes != null) {
        await _service.complete(session.id, actualMinutes: minutes);
      }
      return;
    }
    await showCompleteSheet(
      context,
      taskTitle: titles(session.taskId),
      prefillMinutes: defaultActualMinutes(_elapsed(session)),
      onSave: (minutes) =>
          _service.complete(session.id, actualMinutes: minutes),
    );
  });

  /// Asks about a session left running far past its plan, when it is (Today
  /// calls this when it opens, also after a restart). Saving completes it.
  /// False when another action held the flag: nothing was asked, ask again.
  Future<bool> confirmIfLong(StudySession session) => _exclusive(() async {
    final guard = await _service.guardFor(session.id);
    if (guard == null || !context.mounted) return;
    final minutes = await _askLongSession(session, guard);
    if (minutes != null) {
      await _service.complete(session.id, actualMinutes: minutes);
    }
  });

  /// Skips [session] after the Skip sheet ("Didn't start" or "Studied some").
  Future<void> skip(StudySession session) =>
      _exclusive(() => _skipSheet(session));

  /// The "More" action of a Today block: "Open timer", and Skip, then the Skip
  /// sheet. A second tap on More opens nothing.
  Future<void> more(StudySession session, {required VoidCallback openTimer}) =>
      _exclusive(() async {
        final skip = await showActionList<bool>(
          context,
          title: SessionCopy.moreTitle,
          actions: [
            const AdaptiveAction(
              label: SessionCopy.openTimer,
              value: false,
              icon: Icons.timer_outlined,
            ),
            const AdaptiveAction(
              label: SessionCopy.skip,
              value: true,
              icon: Icons.skip_next_outlined,
            ),
          ],
          cancelLabel: SessionCopy.cancel,
        );
        if (skip == null || !context.mounted) return;
        if (skip) {
          await _skipSheet(session);
        } else {
          openTimer();
        }
      });

  Future<void> _skipSheet(StudySession session) => showSkipSheet(
    context,
    taskTitle: titles(session.taskId),
    // Complete's rule: a timer left running fills in the planned minutes.
    studiedPrefill:
        longRunningGuard(
          session,
          ref.read(clockProvider).now().toUtc().millisecondsSinceEpoch,
        )?.prefillMinutes ??
        defaultActualMinutes(_elapsed(session)),
    onSave: (minutes) => _service.skip(session.id, studiedMinutes: minutes),
  );

  /// Pins or unpins a planned session (UX_FLOWS §6).
  Future<void> togglePin(StudySession session) =>
      _exclusive(() => _service.setPinned(session.id, !session.isPinned));

  /// Removes a planned session after asking, naming it by [when] ("Tue 13 Oct,
  /// 16:00 to 17:00"). True only when it was removed (not on Cancel, a failure
  /// or while another action runs), so a caller that rebuilds something can
  /// tell.
  Future<bool> remove(StudySession session, {required String when}) async {
    var removed = false;
    await _exclusive(() async {
      final message = SessionCopy.removeMessage(
        titles(session.taskId) ?? 'A deleted task',
        when,
      );
      final ok = await showConfirmDialog(
        context,
        title: SessionCopy.removeTitle,
        message: message,
        spokenMessage: spokenRange(message),
        confirmLabel: SessionCopy.removeSession,
      );
      if (!ok || !context.mounted) return;
      await _service.remove(session.id);
      removed = true;
    });
    return removed;
  }

  int _elapsed(StudySession session) => elapsedSeconds(
    session,
    ref.read(clockProvider).now().toUtc().millisecondsSinceEpoch,
  );

  Future<int?> _askLongSession(StudySession session, LongRunningGuard guard) =>
      showLongSessionDialog(
        context,
        taskTitle: titles(session.taskId),
        openFor: formatMinutes(guard.segmentSeconds ~/ 60),
        prefillMinutes: guard.prefillMinutes,
      );

  /// A start (or "Study now") with the switch prompt: with another session
  /// live the student chooses "Pause and switch", "Finish and switch" or
  /// Cancel, and finishing a long-running session asks for its minutes first.
  Future<void> _startFlow(
    Future<StartOutcome> Function(SwitchMode? mode, int? finishedMinutes) call,
  ) async {
    var outcome = await call(null, null);
    if (outcome is SwitchNeeded) {
      if (!context.mounted) return;
      // iOS has the sheet's own Cancel button; a bottom sheet needs a row.
      final android = !isCupertinoPlatform(Theme.of(context).platform);
      final mode = await showActionList<SwitchMode?>(
        context,
        message: SessionCopy.alreadyStudying(outcome.currentTaskTitle),
        actions: [
          const AdaptiveAction(
            label: SessionCopy.pauseAndSwitch,
            value: SwitchMode.park,
            isDefault: true,
          ),
          const AdaptiveAction(
            label: SessionCopy.finishAndSwitch,
            value: SwitchMode.finish,
          ),
          if (android)
            const AdaptiveAction(label: SessionCopy.cancel, value: null),
        ],
        cancelLabel: SessionCopy.cancel,
      );
      if (mode == null) return;
      outcome = await call(mode, null);
    }
    if (outcome is MinutesNeeded && context.mounted) {
      final current = await _service.live();
      if (!context.mounted || current == null) return;
      final minutes = await _askLongSession(current, outcome.guard);
      if (minutes == null) return;
      await call(SwitchMode.finish, minutes);
    }
  }
}
