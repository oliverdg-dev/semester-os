import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/errors/retry_policy.dart';
import '../../../core/time/clock_provider.dart';
import '../../planner/application/plan_providers.dart';
import '../../planner/domain/scheduling_settings.dart';
import '../../settings/application/settings_providers.dart';
import '../data/onboarding_repository.dart';
import '../domain/onboarding.dart';

final onboardingRepositoryProvider = Provider<OnboardingRepository>(
  (ref) => OnboardingRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
    availability: ref.watch(availabilityRepositoryProvider),
  ),
);

/// The stored onboarding mark, kept up to date (Today shows the "Edit study
/// times" link while it reads "skipped").
final onboardingMarkProvider = StreamProvider<OnboardingMark>(
  (ref) => ref.watch(onboardingRepositoryProvider).watchMark(),
  retry: databaseReadRetry,
);

/// Whether the router sends the student to onboarding. Decided once at start
/// (by the stored mark and, for an install that never recorded one, by its
/// data) and then only by [release]: saving the first task from the last step
/// must not pull the page away mid-way.
class OnboardingGate extends ChangeNotifier {
  OnboardingGate({required this._needed, this.resume = false});

  /// A gate that never sends anyone to onboarding.
  OnboardingGate.closed() : _needed = false, resume = false;

  bool _needed;

  /// Onboarding was started before: open it at the study times step.
  final bool resume;

  bool get needed => _needed;

  /// Onboarding is over: the router moves on to Today.
  void release() {
    if (!_needed) return;
    _needed = false;
    notifyListeners();
  }
}

/// The gate for this run. A database that cannot be read must not trap the
/// student before the app, so a failure opens the app and is logged.
final onboardingGateProvider = FutureProvider<OnboardingGate>((ref) async {
  final repo = ref.read(onboardingRepositoryProvider);
  try {
    final mark = await repo.mark();
    final needed = onboardingNeeded(mark, hasData: await repo.hasData());
    return OnboardingGate(
      needed: needed,
      resume: mark == OnboardingMark.started,
    );
  } on Object catch (error, stack) {
    ref.read(errorLogProvider).record(error, stack);
    return OnboardingGate.closed();
  }
});

/// What the student has chosen so far; nothing is stored until a step's
/// Continue.
@immutable
class OnboardingDraft {
  const OnboardingDraft({
    this.presets = const {},
    this.choices = OnboardingChoices.defaults,
    this.theme = OnboardingChoices.defaultTheme,
  });

  final Set<StudyPreset> presets;
  final SchedulingSettings choices;
  final ThemePreference theme;

  OnboardingDraft copyWith({
    Set<StudyPreset>? presets,
    SchedulingSettings? choices,
    ThemePreference? theme,
  }) => OnboardingDraft(
    presets: presets ?? this.presets,
    choices: choices ?? this.choices,
    theme: theme ?? this.theme,
  );
}

class OnboardingDraftNotifier extends Notifier<OnboardingDraft> {
  @override
  OnboardingDraft build() => const OnboardingDraft();

  void togglePreset(StudyPreset preset) => state = state.copyWith(
    presets: state.presets.contains(preset)
        ? ({...state.presets}..remove(preset))
        : {...state.presets, preset},
  );

  void clearPresets() => state = state.copyWith(presets: const {});

  void setSession(int minutes) => state = state.copyWith(
    choices: state.choices.copyWith(preferredSessionMinutes: minutes),
  );

  void setBreak(int minutes) => state = state.copyWith(
    choices: state.choices.copyWith(breakMinutes: minutes),
  );

  void setDailyLimit(int minutes) => state = state.copyWith(
    choices: state.choices.copyWith(dailyLimitMinutes: minutes),
  );

  /// Also previews the theme at once, so the student sees what they chose.
  void setTheme(ThemePreference theme) {
    state = state.copyWith(theme: theme);
    ref.read(themePreviewProvider.notifier).set(theme);
  }
}

final onboardingDraftProvider =
    NotifierProvider<OnboardingDraftNotifier, OnboardingDraft>(
      OnboardingDraftNotifier.new,
    );

/// Set when onboarding finished and quick add is next ("Add your first
/// deadline"): Today opens it once, from its own context, then clears this.
class QuickAddAfterOnboarding extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final quickAddAfterOnboardingProvider =
    NotifierProvider<QuickAddAfterOnboarding, bool>(
      QuickAddAfterOnboarding.new,
    );
