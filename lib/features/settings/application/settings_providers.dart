import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/errors/retry_policy.dart';
import '../../../core/time/clock_provider.dart';
import '../data/settings_repository.dart';
import '../domain/planning_defaults.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// The planning defaults, kept up to date as Settings changes them.
final planningDefaultsProvider = StreamProvider<PlanningDefaults>(
  (ref) => ref.watch(settingsRepositoryProvider).watchPlanningDefaults(),
  retry: databaseReadRetry,
);
