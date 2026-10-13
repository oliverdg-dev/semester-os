import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';

/// One step of a task's checklist ("Outline", "First draft"). Counted
/// separately from tracked study minutes (UX_FLOWS §4).
final class Milestone {
  const Milestone({
    required this.id,
    required this.taskId,
    required this.title,
    required this.isCompleted,
    required this.sortOrder,
  });

  final String id;
  final String taskId;
  final String title;
  final bool isCompleted;

  /// Position in the checklist, 0 first.
  final int sortOrder;
}

/// A milestone as the form edits it. A null [id] is a new milestone; the list
/// order is the checklist order.
final class MilestoneInput {
  const MilestoneInput({
    this.id,
    required this.title,
    this.isCompleted = false,
  });

  factory MilestoneInput.fromMilestone(Milestone m) =>
      MilestoneInput(id: m.id, title: m.title, isCompleted: m.isCompleted);

  final String? id;
  final String title;
  final bool isCompleted;

  String get cleanTitle => title.trim();

  /// Field name of the milestone at [index], for a form's inline error.
  static const fieldPrefix = 'milestone';
  static String field(int index) => '$fieldPrefix$index';

  FieldIssue? validate(int index) =>
      requiredTextIssue(field(index), title, AppLimits.milestoneTitleMax);
}
