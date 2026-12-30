import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_log.dart';
import '../../../core/errors/retry_policy.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/recompute_service.dart';
import '../../../core/time/zone_converter.dart';
import '../../planner/application/plan_providers.dart';
import '../../sessions/application/session_providers.dart';
import '../../settings/application/settings_providers.dart';
import '../../tasks/application/task_providers.dart';
import '../data/reminder_scheduler.dart';
import '../domain/reminder.dart';
import 'reminder_service.dart';

export '../data/reminder_scheduler.dart' show ReminderScheduler;

/// Nothing, unless `bootstrap` puts the device's notifications in.
final reminderSchedulerProvider = Provider<ReminderScheduler>(
  (ref) => NoReminderScheduler(),
);

/// The two switches, kept up to date.
final reminderPrefsProvider = StreamProvider<ReminderPrefs>(
  (ref) => ref.watch(settingsRepositoryProvider).watchReminderPrefs(),
  retry: databaseReadRetry,
);

/// What the system says now. Read again on every resume: the student may have
/// changed it in system settings.
final notificationsAllowedProvider = FutureProvider.autoDispose<bool>((ref) {
  ref.watch(recomputeRevisionProvider);
  return ref.watch(reminderSchedulerProvider).isAllowed();
}, retry: noRetry);

/// Re-plans at start and whenever sessions, tasks, the switches, the day, the
/// zone or the app's foreground state change. The app root listens to it.
final reminderServiceProvider = Provider<ReminderService>((ref) {
  final settings = ref.watch(settingsRepositoryProvider);
  final sessions = ref.watch(studySessionRepositoryProvider);
  final tasks = ref.watch(taskRepositoryProvider);
  final service = ReminderService(
    scheduler: ref.watch(reminderSchedulerProvider),
    readPrefs: settings.reminderPrefs,
    readSessions: sessions.listAll,
    readOpenTaskTitles: () async => {
      for (final item in await tasks.listAll())
        if (!item.task.isCompleted) item.task.id: item.task.title,
    },
    clock: ref.watch(clockProvider),
    zone: ref.watch(zoneConverterProvider),
    log: ref.watch(errorLogProvider),
  );
  ref.onDispose(service.dispose);
  if (!service.scheduler.isSupported) return service;
  void changed(Object? _, Object? _) => service.replan();
  ref
    ..listen(studySessionsProvider, changed)
    ..listen(taskListProvider, changed)
    ..listen(reminderPrefsProvider, changed)
    ..listen(recomputeRevisionProvider, changed);
  service.replan();
  return service;
});
