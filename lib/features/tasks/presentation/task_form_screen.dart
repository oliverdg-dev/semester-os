import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../../app/theme/app_theme.dart';
import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/adaptive_pickers.dart';
import '../../../core/widgets/adaptive_segmented.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../planner/presentation/plan_actions.dart';
import '../../settings/application/settings_providers.dart';
import '../../settings/domain/planning_defaults.dart';
import '../../subjects/application/subject_providers.dart';
import '../application/task_providers.dart';
import '../domain/milestone.dart';
import '../domain/task.dart';
import '../domain/task_draft.dart';
import '../domain/task_progress.dart';
import '../domain/weekly_repeat.dart';
import 'master_detail.dart' show TasksEmptyDetail;
import 'task_actions.dart' show taskAddedSnackBar;
import 'task_form_copy.dart';
import 'widgets/deadline_fields.dart';
import 'widgets/milestone_editor.dart';
import 'widgets/task_progress_view.dart';

/// Create or edit a task (UX_FLOWS §4): title, subject, type, deadline (date
/// and optional time), estimate, priority, grade weight, description,
/// milestones and, when creating, a weekly repeat. [draft] carries what quick
/// add had entered ("More options").
class TaskFormScreen extends ConsumerWidget {
  const TaskFormScreen({super.key, this.taskId, this.draft});

  /// The task to edit, or null to create one.
  final String? taskId;
  final TaskDraft? draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = taskId;
    if (id == null) return _TaskFormBody(draft: draft);
    // The detail is read once; the live list says when the task has gone.
    final gone =
        ref
            .watch(taskListProvider)
            .value
            ?.every((item) => item.task.id != id) ??
        false;
    return ref
        .watch(taskProvider(id))
        .when(
          loading: () => const DetailScaffold(
            title: TaskFormCopy.editTitle,
            body: DelayedProgress(),
          ),
          error: (error, _) => DetailScaffold(
            title: TaskFormCopy.editTitle,
            body: ErrorState(
              error: error,
              goToToday: true,
              onRetry: () => ref.invalidate(taskProvider(id)),
            ),
          ),
          data: (detail) => detail == null || gone
              ? PaneScope.of(context)
                    ? const CloseOwnPage(
                        close: true,
                        child: TasksEmptyDetail(subjects: false),
                      )
                    : DetailScaffold(
                        title: TaskFormCopy.editTitle,
                        body: const ErrorState(error: NotFoundFailure()),
                      )
              : _TaskFormBody(detail: detail),
        );
  }
}

class _TaskFormBody extends ConsumerStatefulWidget {
  const _TaskFormBody({this.detail, this.draft});

  final TaskDetail? detail;
  final TaskDraft? draft;

  @override
  ConsumerState<_TaskFormBody> createState() => _TaskFormBodyState();
}

class _TaskFormBodyState extends ConsumerState<_TaskFormBody> {
  final _title = TextEditingController();
  final _estimate = TextEditingController();
  final _gradeWeight = TextEditingController();
  final _description = TextEditingController();
  final _milestones = <MilestoneDraft>[];

  TaskType _type = TaskType.assignment;
  TaskPriority _priority = TaskPriority.medium;
  CivilDate? _date;
  int? _minute;
  String? _subjectId;
  bool _repeat = false;
  CivilDate? _repeatUntil;

  /// The student typed in the estimate field: stop following the type default.
  bool _estimateTouched = false;

  /// Inline error per field name ([TaskInput.titleField], 'deadline', ...).
  final _errors = <String, String>{};
  bool _saving = false;
  bool _saved = false;

  /// What the form looked like when it opened; any difference is an unsaved
  /// change.
  late final String _initial;

  static const _deadlineField = 'deadline';

  bool get _editing => widget.detail != null;
  Task? get _task => widget.detail?.task;

