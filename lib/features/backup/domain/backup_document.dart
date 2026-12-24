import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_time.dart';

// The typed contents of a backup file (ARCHITECTURE §11). Records, so equality
// is by value and a document crosses isolates. Instants are UTC epoch
// milliseconds and civil dates are ISO text, as the database holds them. Rows
// are live ones only, so there is no `deletedAt`.

typedef BackupSubject = ({
  String id,
  String name,
  String? courseCode,
  int colorIndex,
  int createdAt,
  int updatedAt,
});

typedef BackupTask = ({
  String id,
  String? subjectId,
  String title,
  String? description,
  TaskType type,
  String deadlineDate,
  int deadlineMinute,
  int estimatedMinutes,
  TaskPriority priority,
  int? gradeWeightPct,
  TaskStatus status,
  int? completedAt,
  int createdAt,
  int updatedAt,
});

typedef BackupMilestone = ({
  String id,
  String taskId,
  String title,
  bool isCompleted,
  int sortOrder,
  int createdAt,
  int updatedAt,
});

typedef BackupWindow = ({
  String id,
  int dayOfWeek,
  int startMinute,
  int endMinute,
  bool isEnabled,
  int createdAt,
  int updatedAt,
});

typedef BackupBusyTime = ({
  String id,
  String date,
  int startMinute,
  int endMinute,
  String? note,
  int createdAt,
  int updatedAt,
});

/// No `segmentStartedAt`: a backup never holds a running session, the studied
/// time is all in `accumulatedSeconds`.
typedef BackupSession = ({
  String id,
  String taskId,
  int plannedStart,
  int plannedEnd,
  SessionStatus status,
  bool isPinned,
  bool isAdHoc,
  int? startedAt,
  int? endedAt,
  int accumulatedSeconds,
  int? actualMinutes,
  String? reasons,
  int createdAt,
  int updatedAt,
});

/// Without `lastSuccessfulExportAt` and `backupNudgeDismissedAt`: those belong
/// to the device, not to the semester.
typedef BackupSettings = ({
  int preferredSessionMinutes,
  int breakMinutes,
  int dailyLimitMinutes,
  ThemePreference themeMode,
  bool notificationsEnabled,
  bool showTaskNamesInNotifications,
  int weekStartDay,
  int defaultEstimateAssignment,
  int defaultEstimateProject,
  int defaultEstimateQuiz,
  int defaultEstimateExam,
  int defaultEstimateReading,
  int defaultEstimateOther,
  int significantDiffPct,
  int significantDiffMinutes,
  int examRevisionDays,
  int? onboardingCompletedAt,
  int updatedAt,
});

typedef BackupCalibration = ({
  TaskType taskType,
  int? lastAppliedAt,
  int? dismissedAtQualifyingCount,
});

final class BackupDocument {
  const BackupDocument({
    required this.exportedAt,
    required this.planAnsweredAt,
    required this.subjects,
    required this.tasks,
    required this.milestones,
    required this.windows,
    required this.busyTimes,
    required this.sessions,
    required this.settings,
    required this.calibration,
  });

  /// When the file was written, for "this backup from {date}". Null in a file
  /// that does not say.
  final int? exportedAt;

  /// When a plan was last accepted or acknowledged, so that sessions missed
  /// before it are not asked about again. Null when never.
  final int? planAnsweredAt;
  final List<BackupSubject> subjects;
  final List<BackupTask> tasks;
  final List<BackupMilestone> milestones;
  final List<BackupWindow> windows;
  final List<BackupBusyTime> busyTimes;
  final List<BackupSession> sessions;
  final BackupSettings settings;
  final List<BackupCalibration> calibration;

  @override
  bool operator ==(Object other) =>
      other is BackupDocument &&
      other.exportedAt == exportedAt &&
      other.planAnsweredAt == planAnsweredAt &&
      _same(other.subjects, subjects) &&
      _same(other.tasks, tasks) &&
      _same(other.milestones, milestones) &&
      _same(other.windows, windows) &&
      _same(other.busyTimes, busyTimes) &&
      _same(other.sessions, sessions) &&
      other.settings == settings &&
      _same(other.calibration, calibration);

  @override
  int get hashCode => Object.hash(
    exportedAt,
    tasks.length,
    sessions.length,
    subjects.length,
    settings,
  );

  static bool _same(List<Object> a, List<Object> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// How every backup file name starts.
const backupFileNamePrefix = 'semesteros-backup-';

/// `semesteros-backup-YYYY-MM-DD-HHmm.json` for the student's wall clock
/// [local] (BD7).
String backupFileName(CivilDateTime local) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '$backupFileNamePrefix${local.date.toIso()}-'
      '${two(local.hour)}${two(local.minute)}.json';
}
