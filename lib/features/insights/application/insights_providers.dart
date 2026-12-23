import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show CapacitySummary, TaskType;

import '../../../core/database/app_database.dart';
import '../../../core/errors/retry_policy.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/recompute_service.dart';
import '../../../core/time/zone_converter.dart';
import '../../planner/application/plan_providers.dart';
import '../../sessions/application/session_providers.dart';
import '../../sessions/domain/study_session.dart';
import '../../settings/application/settings_providers.dart';
import '../../settings/domain/planning_defaults.dart';
import '../../tasks/application/task_providers.dart';
import '../../tasks/domain/task.dart';
import '../data/calibration_repository.dart';
import '../domain/estimate_calibration.dart';
import '../domain/insights_figures.dart';

typedef _Now = ({CivilDate today, int nowUtcMs, ZoneConverter zone});

/// The stored rows the figures are made of, or why they are not there yet.
AsyncValue<T> _fromRows<T>(
  Ref ref,
  T Function(
    List<TaskListItem> items,
    List<StudySession> sessions,
    PlanningDefaults defaults,
    _Now now,
  )
  build,
) {
  // A recompute: resume, a zone change, and midnight while the app is open
  // (RecomputeService.follow).
  ref.watch(recomputeRevisionProvider);
  final items = ref.watch(taskListProvider);
  final sessions = ref.watch(studySessionsProvider);
  final defaults = ref.watch(planningDefaultsProvider);
  for (final v in <AsyncValue<Object>>[items, sessions, defaults]) {
    if (v.hasError) return AsyncValue.error(v.error!, v.stackTrace!);
    if (!v.hasValue) return const AsyncValue.loading();
  }
  final zone = ref.watch(zoneConverterProvider);
  final now = ref.watch(clockProvider).now().millisecondsSinceEpoch;
  return AsyncValue.data(
    build(items.requireValue, sessions.requireValue, defaults.requireValue, (
      today: zone.fromInstant(now).date,
      nowUtcMs: now,
      zone: zone,
    )),
  );
}

final insightsProvider = Provider<AsyncValue<InsightsFigures>>(
  (ref) => _fromRows(
    ref,
    (items, sessions, defaults, now) => insightsFigures(
      items,
      sessions,
      today: now.today,
      nowUtcMs: now.nowUtcMs,
      zone: now.zone,
      weekStartDay: defaults.weekStartDay,
    ),
  ),
);

final weeklyReviewProvider = Provider<AsyncValue<WeeklyReview>>(
  (ref) => _fromRows(
    ref,
    (items, sessions, defaults, now) => weeklyReview(
      [for (final i in items) i.task],
      sessions,
      today: now.today,
      nowUtcMs: now.nowUtcMs,
      zone: now.zone,
      weekStartDay: defaults.weekStartDay,
    ),
  ),
);

final calibrationRepositoryProvider = Provider<CalibrationRepository>(
  (ref) => CalibrationRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
    tasks: ref.watch(taskRepositoryProvider),
    settings: ref.watch(settingsRepositoryProvider),
  ),
);

final _calibrationStatesProvider =
    StreamProvider<Map<TaskType, CalibrationState>>(
      (ref) => ref.watch(calibrationRepositoryProvider).watch(),
      retry: databaseReadRetry,
    );

/// The calibration cards to show.
final calibrationSuggestionsProvider =
    Provider<AsyncValue<List<CalibrationSuggestion>>>((ref) {
      final items = ref.watch(taskListProvider);
      final defaults = ref.watch(planningDefaultsProvider);
      final states = ref.watch(_calibrationStatesProvider);
      for (final v in <AsyncValue<Object>>[items, defaults, states]) {
        if (v.hasError) return AsyncValue.error(v.error!, v.stackTrace!);
        if (!v.hasValue) return const AsyncValue.loading();
      }
      return AsyncValue.data(
        calibrationSuggestions(
          items.requireValue,
          defaults: defaults.requireValue,
          states: states.requireValue,
        ),
      );
    });

final _dataVersionProvider = StreamProvider<int>(
  (ref) => ref.watch(planRepositoryProvider).watchDataVersion(),
  retry: databaseReadRetry,
);

/// The engine's whole-term capacity check, for "work beyond available time"
/// (`shortfallMinutes`). Null: unknown, the engine failed. It runs again when
/// a scheduler input changes (DataVersion) and on a recompute, stores nothing
/// and raises nothing.
final capacityProvider = FutureProvider<CapacitySummary?>((ref) async {
  ref.watch(recomputeRevisionProvider);
  final service = ref.watch(planServiceProvider);
  await ref.watch(_dataVersionProvider.future);
  return service.capacity();
}, retry: databaseReadRetry);
