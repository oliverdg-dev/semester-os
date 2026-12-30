import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

/// A valid task input; override only what a test is about.
TaskInput taskInput(
  String title, {
  String? subjectId,
  TaskType type = TaskType.assignment,
  String date = '2026-10-20',
  int minute = 1439,
  int estimate = 120,
  TaskPriority priority = TaskPriority.medium,
  String? description,
  int? gradeWeight,
}) => TaskInput(
  title: title,
  type: type,
  deadline: CivilDateTime(CivilDate.parse(date), minute),
  estimatedMinutes: estimate,
  subjectId: subjectId,
  priority: priority,
  description: description,
  gradeWeightPct: gradeWeight,
);
