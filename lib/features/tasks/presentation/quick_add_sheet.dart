import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../app/router.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/adaptive_pickers.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../settings/application/settings_providers.dart';
import '../application/task_providers.dart';
import '../domain/task.dart';
import '../domain/task_draft.dart';
import 'task_actions.dart';
import 'task_form_copy.dart';
import 'widgets/deadline_fields.dart';

/// What closing quick add produced.
sealed class QuickAddResult {
  const QuickAddResult();
}

/// A task was saved.
final class QuickAddSaved extends QuickAddResult {
  const QuickAddSaved();
}

/// The student chose "More options": open the full form with [draft].
final class QuickAddMoreOptions extends QuickAddResult {
  const QuickAddMoreOptions(this.draft);
  final TaskDraft draft;
}

/// Copy of quick add (UX_FLOWS §4).
abstract final class QuickAddCopy {
  static const title = 'Quick add';
  static const moreOptions = 'More options';
}

/// Opens quick add (UX_FLOWS §4): a bottom sheet on Android, a sheet presented
/// the iOS way on iOS. Title, deadline (date, time optional) and type; the
/// estimate comes from Settings > Planning defaults and the priority is
/// Medium. Shows "Task added." when it saved, and opens the full form when the
/// student chose "More options".
Future<void> showQuickAdd(BuildContext context) async {
  final router = GoRouter.of(context);
  final cupertino = isCupertinoPlatform(Theme.of(context).platform);
  // Dragging a sheet away would bypass the unsaved-changes prompt (a drag
  // dismisses with Navigator.pop), so the sheet is left through Cancel, back
  // or a tap outside, all of which ask first.
  final result = cupertino
      ? await showCupertinoSheet<QuickAddResult>(
          context: context,
          enableDrag: false,
          scrollableBuilder: (context, _) => const QuickAddForm(),
        )
      : await showModalBottomSheet<QuickAddResult>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          enableDrag: false,
          constraints: const BoxConstraints(maxWidth: Space.maxContentWidth),
          builder: (context) => const QuickAddForm(),
        );
  switch (result) {
    case QuickAddSaved():
      if (context.mounted) showTaskAddedSnackBar(context);
    case QuickAddMoreOptions(:final draft):
      await router.pushNamed(Routes.taskNew, extra: draft);
    case null:
      break;
  }
}

/// The quick-add form, for the sheet.
class QuickAddForm extends ConsumerStatefulWidget {
  const QuickAddForm({super.key});

  @override
  ConsumerState<QuickAddForm> createState() => _QuickAddFormState();
}

class _QuickAddFormState extends ConsumerState<QuickAddForm> {
  final _title = TextEditingController();
  TaskType _type = TaskType.assignment;
  CivilDate? _date;
  int? _minute;
  String? _titleError;
  String? _dateError;

  /// A failed save, shown inside the sheet (a snackbar would sit behind it).
  String? _failure;
  bool _saving = false;
  bool _done = false;

  late final String _initial = _snapshot();

  String _snapshot() => '${_title.text}|${_type.name}|$_date|$_minute';

  bool get _dirty => !_done && _snapshot() != _initial;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  CivilDate get _today => CivilDate.fromDateTime(ref.read(clockProvider).now());

