import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/retry_policy.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/recompute_service.dart';
import '../../../core/time/zone_converter.dart';
import '../../planner/application/plan_attention.dart';
import '../../planner/application/plan_providers.dart';
import '../../settings/application/settings_providers.dart';
import '../../tasks/application/task_providers.dart';
import '../domain/session_timing.dart';
import '../domain/study_session.dart';
import 'session_service.dart';

/// Starts, pauses, completes and skips sessions, edits their time and runs
/// "Study now". Reports plan-attention triggers to [planAttentionProvider].
final sessionServiceProvider = Provider<SessionService>(
  (ref) => SessionService(
    sessions: ref.watch(studySessionRepositoryProvider),
    availability: ref.watch(availabilityRepositoryProvider),
    tasks: ref.watch(taskRepositoryProvider),
    settings: ref.watch(settingsRepositoryProvider),
    scheduling: ref.watch(schedulingSettingsRepositoryProvider),
    clock: ref.watch(clockProvider),
    zone: ref.watch(zoneConverterProvider),
    attention: ref.watch(planAttentionProvider.notifier),
  ),
);

/// The session in progress (active or paused), or null. Derived from the
/// database, so the mini session bar is right after navigation and after a
/// restart.
final liveSessionProvider = StreamProvider<StudySession?>(
  (ref) => ref.watch(studySessionRepositoryProvider).watchLive(),
  retry: databaseReadRetry,
);

/// Every live session of a live task, kept up to date.
final studySessionsProvider = StreamProvider<List<StudySession>>(
  (ref) => ref.watch(studySessionRepositoryProvider).watchAll(),
  retry: databaseReadRetry,
);

/// Planned sessions whose end has passed, derived from the clock every time
/// the sessions change and on every recompute (resume, local date change,
/// time-zone change, timer tick), never stored.
final missedSessionsProvider = Provider<List<StudySession>>((ref) {
  ref.watch(recomputeRevisionProvider);
  final sessions = ref.watch(studySessionsProvider).value ?? const [];
  final now = ref.watch(clockProvider).now().toUtc().millisecondsSinceEpoch;
  return missedSessions(sessions, now);
});
