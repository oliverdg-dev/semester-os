/// App-level tunables and value ranges (ARCHITECTURE §2 `core/config`).
/// The database CHECK constraints and form validation both read these, so a
/// range lives in exactly one place. Scheduler tunables live in
/// `SchedulerConfig` in packages/semester_scheduler.
abstract final class AppLimits {
  // Text lengths (ARCHITECTURE §5).
  static const int subjectNameMax = 100;
  static const int courseCodeMax = 20;
  static const int taskTitleMax = 200;
  static const int taskDescriptionMax = 5000;
  static const int milestoneTitleMax = 200;
  static const int exceptionNoteMax = 200;

  /// Subject palette size (DESIGN_SYSTEM §2); colorIndex is 0..subjectColors-1.
  static const int subjectColors = 10;

  /// Minutes of a day: 0..1439. A date-only deadline uses [endOfDayMinute].
  static const int lastMinuteOfDay = 1439;
  static const int endOfDayMinute = lastMinuteOfDay;

  /// Minutes in a civil day. A study or busy window may end at this value (the
  /// next midnight), so `endMinute` is 1..1440.
  static const int minutesPerDay = lastMinuteOfDay + 1;

  // Study times (UX_FLOWS §5). A window shorter than the shortest session is
  // useless to the planner; six per day is more than a student can use.
  static const int studyWindowMinMinutes = 15;
  static const int studyWindowsPerDayMax = 6;

  /// The longest a screen of figures goes without reading them again. Study
  /// time left before a deadline shrinks with the clock alone, with no session
  /// starting or ending to say so.
  static const Duration figuresMaxWait = Duration(minutes: 15);

  // Task values.
  static const int estimateMinMinutes = 1;
  static const int estimateMaxMinutes = 10000;
  static const int gradeWeightMaxPct = 100;

  // Planning defaults in Settings (IMPLEMENTATION_PLAN Phase 2).
  static const int defaultEstimateMinMinutes = 15;
  static const int defaultEstimateMaxMinutes = 480;
  static const int significantDiffPctMin = 5;
  static const int significantDiffPctMax = 100;
  static const int significantDiffMinutesMin = 5;
  static const int significantDiffMinutesMax = 240;

  // Scheduling settings that feed the engine.
  static const int sessionMinMinutes = 15;
  static const int sessionMaxMinutes = 180;
  static const int breakMaxMinutes = 60;
  static const int dailyLimitMinMinutes = 30;
  static const int dailyLimitMaxMinutes = 960;
  static const int examRevisionMaxDays = 30;

  /// Weekly repeat creates at most this many independent tasks.
  static const int weeklyRepeatMax = 26;

  // Sessions (ARCHITECTURE §7).

  /// Most minutes a student can record on one session: a whole day. It keeps a
  /// typo ("5000") from reaching the totals; the long-running guard asks first
  /// long before this.
  static const int actualMinutesMax = 1440;

  /// The long-running guard (ARCHITECTURE §7): a session whose running segment
  /// is longer than its planned minutes plus this many asks for the real
  /// minutes before Complete records anything.
  static const int longSessionGuardMinutes = 60;

  /// "Study now" shortens a planned session it overlaps; a piece left shorter
  /// than this is not worth keeping, so the planned session is superseded
  /// (soft-deleted) instead.
  static const int shortenedSessionMinMinutes = 5;

  // Backup files (ARCHITECTURE §11).

  /// Checked on the bytes, before anything is parsed: 10 MB.
  static const int backupMaxBytes = 10 * 1024 * 1024;

  /// Longest id in a backup. The app's own ids are 36 characters.
  static const int backupIdMax = 64;

  /// Deepest nesting a backup may have. The format itself uses 3; the rest is
  /// room for fields a later build adds.
  static const int backupMaxDepth = 32;

  // What a backup may hold, so that nothing restored from a file can overflow
  // or leave the calendar. Years 2 to 9998: a day or a time zone past either
  // end is still a date Dart and the app can name.
  static const int backupMinYear = 2;
  static const int backupMaxYear = 9998;

  /// `DateTime.utc(2)` and the millisecond before `DateTime.utc(9999)`, in UTC
  /// milliseconds.
  static const int backupMinInstant = -62104060800000;
  static const int backupMaxInstant = 253370764799999;

  /// Most studied seconds or recorded minutes: that whole span. Far above
  /// [actualMinutesMax] on purpose, since a session left running for days
  /// records its real length.
  static const int backupMaxSeconds =
      (backupMaxInstant - backupMinInstant) ~/ 1000;
  static const int backupMaxMinutes = backupMaxSeconds ~/ 60 + 1;

  /// Positions and counts (milestone order, dismissed suggestions).
  static const int backupMaxCount = 0x7fffffff;

  /// Longest planned session in a backup: 2 days. The app's own longest comes
  /// from Edit time, whose end is at most the next day just before the start
  /// (under 24 hours of wall clock, 25 across a clock change); plans and
  /// "Study now" stay within [sessionMaxMinutes].
  static const int plannedSessionMaxMinutes = 48 * 60;

  /// Calendar days without a saved backup before Today reminds the student,
  /// and how long "Later" keeps the reminder away (E11).
  static const backupNudgeDays = 30;

  /// Calendar days after the first task was created before the first backup
  /// reminder.
  static const backupNudgeGraceDays = 7;

  // Reminders (UX_FLOWS §12).
  static const reminderLead = Duration(minutes: 10);

  /// Most notifications pending at once (iOS keeps 64).
  static const int remindersMax = 50;

  /// How far ahead a reminder may be set to fire.
  static const reminderHorizon = Duration(days: 30);

  /// Longest task title shown in a notification, in code points.
  static const int reminderTitleMax = 80;
}