  @override
  void initState() {
    super.initState();
    final task = _task;
    if (task != null) {
      _title.text = task.title;
      _type = task.type;
      _priority = task.priority;
      _date = task.deadline.date;
      _minute = task.deadline.minuteOfDay == AppLimits.endOfDayMinute
          ? null
          : task.deadline.minuteOfDay;
      _subjectId = task.subjectId;
      _estimate.text = '${task.estimatedMinutes}';
      _estimateTouched = true;
      _gradeWeight.text = task.gradeWeightPct?.toString() ?? '';
      _description.text = task.description ?? '';
      for (final m in widget.detail!.milestones) {
        _milestones.add(MilestoneDraft.from(m));
      }
    } else {
      _estimate.text = '${_defaults.estimateFor(_type)}';
    }
    _initial = _snapshot();

    final draft = widget.draft;
    if (draft != null) {
      _title.text = draft.title;
      _type = draft.type;
      _date = draft.date;
      _minute = draft.minuteOfDay;
      _estimate.text = '${_defaults.estimateFor(_type)}';
    }
    if (!_editing) {
      // Defaults load asynchronously; until the student types an estimate it
      // follows the type default.
      ref.listenManual(planningDefaultsProvider, (_, _) => _followDefault());
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _estimate.dispose();
    _gradeWeight.dispose();
    _description.dispose();
    for (final m in _milestones) {
      m.dispose();
    }
    super.dispose();
  }

  PlanningDefaults get _defaults =>
      ref.read(planningDefaultsProvider).value ?? PlanningDefaults.standard;

  void _followDefault() {
    if (_estimateTouched || !mounted) return;
    setState(() => _estimate.text = '${_defaults.estimateFor(_type)}');
  }

  /// Every value of the form as one string, to tell whether anything changed.
  /// An estimate nobody typed is left out: it follows the type.
  String _snapshot() => [
    _title.text,
    _type.name,
    _priority.name,
    _date,
    _minute,
    _subjectId,
    _estimateTouched ? _estimate.text : 'auto',
    _gradeWeight.text,
    _description.text,
    _repeat,
    _repeatUntil,
    for (final m in _milestones) '${m.id}:${m.done}:${m.controller.text}',
  ].join('\u0001');

  bool get _dirty => !_saved && _snapshot() != _initial;

  CivilDate get _today => CivilDate.fromDateTime(ref.read(clockProvider).now());

  void _clear(String field) {
    if (_errors.containsKey(field)) _errors.remove(field);
  }

  Future<void> _pickDate() async {
    final picked = await ref.read(civilDatePickerProvider)(
      context,
      initial: _date ?? _today,
      // A new deadline can be a little in the past, not back to 2000; an
      // existing older one stays pickable while editing.
      first: DeadlineRange.first(_today, existing: _task?.deadline.date),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = picked;
      _clear(_deadlineField);
      _clear(WeeklyRepeat.untilField);
    });
  }

  Future<void> _pickTime() async {
    final picked = await pickMinuteOfDay(context, initial: _minute ?? 9 * 60);
    if (picked != null && mounted) setState(() => _minute = picked);
  }

