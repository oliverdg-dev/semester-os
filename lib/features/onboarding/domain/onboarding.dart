import '../../../core/domain/statuses.dart';
import '../../availability/domain/availability.dart';
import '../../planner/domain/scheduling_settings.dart';

/// Where first-run onboarding stands (UX_FLOWS §2). Stored in the one nullable
/// column the schema already has, `settings.onboarding_completed_at`, so no
/// schema change is needed:
///
/// - `null`: never started. Whether to offer onboarding then depends on the
///   data ([onboardingNeeded]), which is also how an install from an earlier
///   build (no mark, maybe lots of data) is treated.
/// - `0`: started, not finished. Onboarding is offered again, from the study
///   times step, after a restart.
/// - negative: skipped at that instant (milliseconds, negated). Today shows
///   the "Edit study times" link until it is used.
/// - positive: finished at that instant.
enum OnboardingMark {
  notStarted,
  started,
  skipped,
  done;

  static OnboardingMark decode(int? stored) => switch (stored) {
    null => notStarted,
    0 => started,
    < 0 => skipped,
    _ => done,
  };

  /// The stored value for a mark at [nowMs] (a started mark has no instant).
  /// The instant counts as at least 1, so a clock at or before 1970 cannot
  /// turn a skip into a finish or either into "started".
  static int encode(OnboardingMark mark, int nowMs) {
    final at = nowMs < 1 ? 1 : nowMs;
    return switch (mark) {
      notStarted => throw ArgumentError('Never written'),
      started => 0,
      skipped => -at,
      done => at,
    };
  }
}

/// Whether onboarding shows at start. Data decides for an install that never
/// recorded a mark: any study time, busy time, subject, task or session (also
/// a deleted one) means the student is already using the app and never sees
/// onboarding.
bool onboardingNeeded(OnboardingMark mark, {required bool hasData}) =>
    switch (mark) {
      OnboardingMark.notStarted => !hasData,
      OnboardingMark.started => true,
      OnboardingMark.skipped || OnboardingMark.done => false,
    };

/// A study-times preset of onboarding (UX_FLOWS §2). The days are ISO
/// weekdays, whatever "Week starts on" says: "Weekday evenings" is always
/// Monday to Friday.
enum StudyPreset {
  weekdayEvenings(
    label: 'Weekday evenings 18–21',
    days: [1, 2, 3, 4, 5],
    range: (startMinute: 18 * 60, endMinute: 21 * 60),
  ),
  weekends(
    label: 'Weekends 10–16',
    days: [6, 7],
    range: (startMinute: 10 * 60, endMinute: 16 * 60),
  );

  const StudyPreset({
    required this.label,
    required this.days,
    required this.range,
  });

  final String label;
  final List<int> days;
  final MinuteRange range;

  /// What "Skip for now" writes: Monday to Friday 18:00 to 21:00.
  static const skipDefault = weekdayEvenings;

  /// The windows of [presets] by day.
  static Map<int, List<MinuteRange>> daysOf(Iterable<StudyPreset> presets) => {
    for (final p in presets)
      for (final day in p.days) day: [p.range],
  };
}

/// The choices of the "Session length & breaks" and "Daily limit & theme"
/// steps. Every value is inside its `AppLimits` range
/// ([SchedulingSettings.validate] checks again when saving).
abstract final class OnboardingChoices {
  static const sessionMinutes = [25, 50, 90];
  static const breakMinutes = [5, 10, 15];
  static const dailyLimitMinutes = [120, 240, 360];
  static const themes = ThemePreference.values;

  /// What UX_FLOWS §2 lists as the defaults: 50, 10, 240, follows the system.
  static const defaults = SchedulingSettings.standard;
  static const defaultTheme = ThemePreference.system;
}
