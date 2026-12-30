import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/retry_policy.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../../planner/application/plan_attention.dart';
import '../../planner/application/plan_providers.dart';
import '../../tasks/application/task_providers.dart';
import '../domain/study_session.dart';
import 'session_service.dart';

/// Starts, pauses, completes and skips sessions, edits their time and runs
/// "Study now". Reports plan-attention triggers to [planAttentionProvider].
final sessionServiceProvider = Provider<SessionService>(
  (ref) => SessionService(
    sessions: ref.watch(studySessionRepositoryProvider),
    availability: ref.watch(availabilityRepositoryProvider),
    tasks: ref.watch(taskRepositoryProvider),
    scheduling: ref.watch(schedulingSettingsRepositoryProvider),
    clock: ref.watch(clockProvider),
    zone: ref.watch(zoneConverterProvider),
    attention: ref.watch(planAttentionProvider.notifier),
  ),
);

/// Every live session of a live task, kept up to date.
final studySessionsProvider = StreamProvider<List<StudySession>>(
  (ref) => ref.watch(studySessionRepositoryProvider).watchAll(),
  retry: databaseReadRetry,
);
