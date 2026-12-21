import 'package:clock/clock.dart';

import '../../../core/domain/statuses.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/zone_converter.dart';
import '../../availability/data/availability_repository.dart';
import '../../planner/data/scheduling_settings_repository.dart';
import '../../planner/domain/plan_attention.dart';
import '../../settings/data/settings_repository.dart';
import '../../tasks/data/task_repository.dart';
import '../data/study_session_repository.dart';
import '../domain/session_state_machine.dart';
import '../domain/session_timing.dart';
import '../domain/study_now.dart';
import '../domain/study_session.dart';
import 'session_placement.dart';

/// The answer to a start (or "Study now"): it either started, or the screen
/// must ask first.
sealed class StartOutcome {
  const StartOutcome();
}

/// The session runs. [overlapActions] is what "Study now" did to planned
/// sessions it overlapped (empty for a plain start).
final class SessionStarted extends StartOutcome {
  const SessionStarted(
    this.session, {
    this.overlapActions = const [],
    this.finished,
  });

  final StudySession session;
  final List<OverlapAction> overlapActions;

  /// The session that was finished by "Finish and switch", when there was one.
  final SessionFinished? finished;
}

/// Another session is live: show "You're already studying {task}. Pause it or
/// finish it first." with "Pause and switch" ([SwitchMode.park]), "Finish and
/// switch" ([SwitchMode.finish]) and "Cancel", then call the same method again
/// with the chosen `switchMode`. Nothing was changed.
final class SwitchNeeded extends StartOutcome {
  const SwitchNeeded({required this.current, required this.currentTaskTitle});

  final StudySession current;

  /// Title of the current session's task, for the prompt.
  final String? currentTaskTitle;
}

/// A session was completed or skipped.
sealed class FinishOutcome {
  const FinishOutcome();
}

final class SessionFinished extends FinishOutcome {
  const SessionFinished(this.session, {required this.significantDifference});

  /// The stored session (completed or skipped, with its recorded minutes).
  final StudySession session;

  /// The minutes studied differ significantly from the minutes planned, so
  /// "Your plan needs attention" was raised.
  final bool significantDifference;
}

/// The long-running guard applies: ask "How long did you actually study?"
/// with [LongRunningGuard.prefillMinutes] and call again with the answer.
/// Nothing was changed. [sessionId] is the session being completed.
final class MinutesNeeded implements StartOutcome, FinishOutcome {
  const MinutesNeeded({required this.sessionId, required this.guard});

  final String sessionId;
  final LongRunningGuard guard;
}

/// A saved time change, with what the student should be told.
final class EditTimeResult {
  const EditTimeResult({required this.session, required this.check});

  /// The moved session; it is pinned now.
  final StudySession session;

  /// Always unblocked here; [PlacementCheck.overDailyLimit] is the warning
  /// "This goes past your daily limit".
  final PlacementCheck check;

  bool get overDailyLimit => check.overDailyLimit;
}

/// Starts, pauses, resumes, completes and skips sessions, switches between
/// them, edits and pins planned ones and runs "Study now" (ARCHITECTURE §7,
/// UX_FLOWS §3, §6, §7). A screen binds to it and never touches the database.
///
/// Every write is one repository transaction (so a failure changes nothing)
/// and a coded [Failure]. The service adds the parts that need a decision from
/// the student, as structured results instead of exceptions: [SwitchNeeded]
/// and [MinutesNeeded]. It reports the plan-attention triggers that belong to
/// sessions: skip, a significant effort difference on complete or skip, and
/// "Study now" over a planned session. Missed sessions and task or study-time
/// changes are raised elsewhere (`PlanAttentionNotifier`).
class SessionService {
  SessionService({
    required this._sessions,
    required this._availability,
    required this._tasks,
    required this._settings,
    required this._scheduling,
    required this._clock,
    required this._zone,
    required this._attention,
  });

  final StudySessionRepository _sessions;
  final AvailabilityRepository _availability;
  final TaskRepository _tasks;
  final SettingsRepository _settings;
  final SchedulingSettingsRepository _scheduling;
  final Clock _clock;
  final ZoneConverter _zone;
  final AttentionSink _attention;

  int get _nowMs => _clock.now().toUtc().millisecondsSinceEpoch;

  /// The session in progress, or null (read from the database, so it is right
  /// after a restart).
  Future<StudySession?> live() => _sessions.live();