  Future<void> _pickDate() async {
    final picked = await ref.read(civilDatePickerProvider)(
      context,
      initial: _date ?? _today,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = picked;
      _dateError = null;
    });
  }

  Future<void> _pickTime() async {
    final picked = await pickMinuteOfDay(context, initial: _minute ?? 9 * 60);
    if (picked != null && mounted) setState(() => _minute = picked);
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

  CivilDateTime _deadline(CivilDate date) =>
      CivilDateTime(date, _minute ?? AppLimits.endOfDayMinute);

  Future<void> _save() async {
    final date = _date;
    final check = TaskInput.withDefaults(
      title: _title.text,
      type: _type,
      deadline: _deadline(date ?? _today),
    );
    final issues = check.validate();
    if (date == null || issues.isNotEmpty) {
      _showIssues(issues, missingDate: date == null);
      return;
    }
    setState(() {
      _saving = true;
      _failure = null;
    });
    try {
      // Read at save time, so a default edited a moment ago applies.
      final defaults = await ref
          .read(settingsRepositoryProvider)
          .planningDefaults();
      await ref
          .read(taskRepositoryProvider)
          .create(
            TaskInput.withDefaults(
              title: _title.text,
              type: _type,
              deadline: _deadline(date),
              defaults: defaults,
            ),
          );
      if (!mounted) return;
      setState(() => _done = true);
      Navigator.of(context).pop(const QuickAddSaved());
    } on InvalidInputFailure catch (failure) {
      if (mounted) _showIssues(failure.issues, missingDate: false);
    } on Object catch (error, stack) {
      // Everything entered stays on screen; the student can retry.
      if (mounted) {
        setState(() => _failure = failureMessage(ref, error, stack));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showIssues(List<FieldIssue> issues, {required bool missingDate}) {
    String? title;
    for (final issue in issues) {
      if (issue.field == TaskInput.titleField) {
        title ??= TaskFormCopy.issueMessage(issue);
      }
    }
    setState(() {
      _titleError = title;
      _dateError = missingDate ? TaskFormCopy.deadlineRequired : null;
    });
  }

  void _moreOptions() => Navigator.of(context).pop(
    QuickAddMoreOptions(
      TaskDraft(
        title: _title.text,
        type: _type,
        date: _date,
        minuteOfDay: _minute,
      ),
    ),
  );

  /// Cancel: leaves at once, or asks first when something was entered.
  void _cancel() => Navigator.of(context).maybePop();

  List<Widget> _fields() => [
    AdaptiveTextField(
      label: TaskFormCopy.titleLabel,
      controller: _title,
      autofocus: true,
      errorText: _titleError,
      onChanged: (_) => setState(() => _titleError = null),
      onSubmitted: (_) => _save(),
    ),
    DeadlineFields(
      date: _date,
      minuteOfDay: _minute,
      dateError: _dateError,
      onPickDate: _pickDate,
      onPickTime: _pickTime,
      onClearTime: () => setState(() => _minute = null),
    ),
    PickerField(
      label: TaskFormCopy.typeLabel,
      value: TaskFormCopy.typeName(_type),
      onTap: _pickType,
    ),
    if (_failure != null) FieldError(message: _failure!),
  ];

  @override
  Widget build(BuildContext context) {
    final ios = isCupertinoPlatform(Theme.of(context).platform);
    return UnsavedChangesGuard(
      hasChanges: _dirty,
      child: ios ? _ios(context) : _android(context),
    );
  }

  Widget _ios(BuildContext context) => Scaffold(
    appBar: CupertinoNavigationBar(
      automaticallyImplyLeading: false,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      leading: BarTextButton(label: TaskFormCopy.cancel, onPressed: _cancel),
      middle: const Text(QuickAddCopy.title),
      trailing: BarTextButton(
        label: TaskFormCopy.save,
        onPressed: _saving ? null : _save,
      ),
    ),
    body: FormPage(
      children: [
        ..._fields(),
        InlineActionButton(
          label: QuickAddCopy.moreOptions,
          icon: Icons.tune,
          iosIcon: CupertinoIcons.slider_horizontal_3,
          onPressed: _moreOptions,
        ),
      ],
    ),
  );

  Widget _android(BuildContext context) {
    final theme = Theme.of(context);
    final fields = _fields();
    // The title and the fields scroll; the actions stay pinned at the bottom,
    // so Save is always reachable at large text sizes and above the keyboard.
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A scroll view sized to its content: the sheet is as tall as its
            // content, up to the screen, and every field is built at once.
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.lg,
                  Space.lg,
                  Space.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        QuickAddCopy.title,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    for (final field in fields) ...[
                      const SizedBox(height: Space.lg),
                      field,
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.sm,
                Space.lg,
                Space.lg,
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  TextButton(
                    onPressed: _moreOptions,
                    child: const Text(QuickAddCopy.moreOptions),
                  ),
                  TextButton(
                    onPressed: _cancel,
                    child: const Text(TaskFormCopy.cancel),
                  ),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: const Text(TaskFormCopy.save),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
