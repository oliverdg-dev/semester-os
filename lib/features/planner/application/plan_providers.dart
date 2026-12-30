import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show SchedulerConfig;

import '../../../core/database/app_database.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/errors/retry_policy.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../../availability/data/availability_repository.dart';
import '../../availability/domain/availability.dart';
import '../../sessions/data/study_session_repository.dart';
import '../data/plan_repository.dart';
import '../data/scheduling_settings_repository.dart';
import '../domain/scheduling_settings.dart';
import 'plan_service.dart';
import 'scheduler_runner.dart';

final availabilityRepositoryProvider = Provider<AvailabilityRepository>(
  (ref) => AvailabilityRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// The weekly study times, kept up to date (the Plan screen asks whether any
/// is on before offering to generate a plan).
final studyWindowsProvider = StreamProvider<List<StudyWindow>>(
  (ref) => ref.watch(availabilityRepositoryProvider).watchWindows(),
  retry: databaseReadRetry,
);

/// The one-off busy times, kept up to date (the study-times editor lists them).
final busyTimesProvider = StreamProvider<List<BusyTime>>(
  (ref) => ref.watch(availabilityRepositoryProvider).watchBusyTimes(),
  retry: databaseReadRetry,
);

final studySessionRepositoryProvider = Provider<StudySessionRepository>(
  (ref) => StudySessionRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

final schedulingSettingsRepositoryProvider =
    Provider<SchedulingSettingsRepository>(
      (ref) => SchedulingSettingsRepository(
        ref.watch(appDatabaseProvider),
        clock: ref.watch(clockProvider),
      ),
    );

/// The four settings that feed the engine, kept up to date as Settings changes
/// them.
final schedulingSettingsProvider = StreamProvider<SchedulingSettings>(
  (ref) => ref.watch(schedulingSettingsRepositoryProvider).watch(),
  retry: databaseReadRetry,
);

/// The engine's tunables (SCHEDULING_ALGORITHM §7). The defaults are the
/// documented ones; a test compares what the planner passes to the engine with
/// the document. Override it to run with other weights.
final schedulerConfigProvider = Provider<SchedulerConfig>(
  (ref) => const SchedulerConfig(),
);

/// How the engine runs: in an isolate. Tests override it.
final schedulerRunnerProvider = Provider<SchedulerRunner>(
  (ref) => runSchedulerInIsolate,
);

final planRepositoryProvider = Provider<PlanRepository>(
  (ref) => PlanRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
    zone: ref.watch(zoneConverterProvider),
    sessions: ref.watch(studySessionRepositoryProvider),
    availability: ref.watch(availabilityRepositoryProvider),
    settings: ref.watch(schedulingSettingsRepositoryProvider),
  ),
);

final planServiceProvider = Provider<PlanService>((ref) {
  final service = PlanService(
    repository: ref.watch(planRepositoryProvider),
    clock: ref.watch(clockProvider),
    zone: ref.watch(zoneConverterProvider),
    config: ref.watch(schedulerConfigProvider),
    runner: ref.watch(schedulerRunnerProvider),
    errorLog: ref.watch(errorLogProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// True while an Accept transaction runs: the Accept button is disabled while
/// it is true (ARCHITECTURE §9).
final planCommittingProvider = NotifierProvider<_ServiceFlag, bool>(
  () => _ServiceFlag(committing: true),
);

/// True while a plan is being generated (inline progress on the Plan screen).
final planGeneratingProvider = NotifierProvider<_ServiceFlag, bool>(
  () => _ServiceFlag(committing: false),
);

/// Mirrors one of the service's value notifiers as provider state.
class _ServiceFlag extends Notifier<bool> {
  _ServiceFlag({required this.committing});

  final bool committing;

  @override
  bool build() {
    final service = ref.watch(planServiceProvider);
    bool read() =>
        committing ? service.committing.value : service.generating.value > 0;
    final listenable = committing ? service.committing : service.generating;
    void onChange() => state = read();
    listenable.addListener(onChange);
    ref.onDispose(() => listenable.removeListener(onChange));
    return read();
  }
}