  /// The long-running guard for the live session right now, or null. A screen
  /// asks when it opens (including after a restart) and before Complete.
  Future<LongRunningGuard?> guardFor(String sessionId) async {
    final session = await _sessions.find(sessionId);
    return session == null ? null : longRunningGuard(session, _nowMs);
  }

  /// Starts [sessionId]. With another session live and no [switchMode] the
  /// answer is [SwitchNeeded] and nothing changes; with one, the current
  /// session is parked or finished and this one starts, in one transaction
  /// (finishing a long-running session asks for minutes first, [MinutesNeeded],
  /// unless [finishedMinutes] is given).
  Future<StartOutcome> start(
    String sessionId, {
    SwitchMode? switchMode,
    int? finishedMinutes,
  }) async {
    final blocked = await _guardSwitch(switchMode, finishedMinutes);
    if (blocked != null) return blocked;
    final before = switchMode == SwitchMode.finish
        ? await _sessions.live()
        : null;
    try {
      final started = await _sessions.start(
        sessionId,
        switchMode: switchMode,
        finishedMinutes: finishedMinutes,
      );
      return SessionStarted(
        started,
        finished: await _finishedAfterSwitch(before),
      );
    } on LiveSessionExistsFailure {
      return _switchNeeded();
    }
  }

  /// Pauses the running session.
  Future<StudySession> pause(String sessionId) => _sessions.pause(sessionId);

  /// Continues a paused session.
  Future<StudySession> resume(String sessionId) => _sessions.resume(sessionId);

  /// Completes a session. [actualMinutes] is the "How long did you study?"
  /// value (0 is allowed); null records the elapsed time rounded to the
  /// nearest minute, unless the long-running guard applies: then the answer is
  /// [MinutesNeeded] and nothing changes (a restart does not reset it).
  Future<FinishOutcome> complete(String sessionId, {int? actualMinutes}) async {
    if (actualMinutes == null) {
      final guard = await guardFor(sessionId);
      if (guard != null) {
        return MinutesNeeded(sessionId: sessionId, guard: guard);
      }
    }
    final done = await _sessions.complete(
      sessionId,
      actualMinutes: actualMinutes,
    );
    return _finished(done);
  }

  /// Skips a session. [studiedMinutes] is "Studied some: __ min" (0, the
  /// default, is "Didn't start"). Raises "Your plan needs attention" (skipped);
  /// "Studied some" also applies the significant-difference rule.
  Future<SessionFinished> skip(
    String sessionId, {
    int studiedMinutes = 0,
  }) async {
    final done = await _sessions.skip(sessionId, actualMinutes: studiedMinutes);
    _attention.raise(AttentionKind.sessionSkipped, done.id);
    // "Didn't start" has no effort to compare; "Studied some" does.
    return studiedMinutes > 0
        ? _finished(done)
        : SessionFinished(done, significantDifference: false);
  }

  /// Pins or unpins a planned session. Any other status is refused with
  /// [SessionTransitionFailure] (SEM-SESSION-005).
  Future<StudySession> setPinned(String sessionId, bool pinned) async {
    final session = await _sessions.find(sessionId);
    if (session == null) throw const NotFoundFailure();
    if (session.status != SessionStatus.planned) {
      throw const SessionTransitionFailure();
    }
    return _sessions.setPinned(sessionId, pinned);
  }

  /// Removes a planned session that was never started and raises "Your plan
  /// needs attention" (the plan lost a session; nothing else moves until
  /// Accept). Any other session is refused (SEM-SESSION-005).
  Future<StudySession> remove(String sessionId) async {
    final removed = await _sessions.remove(sessionId);
    _attention.raise(AttentionKind.sessionRemoved, removed.id);
    return removed;
  }

  /// What moving [sessionId] to `[start, end)` would hit, for inline errors
  /// and the over-limit warning while the student picks a time. Reads only.
  Future<PlacementCheck> checkEditTime(
    String sessionId,
    DateTime start,
    DateTime end,
  ) async {
    final session = await _sessions.find(sessionId);
    if (session == null) throw const NotFoundFailure();
    return checkPlacement(
      session: session,
      startUtcMs: start.toUtc().millisecondsSinceEpoch,
      endUtcMs: end.toUtc().millisecondsSinceEpoch,
      others: await _sessions.listAll(),
      windows: await _availability.windows(),
      busyTimes: await _availability.busyTimes(),
      dailyLimitMinutes: (await _scheduling.read()).dailyLimitMinutes,
      zone: _zone,
    );
  }

