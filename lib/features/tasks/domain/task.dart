import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/domain/validation.dart';
import '../../../core/time/civil_time.dart';
import '../../settings/domain/planning_defaults.dart';
import '../../subjects/domain/subject.dart';
import 'milestone.dart';
import 'task_progress.dart';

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

/// What the student enters for a task. Create, edit and quick add all go
/// through this one input, so they validate and save the same way.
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
    this.milestones = const [],
  });

  /// A task of [type] with the type's default estimate (from [defaults], the
  /// Settings > Planning defaults, or the factory values) and Medium priority.
  factory TaskInput.withDefaults({
    required String title,
    required TaskType type,
    required CivilDateTime deadline,
    String? subjectId,
    PlanningDefaults defaults = PlanningDefaults.standard,
  }) => TaskInput(
    title: title,
    type: type,
    deadline: deadline,
    estimatedMinutes: defaults.estimateFor(type),
    subjectId: subjectId,
  );

  /// Copy of [task] as input, for the edit form.
  factory TaskInput.fromTask(
    Task task, {
    List<Milestone> milestones = const [],
  }) => TaskInput(
    title: task.title,
    type: task.type,
    deadline: task.deadline,
    estimatedMinutes: task.estimatedMinutes,
    subjectId: task.subjectId,
    description: task.description,
    priority: task.priority,
    gradeWeightPct: task.gradeWeightPct,
    milestones: [for (final m in milestones) MilestoneInput.fromMilestone(m)],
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

  /// The checklist, in order. A milestone with an id is kept (and renamed or
  /// checked); one without is new; saved milestones that are missing are
  /// removed.
  final List<MilestoneInput> milestones;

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
    for (var i = 0; i < milestones.length; i++) ?milestones[i].validate(i),
  ];

  /// This input with [milestones] as its checklist.
  TaskInput replaceMilestones(List<MilestoneInput> milestones) => TaskInput(
    title: title,
    type: type,
    deadline: deadline,
    estimatedMinutes: estimatedMinutes,
    subjectId: subjectId,
    description: description,
    priority: priority,
    gradeWeightPct: gradeWeightPct,
    milestones: milestones,
  );

  /// This input with every milestone unchecked and without ids: the copy a
  /// repeated task starts from.
  TaskInput withUncheckedMilestones() => TaskInput(
    title: title,
    type: type,
    deadline: deadline,
    estimatedMinutes: estimatedMinutes,
    subjectId: subjectId,
    description: description,
    priority: priority,
    gradeWeightPct: gradeWeightPct,
    milestones: [for (final m in milestones) MilestoneInput(title: m.title)],
  );

  String get cleanTitle => title.trim();
  String? get cleanDescription => blankToNull(description);
}

/// A task with the subject its list row shows (null: no subject, or the
/// subject was deleted).
final class TaskListItem {
  const TaskListItem({
    required this.task,
    required this.subject,
    this.trackedMinutes = 0,
    this.milestonesDone = 0,
    this.milestonesTotal = 0,
  });

  final Task task;
  final Subject? subject;

  /// Minutes on the task's completed and skipped sessions.
  final int trackedMinutes;
  final int milestonesDone;
  final int milestonesTotal;

  TaskProgress get progress => TaskProgress(
    trackedMinutes: trackedMinutes,
    estimatedMinutes: task.estimatedMinutes,
    milestonesDone: milestonesDone,
    milestonesTotal: milestonesTotal,
  );
}

/// One task with its checklist and progress, for the edit form.
final class TaskDetail {
  const TaskDetail({
    required this.task,
    required this.milestones,
    required this.trackedMinutes,
  });

  final Task task;
  final List<Milestone> milestones;
  final int trackedMinutes;

  TaskProgress get progress => TaskProgress(
    trackedMinutes: trackedMinutes,
    estimatedMinutes: task.estimatedMinutes,
    milestonesDone: milestones.where((m) => m.isCompleted).length,
    milestonesTotal: milestones.length,
  );
}

/// The status a task has after one of its sessions starts (UX_FLOWS §4): the
/// first session start turns Incomplete into In progress; In progress stays,
/// and a Completed task is never reopened by a session.
TaskStatus statusAfterSessionStart(TaskStatus current) =>
    current == TaskStatus.incomplete ? TaskStatus.inProgress : current;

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

/// The factory estimate of each type: the settings column defaults
/// (ARCHITECTURE §5). What a new task actually starts with is the student's
/// Settings > Planning defaults, read through `planningDefaultsProvider`.
abstract final class TaskDefaults {
  static int estimateMinutes(TaskType type) =>
      PlanningDefaults.standard.estimateFor(type);
}
