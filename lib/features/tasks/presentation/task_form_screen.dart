import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/adaptive_pickers.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../subjects/application/subject_providers.dart';
import '../application/task_providers.dart';
import '../domain/task.dart';

/// Copy and validation messages of the task form.
abstract final class TaskFormCopy {
  static const newTitle = 'New task';
  static const editTitle = 'Edit task';
  static const save = 'Save';
  static const titleLabel = 'Title';
  static const deadlineLabel = 'Deadline';
  static const typeLabel = 'Type';
  static const subjectLabel = 'Subject';
  static const noSubject = 'No subject';
  static const titleRequired = 'Enter a title.';
  static String titleTooLong(int max) => 'Use $max characters or fewer.';
  static const deadlineRequired = 'Choose a deadline.';
  static const added = 'Task added';
  static const saved = 'Task saved';

  static String typeName(TaskType type) => switch (type) {
    TaskType.assignment => 'Assignment',
    TaskType.project => 'Project',
    TaskType.quiz => 'Quiz',
    TaskType.exam => 'Exam',
    TaskType.reading => 'Reading',
    TaskType.other => 'Other',
  };

  static String? issueMessage(FieldIssue issue) =>
      switch ((issue.field, issue.kind)) {
        (TaskInput.titleField, IssueKind.required) => titleRequired,
        (TaskInput.titleField, IssueKind.tooLong) => titleTooLong(
          issue.limit ?? AppLimits.taskTitleMax,
        ),
        _ => null,
      };
}

/// Create or edit a task. This batch has the essentials (title, deadline date,
/// type, optional subject); the full form (priority, estimate, grade weight,
/// description, milestones, repeat) grows from [_TaskFormBodyState] and
/// [TaskInput] without changing how saving works.
class TaskFormScreen extends ConsumerWidget {
  const TaskFormScreen({super.key, this.taskId});

  /// The task to edit, or null to create one.
  final String? taskId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = taskId;
    if (id == null) return const _TaskFormBody();
    return ref
        .watch(taskProvider(id))
        .when(
          loading: () => const DetailScaffold(
            title: TaskFormCopy.editTitle,
            body: DelayedProgress(),
          ),
          error: (error, _) => DetailScaffold(
            title: TaskFormCopy.editTitle,
            body: ErrorState(error: error),
          ),
          data: (task) => task == null
              ? DetailScaffold(
                  title: TaskFormCopy.editTitle,
                  body: const ErrorState(error: NotFoundFailure()),
                )
              : _TaskFormBody(task: task),
        );
  }
}

class _TaskFormBody extends ConsumerStatefulWidget {
  const _TaskFormBody({this.task});

  final Task? task;

  @override
  ConsumerState<_TaskFormBody> createState() => _TaskFormBodyState();
}

class _TaskFormBodyState extends ConsumerState<_TaskFormBody> {
  late final TextEditingController _title = TextEditingController(
    text: widget.task?.title ?? '',
  );
  late TaskType _type = widget.task?.type ?? TaskType.assignment;
  late CivilDate? _date = widget.task?.deadline.date;
  late String? _subjectId = widget.task?.subjectId;
  String? _titleError;
  String? _dateError;
  bool _saving = false;

