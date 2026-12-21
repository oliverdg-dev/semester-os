import '../../../core/config/app_limits.dart';

/// Copy of the session actions (UX_FLOWS §3, §7). Neutral and calm: nothing
/// here blames the student.
abstract final class SessionCopy {
  static const startNow = 'Start now';
  static const pause = 'Pause';
  static const resume = 'Resume';
  static const complete = 'Complete';
  static const skip = 'Skip';
  static const save = 'Save';
  static const cancel = 'Cancel';

  // Complete sheet.
  static const completeTitle = 'How long did you study?';
  static const minutesLabel = 'Minutes studied';
  static const minutesUnit = 'min';
  static const minutesUnitSpoken = 'minutes';

  // Skip sheet.
  static const skipTitle = 'Skip this session?';
  static const didntStart = "Didn't start";
  static const studiedSome = 'Studied some';
  static const skipAction = 'Skip session';

  // Switch prompt.
  static const pauseAndSwitch = 'Pause and switch';
  static const finishAndSwitch = 'Finish and switch';

  // Long-running guard.
  static const keepStudying = 'Keep studying';

  /// "You're already studying {task}. Pause it or finish it first."
  static String alreadyStudying(String? task) =>
      "You're already studying ${task ?? 'another task'}. "
      'Pause it or finish it first.';

  /// "Still studying {task}?"
  static String stillStudying(String? task) =>
      'Still studying ${task ?? 'this task'}?';

  /// "You've had it open for 3 h 10 m. How long did you actually study?"
  static String longSessionBody(String open) =>
      "You've had it open for $open. How long did you actually study?";

  /// Under a minutes field when the value is outside [lo]..[hi].
  static String minutesRange(int lo) =>
      'Enter minutes from $lo to ${AppLimits.actualMinutesMax}.';
}
