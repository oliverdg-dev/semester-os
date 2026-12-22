import '../../../core/domain/statuses.dart';

/// Copy of first-run onboarding (UX_FLOWS §2).
abstract final class OnboardingCopy {
  // Welcome.
  static const welcomeTitle = 'Welcome';
  static const welcomeHeadline = 'Welcome to SemesterOS';
  static const welcomeBody =
      'SemesterOS plans your study time around your deadlines. Everything '
      'stays on this phone.';
  static const getStarted = 'Get started';
  static const skip = 'Skip for now';

  // Study times.
  static const studyTimesTitle = 'Study times';
  static const studyTimesHeadline = 'When can you study?';
  static const studyTimesBody =
      'Choose the times that usually work. SemesterOS plans sessions inside '
      'them.';
  static const presetsHeader = 'Presets';
  static const presetsFooter =
      'A preset replaces the times on its days. You can change study times '
      'any time in Settings.';
  static const custom = 'Custom times';
  static const customSubtitle = 'Set your own times for each day';
  static const customFooter =
      'Opens the study times editor, the same one as in Settings.';
  static const continueLabel = 'Continue';

  /// The weekday names of a preset, for a screen reader and the subtitle.
  static const weekdayEveningsDays = 'Monday to Friday';
  static const weekendsDays = 'Saturday and Sunday';

  // Session length and breaks.
  static const rhythmTitle = 'Session length & breaks';
  static const rhythmHeadline = 'How do you like to study?';
  static const rhythmBody =
      'SemesterOS splits work into sessions with a break between them. You '
      'can change this later.';
  static const sessionHeader = 'Session length';
  static const breakHeader = 'Break between sessions';

  // Daily limit and theme.
  static const limitsTitle = 'Daily limit & theme';
  static const limitsHeadline = 'How much per day?';
  static const limitsBody = 'SemesterOS never plans more than this on one day.';
  static const limitHeader = 'Daily limit';
  static const themeHeader = 'Theme';
  static const themeSystem = 'System';
  static const themeLight = 'Light';
  static const themeDark = 'Dark';

  // Today, after Skip.
  static const skippedNote =
      'Study times are set to Monday to Friday, 18:00–21:00.';
  static const editStudyTimes = 'Edit study times';

  static String theme(ThemePreference t) => switch (t) {
    ThemePreference.system => themeSystem,
    ThemePreference.light => themeLight,
    ThemePreference.dark => themeDark,
  };
}
