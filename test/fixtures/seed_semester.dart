/// The shared deterministic seed semester (IMPLEMENTATION_PLAN Phase 2). The
/// data and loader live in `lib/core/dev/seed_semester.dart` so the debug
/// Developer menu loads exactly what tests load; this file adds the literal
/// numbers tests assert against, written out here (not computed from the
/// seed) so a change to the seed fails loudly.
library;

export 'package:semester_os/core/dev/seed_semester.dart';

/// Facts about the seed, as literals.
abstract final class SeedFacts {
  static const subjects = 4;
  static const liveTasks = 12;
  static const openTasks = 9;
  static const completedTasks = 3;
  static const deletedTasks = 1;
  static const liveMilestones = 4;
  static const deletedMilestones = 1;
  static const liveSessions = 7;
  static const deletedSessions = 1;

  /// Live tasks per subject (completed included), by subject name.
  static const tasksBySubject = {
    'Calculus II': 3,
    'Intro to Psychology': 4,
    'Software Engineering': 3,
    'Academic Writing': 1,
  };

  /// Open tasks per subject.
  static const openBySubject = {
    'Calculus II': 2,
    'Intro to Psychology': 3,
    'Software Engineering': 2,
    'Academic Writing': 1,
  };

  /// Next deadline per subject (earliest open task), as `date minute`.
  static const nextDeadlineBySubject = {
    'Calculus II': '2026-10-14 1439',
    'Intro to Psychology': '2026-10-15 1439',
    'Software Engineering': '2026-10-28 1439',
    'Academic Writing': '2026-10-30 1439',
  };

  /// "Problem set 4": two completed sessions, 60 + 45 minutes recorded.
  static const problemSet4Sessions = 2;
  static const problemSet4Minutes = 105;
}
