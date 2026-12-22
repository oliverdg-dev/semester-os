import '../../../core/config/app_limits.dart';

/// Copy of the session actions (UX_FLOWS §3, §7). Neutral and calm: nothing
/// here blames the student.
abstract final class SessionCopy {
  static const startNow = 'Start now';
  static const pause = 'Pause';
  static const resume = 'Resume';
  static const complete = 'Complete';
  static const skip = 'Skip';

  /// The button that holds the quieter, destructive actions (Skip).
  static const more = 'More';
  static const moreTitle = 'This session';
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

  // Timer (UX_FLOWS §7).
  static const timerTitle = 'Study timer';
  static const openTimer = 'Open timer';
  static const studying = 'Studying';
  static const paused = 'Paused';
  static const plannedTimeReached = 'Planned time reached';
  static const noSessionHeadline = 'No session is running';
  static const noSessionMessage = 'Start one from Today or the Plan.';

  /// What the large clock counts in, under its digits.
  static const clockMinutes = 'Minutes and seconds studied';
  static const clockHours = 'Hours, minutes and seconds studied';

  /// "50 m planned", under the running clock.
  static String plannedLine(String planned) => '$planned planned';

  /// "12 m over", once the planned time is reached.
  static String overLine(String over) => '$over over';

  /// Spoken: "12 minutes of 50 minutes planned" (whole minutes).
  static String spokenProgress(String done, String planned) =>
      '$done of $planned planned';

  // Mini session bar.
  static const miniBarOpen = 'Open the study timer';

  // Session detail (UX_FLOWS §6).
  static const detailTitle = 'Session';
  static const task = 'Task';
  static const subject = 'Subject';
  static const when = 'When';
  static const length = 'Length';
  static const status = 'Status';
  static const studied = 'Studied';
  static const pinnedRow = 'Pinned';
  static const yes = 'Yes';
  static const no = 'No';
  static const pin = 'Pin';
  static const unpin = 'Unpin';
  static const editTime = 'Edit time';
  static const removeSession = 'Remove session';
  static const details = 'Details';
  static const gone = 'That session no longer exists.';
  static const goneHint = 'It was removed or its task was deleted.';

  static const removeTitle = 'Remove this session?';
  static String removeMessage(String task, String when) =>
      '$task, $when. Update your plan afterwards to find a new time.';

  // Edit time.
  static const editTimeTitle = 'Edit time';
  static const date = 'Date';
  static const starts = 'Starts';
  static const ends = 'Ends';
  static const endsNextDay = 'Ends the next day when it is before the start.';
  static const endAfterStart = 'The end must be after the start.';
  static const timeSaved = 'Time saved.';
  static const overLimit = 'This goes past your daily limit';
  static const editTimeFooter =
      'Moving a session pins it, so a new plan keeps it where you put it.';
  static String endNextDay(String time) => '$time, next day';

  /// Under the end row, naming the session that holds the picked time and when.
  static String overlaps(String? task, String when) =>
      'That overlaps ${_named(task)}, $when.';

  /// The same for a session set aside with "Pause and switch": it is drawn
  /// where it began, so the time it holds can look empty.
  static String overlapsParked(String? task, String when) {
    final name = task == null || task.isEmpty ? 'A deleted task' : task;
    return '$name was set aside and still holds $when.';
  }

  static String _named(String? task) =>
      task == null || task.isEmpty ? 'a deleted task' : task;
}