  Future<void> _pickRepeatUntil() async {
    final first = _date ?? _today;
    final picked = await ref.read(civilDatePickerProvider)(
      context,
      initial: _repeatUntil ?? first.addDays(7),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _repeatUntil = picked;
      _clear(WeeklyRepeat.untilField);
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
    if (picked == null || !mounted) return;
    setState(() {
      _type = picked;
      if (!_estimateTouched) {
        _estimate.text = '${_defaults.estimateFor(picked)}';
        _clear(TaskInput.estimateField);
      }
    });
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

  // Milestones.
  void _addMilestone() => setState(() => _milestones.add(MilestoneDraft()));

  void _moveMilestone(int index, int delta) => setState(() {
    final to = index + delta;
    if (to < 0 || to >= _milestones.length) return;
    _milestones.insert(to, _milestones.removeAt(index));
    _errors.removeWhere((k, _) => k.startsWith(MilestoneInput.fieldPrefix));
  });

  void _removeMilestone(int index) => setState(() {
    _milestones.removeAt(index).dispose();
    _errors.removeWhere((k, _) => k.startsWith(MilestoneInput.fieldPrefix));
  });

  /// Reads the form into a [TaskInput]. The estimate and grade weight are text
  /// the student may have mistyped: a value that is not a whole number is
  /// reported in [problems] and replaced by a stand-in so everything else is
  /// still validated and every error shows at once.
  TaskInput _input(CivilDate date, Set<String> problems) {
    final estimate = int.tryParse(_estimate.text.trim());
    if (estimate == null) problems.add(TaskInput.estimateField);
    final gradeText = _gradeWeight.text.trim();
    final grade = gradeText.isEmpty ? null : int.tryParse(gradeText);
    if (gradeText.isNotEmpty && grade == null) {
      problems.add(TaskInput.gradeWeightField);
    }
    return TaskInput(
      title: _title.text,
      type: _type,
      deadline: CivilDateTime(date, _minute ?? AppLimits.endOfDayMinute),
      estimatedMinutes: estimate ?? AppLimits.estimateMinMinutes,
      subjectId: _subjectId,
      description: _description.text,
      priority: _priority,
      gradeWeightPct: grade,
      milestones: [for (final m in _milestones) m.toInput()],
    );
  }

  Future<void> _save() async {
    final date = _date;
    final problems = <String>{};
    // A stand-in date lets the other problems show together with a missing one.
    final input = _input(date ?? _today, problems);
    final issues = [
      ...input.validate(),
      for (final p in problems) FieldIssue(p, IssueKind.invalid),
    ];
    final repeat = _repeatUntil == null
        ? null
        : WeeklyRepeat(until: _repeatUntil!);
    if (_repeat && !_editing) {
      if (_repeatUntil == null) {
        issues.add(
          const FieldIssue(WeeklyRepeat.untilField, IssueKind.required),
        );
      } else if (repeat != null) {
        issues.addAll(repeat.validate(input.deadline));
      }
    }
    if (date == null || issues.isNotEmpty) {
      _showIssues(issues, missingDate: date == null);
      return;
    }
    setState(() => _saving = true);
    final repo = ref.read(taskRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final margin = fabClearMargin(context);
    final router = GoRouter.of(context);
    final container = ProviderScope.containerOf(context);
    try {
      var count = 1;
      if (_editing) {
        await repo.update(_task!.id, input);
      } else if (_repeat && repeat != null) {
        count = (await repo.createRepeating(input, repeat)).length;
      } else {
        await repo.create(input);
      }
      if (!mounted) return;
      // Saved: leaving is not a loss, so no "Discard changes?".
      setState(() => _saved = true);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          _editing
              ? SnackBar(content: Text(TaskFormCopy.saved), margin: margin)
              : taskAddedSnackBar(
                  count: count,
                  margin: margin,
                  onSchedule: () => startPlanning(router, container),
                ),
        );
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
    final errors = <String, String>{};
    for (final issue in issues) {
      final message =
          issue.field == WeeklyRepeat.untilField &&
              issue.kind == IssueKind.required
          ? TaskFormCopy.repeatUntilRequired
          : TaskFormCopy.issueMessage(issue);
      if (message != null) errors.putIfAbsent(issue.field, () => message);
    }
    if (missingDate) errors[_deadlineField] = TaskFormCopy.deadlineRequired;
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
    });
  }

  Map<int, String> get _milestoneErrors => {
    for (var i = 0; i < _milestones.length; i++)
      i: ?_errors[MilestoneInput.field(i)],
  };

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
    return CloseOwnPage(
      close: _saved,
      child: UnsavedChangesGuard(
        hasChanges: _dirty,
        child: DetailScaffold(
          title: _editing ? TaskFormCopy.editTitle : TaskFormCopy.newTitle,
          actions: [
            BarTextButton(
              label: TaskFormCopy.save,
              onPressed: _saving ? null : _save,
            ),
          ],
          body: FormPage(
            children: [
              FormSection(
                children: [
                  AdaptiveTextField(
                    label: TaskFormCopy.titleLabel,
                    controller: _title,
                    autofocus: !_editing && widget.draft == null,
                    errorText: _errors[TaskInput.titleField],
                    onChanged: (_) =>
                        setState(() => _clear(TaskInput.titleField)),
                  ),
                ],
              ),
              DeadlineFields(
                date: _date,
                minuteOfDay: _minute,
                dateError: _errors[_deadlineField],
                onPickDate: _pickDate,
                onPickTime: _pickTime,
                onEndOfDayChanged: (endOfDay) => setState(
                  () => _minute = endOfDay ? null : DeadlineCopy.defaultMinute,
                ),
              ),
              FormSection(
                children: [
                  PickerField(
                    label: TaskFormCopy.subjectLabel,
                    value: subjectName,
                    onTap: _pickSubject,
                  ),
                  PickerField(
                    label: TaskFormCopy.typeLabel,
                    value: TaskFormCopy.typeName(_type),
                    onTap: _pickType,
                  ),
                  AdaptiveTextField(
                    label: TaskFormCopy.estimateLabel,
                    unit: TaskFormCopy.minutesUnit,
                    unitSpoken: TaskFormCopy.minutesSpoken,
                    inline: true,
                    controller: _estimate,
                    keyboardType: TextInputType.number,
                    errorText: _errors[TaskInput.estimateField],
                    onChanged: (_) => setState(() {
                      _estimateTouched = true;
                      _clear(TaskInput.estimateField);
                    }),
                  ),
                  LabeledField(
                    label: TaskFormCopy.priorityLabel,
                    child: AdaptiveSegmentedControl<TaskPriority>(
                      semanticLabel: TaskFormCopy.priorityLabel,
                      selected: _priority,
                      onChanged: (value) => setState(() => _priority = value),
                      segments: [
                        for (final p in TaskPriority.values)
                          (p, TaskFormCopy.priorityName(p)),
                      ],
                    ),
                  ),
                ],
              ),
              FormSection(
                header: TaskFormCopy.moreDetailsLabel,
                children: [
                  AdaptiveTextField(
                    label: TaskFormCopy.gradeWeightLabel,
                    unit: TaskFormCopy.percentUnit,
                    unitSpoken: TaskFormCopy.percentSpoken,
                    inline: true,
                    controller: _gradeWeight,
                    keyboardType: TextInputType.number,
                    errorText: _errors[TaskInput.gradeWeightField],
                    onChanged: (_) =>
                        setState(() => _clear(TaskInput.gradeWeightField)),
                  ),
                  AdaptiveTextField(
                    label: TaskFormCopy.descriptionLabel,
                    controller: _description,
                    maxLines: 6,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    errorText: _errors[TaskInput.descriptionField],
                    onChanged: (_) =>
                        setState(() => _clear(TaskInput.descriptionField)),
                  ),
                ],
              ),
              MilestoneEditor(
                drafts: _milestones,
                errors: _milestoneErrors,
                onAdd: _addMilestone,
                onChanged: (i) => setState(() {
                  _clear(MilestoneInput.field(i));
                }),
                onMove: _moveMilestone,
                onRemove: _removeMilestone,
              ),
              if (_editing) _progress(),
              if (!_editing) _repeatSection(),
            ],
          ),
        ),
      ),
    );
  }