  /// Moves a planned session to `[start, end)` and pins it. Refused with
  /// [SessionOverlapFailure] (SEM-SESSION-003) when it overlaps another
  /// session and with [SessionOutsideStudyTimesFailure] (SEM-SESSION-004) when
  /// it is outside the study times or inside a busy time; an end that is not
  /// after the start is [InvalidInputFailure]. Going past the daily limit is
  /// only a warning ([EditTimeResult.overDailyLimit]) and saves.
  Future<EditTimeResult> editTime(
    String sessionId, {
    required DateTime start,
    required DateTime end,
  }) async {
    if (!end.isAfter(start)) {
      throw const InvalidInputFailure([
        FieldIssue('plannedEnd', IssueKind.outOfRange),
      ]);
    }
    final check = await checkEditTime(sessionId, start, end);
    if (check.blockedByOverlap) {
      throw SessionOverlapFailure(otherSessionId: check.overlapping?.id);
    }
    if (check.blockedByStudyTimes) {
      throw const SessionOutsideStudyTimesFailure();
    }
    final moved = await _sessions.updateTime(sessionId, start: start, end: end);
    return EditTimeResult(session: moved, check: check);
  }

  /// "Study now": a running ad-hoc, pinned session for [taskId] starting now
  /// for [minutes] (default: the preferred session length from Settings),
  /// whatever the study times. Planned sessions it overlaps are shortened or
  /// superseded and "Your plan needs attention" is raised. Another live
  /// session gives [SwitchNeeded] unless a [switchMode] is passed.
  Future<StartOutcome> studyNow(
    String taskId, {
    int? minutes,
    SwitchMode? switchMode,
    int? finishedMinutes,
  }) async {
    final blocked = await _guardSwitch(switchMode, finishedMinutes);
    if (blocked != null) return blocked;
    final length =
        minutes ?? (await _scheduling.read()).preferredSessionMinutes;
    final start = _clock.now().toUtc();
    final before = switchMode == SwitchMode.finish
        ? await _sessions.live()
        : null;
    try {
      final result = await _sessions.studyNow(
        taskId: taskId,
        start: start,
        end: start.add(Duration(minutes: length)),
        switchMode: switchMode,
        finishedMinutes: finishedMinutes,
      );
      if (result.overlappedPlan) {
        _attention.raise(AttentionKind.studyNow, result.session.id);
      }
      return SessionStarted(
        result.session,
        overlapActions: result.actions,
        finished: await _finishedAfterSwitch(before),
      );
    } on LiveSessionExistsFailure {
      return _switchNeeded();
    }
  }

  /// For "Finish and switch": a long-running current session must be
  /// confirmed first.
  Future<MinutesNeeded?> _guardSwitch(
    SwitchMode? switchMode,
    int? finishedMinutes,
  ) async {
    if (switchMode != SwitchMode.finish || finishedMinutes != null) return null;
    final current = await _sessions.live();
    if (current == null) return null;
    final guard = longRunningGuard(current, _nowMs);
    return guard == null
        ? null
        : MinutesNeeded(sessionId: current.id, guard: guard);
  }

  Future<SwitchNeeded> _switchNeeded() async {
    final current = await _sessions.live();
    if (current == null) throw const LiveSessionExistsFailure();
    final task = await _tasks.find(current.taskId);
    return SwitchNeeded(current: current, currentTaskTitle: task?.title);
  }

  /// After "Finish and switch": the finished session as stored, with the
  /// significant-difference rule applied.
  Future<SessionFinished?> _finishedAfterSwitch(StudySession? before) async {
    if (before == null) return null;
    final stored = await _sessions.find(before.id);
    return stored == null ? null : await _finished(stored);
  }

  /// Applies the significant-difference rule to a completed or skipped
  /// session (planned minutes against recorded minutes, Settings > Planning
  /// defaults) and raises the banner when it holds.
  Future<SessionFinished> _finished(StudySession done) async {
    final defaults = await _settings.planningDefaults();
    final significant = isSignificantDifference(
      plannedMinutes: done.plannedMinutes,
      actualMinutes: done.actualMinutes ?? 0,
      pct: defaults.significantDiffPct,
      minutes: defaults.significantDiffMinutes,
    );
    if (significant) _attention.raise(AttentionKind.effortDifference, done.id);
    return SessionFinished(done, significantDifference: significant);
  }
}
