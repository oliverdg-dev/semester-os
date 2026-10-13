import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/domain/validation.dart';
import '../../../core/time/civil_time.dart';
import '../../subjects/domain/subject.dart';

/// Something due: an assignment, exam, reading... Plain Dart. The deadline is
/// civil time (date + minute of day), so it keeps its local meaning when the
/// phone changes time zone (ARCHITECTURE §6).
final class Task {
  const Task({
    required this.id,
    required this.subjectId,
    required this.title,
    required this.description,
    required this.type,
    required this.deadline,
    required this.estimatedMinutes,
    required this.priority,
    required this.gradeWeightPct,
    required this.status,
    required this.completedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String? subjectId;
  final String title;
  final String? description;
  final TaskType type;
  final CivilDateTime deadline;
  final int estimatedMinutes;
  final TaskPriority priority;
  final int? gradeWeightPct;
  final TaskStatus status;

  /// UTC instant the task was completed; set exactly when [status] is
  /// completed.
  final DateTime? completedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isCompleted => status == TaskStatus.completed;
}

/// What the student enters for a task. Everything the full form adds later
/// (milestones, repeat) is added here, so create and edit stay one path.
final class TaskInput {
  const TaskInput({
    required this.title,
    required this.type,
    required this.deadline,
    required this.estimatedMinutes,
    this.subjectId,
    this.description,
    this.priority = TaskPriority.medium,
    this.gradeWeightPct,
  });

  /// A task of [type] with the type's default estimate and Medium priority.
  factory TaskInput.withDefaults({
    required String title,
    required TaskType type,
    required CivilDateTime deadline,
    String? subjectId,
  }) => TaskInput(
    title: title,
    type: type,
    deadline: deadline,
    estimatedMinutes: TaskDefaults.estimateMinutes(type),
    subjectId: subjectId,
  );

  /// Copy of [task] as input, for the edit form.
  factory TaskInput.fromTask(Task task) => TaskInput(
    title: task.title,
    type: task.type,
    deadline: task.deadline,
    estimatedMinutes: task.estimatedMinutes,
    subjectId: task.subjectId,
    description: task.description,
    priority: task.priority,
    gradeWeightPct: task.gradeWeightPct,
  );

  static const titleField = 'title';
  static const descriptionField = 'description';
  static const estimateField = 'estimatedMinutes';
  static const gradeWeightField = 'gradeWeightPct';

  final String title;
  final TaskType type;
  final CivilDateTime deadline;
  final int estimatedMinutes;
  final String? subjectId;
  final String? description;
  final TaskPriority priority;
  final int? gradeWeightPct;

  /// Every problem with this input (empty list when it can be saved).
  List<FieldIssue> validate() => [
    ?requiredTextIssue(titleField, title, AppLimits.taskTitleMax),
    ?optionalTextIssue(
      descriptionField,
      description,
      AppLimits.taskDescriptionMax,
    ),
    if (estimatedMinutes < AppLimits.estimateMinMinutes ||
        estimatedMinutes > AppLimits.estimateMaxMinutes)
      const FieldIssue(
        estimateField,
        IssueKind.outOfRange,
        limit: AppLimits.estimateMaxMinutes,
      ),
    if (gradeWeightPct != null &&
        (gradeWeightPct! < 0 || gradeWeightPct! > AppLimits.gradeWeightMaxPct))
      const FieldIssue(
        gradeWeightField,
        IssueKind.outOfRange,
        limit: AppLimits.gradeWeightMaxPct,
      ),
  ];

  String get cleanTitle => title.trim();
  String? get cleanDescription => blankToNull(description);
}

/// A task with the subject its list row shows (null: no subject, or the
/// subject was deleted).
final class TaskListItem {
  const TaskListItem({required this.task, required this.subject});

  final Task task;
  final Subject? subject;
}

/// What deleting a task removes, for the confirmation (UX_FLOWS §4).
final class TaskDeletionImpact {
  const TaskDeletionImpact({
    required this.sessionCount,
    required this.trackedMinutes,
    required this.hasLiveSession,
  });

  /// Live study sessions that go with the task.
  final int sessionCount;

  /// Minutes recorded on its completed and skipped sessions.
  final int trackedMinutes;

  /// A session is in progress (active or paused): the delete is refused until
  /// it is finished or skipped.
  final bool hasLiveSession;
}

/// Estimates a new task starts with, per type. Same numbers as the settings
/// column defaults (ARCHITECTURE §5); once planning defaults exist in
/// Settings, quick add reads them from there.
abstract final class TaskDefaults {
  static int estimateMinutes(TaskType type) => switch (type) {
    TaskType.assignment => 120,
    TaskType.project => 360,
    TaskType.quiz => 90,
    TaskType.exam => 240,
    TaskType.reading => 60,
    TaskType.other => 60,
  };
}