  /// Tracked time against the estimate in the form, milestones as checked now.
  Widget _progress() {
    final detail = widget.detail!;
    final progress = TaskProgress(
      trackedMinutes: detail.trackedMinutes,
      estimatedMinutes:
          int.tryParse(_estimate.text.trim()) ?? detail.task.estimatedMinutes,
      milestonesDone: _milestones.where((m) => m.done).length,
      milestonesTotal: _milestones.length,
    );
    return FormSection(
      header: TaskFormCopy.progressLabel,
      children: [
        FormBlock(
          child: TaskProgressView(progress: progress, alwaysShowTracked: true),
        ),
      ],
    );
  }

  Widget _repeatSection() {
    final theme = Theme.of(context);
    final cupertino = isCupertinoPlatform(theme.platform);
    final date = _date;
    final until = _repeatUntil;
    String? preview;
    if (_repeat) {
      if (date == null) {
        preview = 'Choose a deadline first.';
      } else if (until == null) {
        preview = 'Choose an end date to see how many tasks this creates.';
      } else {
        final first = CivilDateTime(date, _minute ?? AppLimits.endOfDayMinute);
        final count = WeeklyRepeat(until: until).count(first);
        if (count > 0) {
          preview = TaskFormCopy.repeatPreview(
            first: first,
            until: until,
            count: count,
          );
        }
      }
    }
    return FormSection(
      footerWidget: preview == null
          ? null
          : Semantics(
              liveRegion: true,
              child: Text(
                preview,
                style: cupertino
                    ? context.appText.iosCaption
                    : theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
              ),
            ),
      children: [
        SwitchRow(
          label: TaskFormCopy.repeatLabel,
          value: _repeat,
          onChanged: (value) => setState(() {
            _repeat = value;
            _clear(WeeklyRepeat.untilField);
          }),
        ),
        if (_repeat)
          PickerField(
            label: TaskFormCopy.repeatUntilLabel,
            value: until == null ? null : formatCivilDate(until),
            placeholder: TaskFormCopy.repeatUntilPlaceholder,
            errorText: _errors[WeeklyRepeat.untilField],
            onTap: _pickRepeatUntil,
          ),
      ],
    );
  }
}
