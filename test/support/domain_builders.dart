import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

/// Plain domain objects for pure-function tests (no database, no widgets).
final epoch = DateTime.utc(2026, 10, 1);

Task domainTask(
  String id, {
  int estimate = 60,
  bool completed = false,
  String date = '2026-10-30',
}) => Task(
  id: id,
  subjectId: null,
  title: 'Task $id',
  description: null,
  type: TaskType.assignment,
  deadline: CivilDateTime(CivilDate.parse(date), 1439),
  estimatedMinutes: estimate,
  priority: TaskPriority.medium,
  gradeWeightPct: null,
  status: completed ? TaskStatus.completed : TaskStatus.incomplete,
  completedAt: completed ? epoch : null,
  createdAt: epoch,
  updatedAt: epoch,
);

/// A session between two UTC instants.
StudySession domainSession(
  String id, {
  String task = 'a',
  required DateTime start,
  required DateTime end,
  SessionStatus status = SessionStatus.planned,
  bool adHoc = false,
  bool pinned = false,
  DateTime? startedAt,
  DateTime? endedAt,
  DateTime? segment,
  int accumulated = 0,
  int? actual,
  DateTime? createdAt,
}) => StudySession(
  id: id,
  taskId: task,
  plannedStart: start,
  plannedEnd: end,
  status: status,
  isPinned: pinned,
  isAdHoc: adHoc,
  startedAt: startedAt,
  endedAt: endedAt,
  segmentStartedAt: segment,
  accumulatedSeconds: accumulated,
  actualMinutes: actual,
  createdAt: createdAt ?? epoch,
  updatedAt: epoch,
);
