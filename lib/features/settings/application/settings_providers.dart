import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/domain/statuses.dart';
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

/// The theme the student chose, kept up to date.
final themePreferenceProvider = StreamProvider<ThemePreference>(
  (ref) => ref.watch(settingsRepositoryProvider).watchThemePreference(),
  retry: databaseReadRetry,
);

/// A theme shown before it is saved (onboarding previews each choice); null
/// when there is none.
class ThemePreviewNotifier extends Notifier<ThemePreference?> {
  @override
  ThemePreference? build() => null;

  void set(ThemePreference? theme) => state = theme;
}

final themePreviewProvider =
    NotifierProvider<ThemePreviewNotifier, ThemePreference?>(
      ThemePreviewNotifier.new,
    );

/// The mode the app runs in: the preview, else the saved choice, else the
/// system's.
final themeModeProvider = Provider<ThemeMode>((ref) {
  final choice =
      ref.watch(themePreviewProvider) ??
      ref.watch(themePreferenceProvider).value ??
      ThemePreference.system;
  return switch (choice) {
    ThemePreference.system => ThemeMode.system,
    ThemePreference.light => ThemeMode.light,
    ThemePreference.dark => ThemeMode.dark,
  };
});