  bool get _editing => widget.task != null;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = CivilDate.fromDateTime(ref.read(clockProvider).now());
    final picked = await pickCivilDate(context, initial: _date ?? today);
    if (picked == null || !mounted) return;
    setState(() {
      _date = picked;
      _dateError = null;
    });
  }

  Future<void> _pickType() async {
    final picked = await showOptionPicker<TaskType>(
      context,
      title: TaskFormCopy.typeLabel,
      options: [
        for (final type in TaskType.values)
          AdaptiveAction(
            label: TaskFormCopy.typeName(type),
            value: type,
            isSelected: type == _type,
          ),
      ],
    );
    if (picked != null && mounted) setState(() => _type = picked);
  }

  /// "No subject" in the picker. The sheet returns null when dismissed, so
  /// the choice of no subject needs a value of its own.
  static const _noSubject = '';

  Future<void> _pickSubject() async {
    final subjects = ref.read(subjectSummariesProvider).value ?? const [];
    final picked = await showOptionPicker<String>(
      context,
      title: TaskFormCopy.subjectLabel,
      options: [
        AdaptiveAction<String>(
          label: TaskFormCopy.noSubject,
          value: _noSubject,
          isSelected: _subjectId == null,
        ),
        for (final s in subjects)
          AdaptiveAction<String>(
            label: s.subject.name,
            value: s.subject.id,
            isSelected: s.subject.id == _subjectId,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _subjectId = picked == _noSubject ? null : picked);
  }

  TaskInput _input(CivilDate date) {
    final existing = widget.task;
    if (existing == null) {
      return TaskInput.withDefaults(
        title: _title.text,
        type: _type,
        deadline: CivilDateTime.endOfDay(date),
        subjectId: _subjectId,
      );
    }
    // Editing keeps everything this form does not show.
    return TaskInput(
      title: _title.text,
      type: _type,
      deadline: CivilDateTime(date, existing.deadline.minuteOfDay),
      estimatedMinutes: existing.estimatedMinutes,
      subjectId: _subjectId,
      description: existing.description,
      priority: existing.priority,
      gradeWeightPct: existing.gradeWeightPct,
    );
  }

  Future<void> _save() async {
    final date = _date;
    // A stand-in date lets title problems and a missing date show together.
    final input = _input(
      date ?? CivilDate.fromDateTime(ref.read(clockProvider).now()),
    );
    final issues = input.validate();
    if (date == null || issues.isNotEmpty) {
      _showIssues(issues, missingDate: date == null);
      return;
    }
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(taskRepositoryProvider);
    try {
      if (_editing) {
        await repo.update(widget.task!.id, input);
      } else {
        await repo.create(input);
      }
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(_editing ? TaskFormCopy.saved : TaskFormCopy.added),
          ),
        );
      context.pop();
    } on InvalidInputFailure catch (failure) {
      if (mounted) _showIssues(failure.issues, missingDate: false);
    } on Object catch (error, stack) {
      // Everything entered stays on screen; the student can retry.
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showIssues(List<FieldIssue> issues, {required bool missingDate}) {
    String? title;
    for (final issue in issues) {
      title ??= TaskFormCopy.issueMessage(issue);
    }
    setState(() {
      _titleError = title;
      _dateError = missingDate ? TaskFormCopy.deadlineRequired : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final subjects = ref.watch(subjectSummariesProvider).value ?? const [];
    final subjectName = _subjectId == null
        ? TaskFormCopy.noSubject
        : subjects
                  .where((s) => s.subject.id == _subjectId)
                  .map((s) => s.subject.name)
                  .firstOrNull ??
              TaskFormCopy.noSubject;
    final existing = widget.task;
    final date = _date;
    return DetailScaffold(
      title: _editing ? TaskFormCopy.editTitle : TaskFormCopy.newTitle,
      actions: [
        BarTextButton(
          label: TaskFormCopy.save,
          onPressed: _saving ? null : _save,
        ),
      ],
      body: FormPage(
        children: [
          AdaptiveTextField(
            label: TaskFormCopy.titleLabel,
            controller: _title,
            autofocus: !_editing,
            errorText: _titleError,
            onChanged: (_) {
              if (_titleError != null) setState(() => _titleError = null);
            },
            onSubmitted: (_) => _save(),
          ),
          PickerField(
            label: TaskFormCopy.deadlineLabel,
            value: date == null
                ? null
                : formatDue(
                    existing == null
                        ? CivilDateTime.endOfDay(date)
                        : CivilDateTime(date, existing.deadline.minuteOfDay),
                  ),
            placeholder: 'Choose a date',
            errorText: _dateError,
            onTap: _pickDate,
          ),
          PickerField(
            label: TaskFormCopy.typeLabel,
            value: TaskFormCopy.typeName(_type),
            onTap: _pickType,
          ),
          PickerField(
            label: TaskFormCopy.subjectLabel,
            value: subjectName,
            onTap: _pickSubject,
          ),
        ],
      ),
    );
  }
}
