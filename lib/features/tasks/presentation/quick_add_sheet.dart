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
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/adaptive_pickers.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/keyboard_focus.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../../core/widgets/window_controls.dart';
import '../../settings/application/settings_providers.dart';
import '../../settings/domain/planning_defaults.dart';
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

/// The student is done adding tasks (the count is in [QuickAddSession.saved]).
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
  static const saveAndAddAnother = 'Save and add another';

  /// Replaces Cancel once a task was saved: leaving then loses nothing.
  static const done = 'Done';

  /// Under the Type field: what the type plans, from Planning defaults.
  static String typeHelp(int minutes) =>
      'Plans ${formatMinutes(minutes)}. Change in Settings.';

  /// After "Save and add another".
  static String addedAnother(String title) => '"$title" added.';
}

/// State the quick-add sheet shares with the route that presents it.
class QuickAddSession {
  /// Whether dragging the sheet away is allowed. It is while the form holds no
  /// edits: a drag closes the route without asking, so with edits it is off
  /// and Cancel, Back and a tap outside ask "Discard changes?" instead.
  final dragEnabled = ValueNotifier<bool>(true);

  /// Tasks saved while the sheet was open ("Save and add another" keeps it
  /// open), for the confirmation once it closes.
  int saved = 0;

  /// Asked before "More options" closes the sheet; false stays in it.
  Future<bool> Function(BuildContext context)? mayOpenForm;
}

/// The Android quick-add route: a modal bottom sheet whose drag-to-dismiss
/// follows [QuickAddSession.dragEnabled]. `showModalBottomSheet` fixes
/// `enableDrag` when the sheet opens; quick add has to turn it off the moment
/// the student types.
class _QuickAddBottomSheetRoute extends ModalBottomSheetRoute<QuickAddResult> {
  _QuickAddBottomSheetRoute({
    required this.session,
    required super.builder,
    required super.capturedThemes,
    required super.barrierLabel,
    super.constraints,
  }) : super(isScrollControlled: true, useSafeArea: true) {
    session.dragEnabled.addListener(_dragChanged);
  }

  final QuickAddSession session;

  @override
  bool get enableDrag => session.dragEnabled.value;

  void _dragChanged() {
    if (navigator != null) changedExternalState();
  }

  @override
  void dispose() {
    session.dragEnabled.removeListener(_dragChanged);
    super.dispose();
  }
}

/// The iOS quick-add route: a Cupertino sheet whose drag-to-dismiss follows
/// [QuickAddSession.dragEnabled]. The sheet reads `enableDrag` when its
/// transition is built, so the route rebuilds it whenever the flag changes.
class _QuickAddSheetRoute extends CupertinoSheetRoute<QuickAddResult> {
  _QuickAddSheetRoute({
    required this.session,
    required ScrollableWidgetBuilder super.scrollableBuilder,
  }) {
    session.dragEnabled.addListener(_dragChanged);
  }

  final QuickAddSession session;

  @override
  bool get enableDrag => session.dragEnabled.value;

  void _dragChanged() {
    if (navigator != null) changedInternalState();
  }

  @override
  void dispose() {
    session.dragEnabled.removeListener(_dragChanged);
    super.dispose();
  }
}

/// Opens quick add (UX_FLOWS §4): a bottom sheet on Android, a sheet presented
/// the iOS way on iOS. Title, deadline (date, time optional) and type; the
/// estimate comes from Settings > Planning defaults and the priority is
/// Medium. "Save and add another" keeps the sheet open for the next task.
/// Shows "Task added." (or "3 tasks added.") when it closes after saving, and
/// opens the full form when the student chose "More options".
Future<void> showQuickAdd(BuildContext context) async {
  final router = GoRouter.of(context);
  final cupertino = isCupertinoPlatform(Theme.of(context).platform);
  final navigator = Navigator.of(context, rootNavigator: true);
  // The Tasks navigator holds one form: a new one takes the place of an open
  // one, so unsaved edits there are asked about while the sheet still has what
  // was typed.
  final session = QuickAddSession()
    ..mayOpenForm = (context) async =>
        Routes.newTaskFrom(router) != Routes.taskNew ||
        !Routes.hasUnsavedTaskForm(router) ||
        await confirmDiscardChanges(context);
  final route = cupertino
      ? _QuickAddSheetRoute(
          session: session,
          scrollableBuilder: (context, _) => QuickAddForm(session: session),
        ) as Route<QuickAddResult>
      : _QuickAddBottomSheetRoute(
          session: session,
          builder: (context) => QuickAddForm(session: session),
          capturedThemes: InheritedTheme.capture(
            from: context,
            to: navigator.context,
          ),
          barrierLabel: MaterialLocalizations.of(context).scrimLabel,
          constraints: const BoxConstraints(maxWidth: Space.sheetMaxWidth),
        );
  final result = await navigator.push<QuickAddResult>(route);
  final saved = session.saved;
  // The root navigator's context: the caller's may be gone after a resize.
  if (saved > 0 && navigator.mounted) {
    showTaskAddedSnackBar(navigator.context, count: saved);
  }
  if (result case QuickAddMoreOptions(:final draft)) {
    final route = Routes.newTaskFrom(router);
    if (route != Routes.taskNew) {
      await router.pushNamed(route, extra: draft);
      return;
    }
    // Closing first: the same page would keep the old form's state.
    if (router.routerDelegate.currentConfiguration.last.route.name !=
        Routes.tasks) {
      router.goNamed(Routes.tasks);
      await WidgetsBinding.instance.endOfFrame;
    }
    router.goNamed(Routes.taskNew, extra: draft);
  }
}

/// The quick-add form, for the sheet.
class QuickAddForm extends ConsumerStatefulWidget {
  const QuickAddForm({super.key, required this.session});

  final QuickAddSession session;

  @override
  ConsumerState<QuickAddForm> createState() => _QuickAddFormState();
}

class _QuickAddFormState extends ConsumerState<QuickAddForm> {
  final _title = TextEditingController();
  final _titleFocus = FocusNode();
  TaskType _type = TaskType.assignment;
  CivilDate? _date;
  int? _minute;
  String? _titleError;
  String? _dateError;

  /// "Save and add another" confirmation: the title just saved.
  String? _added;

  /// A failed save, shown inside the sheet (a snackbar would sit behind it).
  String? _failure;
  bool _saving = false;
  bool _done = false;

  /// What the form held when it opened, or after the last "Save and add
  /// another": any difference is an unsaved edit.
  late String _initial = _snapshot();

  String _snapshot() => '${_title.text}|${_type.name}|$_date|$_minute';

  bool get _dirty => !_done && _snapshot() != _initial;

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  CivilDate get _today => CivilDate.fromDateTime(ref.read(clockProvider).now());

  PlanningDefaults get _defaults =>
      ref.watch(planningDefaultsProvider).value ?? PlanningDefaults.standard;

  Future<void> _pickDate() async {
    final picked = await ref.read(civilDatePickerProvider)(
      context,
      initial: _date ?? _today,
      // A new deadline can be a little in the past, not back to 2000.
      first: DeadlineRange.first(_today),
    );
    if (picked == null || !mounted) return;
    _chooseDate(picked);
  }

  void _chooseDate(CivilDate date) => setState(() {
    _date = date;
    _dateError = null;
  });

  Future<void> _pickTime() async {
    final picked = await pickMinuteOfDay(
      context,
      initial: _minute ?? DeadlineCopy.defaultMinute,
    );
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

  /// Return on the title: with a title and no date the next thing needed is
  /// the date, so the picker opens; with both, the task is saved.
  void _submit() {
    if (_title.text.trim().isEmpty) {
      setState(() => _titleError = TaskFormCopy.titleRequired);
      return;
    }
    if (_date == null) {
      _pickDate();
    } else {
      _save();
    }
  }

  Future<void> _save({bool another = false}) async {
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
      final title = _title.text.trim();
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
      widget.session.saved++;
      if (another) {
        // Keep the type and the deadline: a batch of tasks often shares them.
        setState(() {
          _added = title;
          _title.clear();
          _titleError = null;
          _initial = _snapshot();
        });
        _titleFocus.requestFocus();
      } else {
        setState(() => _done = true);
        Navigator.of(context).pop(const QuickAddSaved());
      }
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

  Future<void> _moreOptions() async {
    final may = await widget.session.mayOpenForm?.call(context) ?? true;
    if (!may || !mounted) return;
    Navigator.of(context).pop(
      QuickAddMoreOptions(
        TaskDraft(
          title: _title.text,
          type: _type,
          date: _date,
          minuteOfDay: _minute,
        ),
      ),
    );
  }

  /// Cancel, or Done once a task was saved and nothing new was typed: leaves
  /// at once. With edits it asks first.
  void _cancel() {
    if (widget.session.saved > 0 && !_dirty) {
      Navigator.of(context).pop(const QuickAddSaved());
    } else {
      Navigator.of(context).maybePop();
    }
  }

  String get _cancelLabel =>
      widget.session.saved > 0 ? QuickAddCopy.done : TaskFormCopy.cancel;

  /// The sections of the form, in order.
  List<Widget> _sections() => [
    FormSection(
      footerWidget: _added == null ? null : _AddedNotice(title: _added!),
      children: [
        AdaptiveTextField(
          label: TaskFormCopy.titleLabel,
          controller: _title,
          focusNode: _titleFocus,
          autofocus: true,
          errorText: _titleError,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {
            _titleError = null;
            _added = null;
          }),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ),
    DeadlineFields(
      layout: DeadlineLayout.compact,
      date: _date,
      minuteOfDay: _minute,
      dateError: _dateError,
      onPickDate: _pickDate,
      onPickTime: _pickTime,
      onEndOfDayChanged: (endOfDay) => setState(
        () => _minute = endOfDay ? null : DeadlineCopy.defaultMinute,
      ),
      today: _today,
      onChooseDate: _chooseDate,
    ),
    FormSection(
      children: [
        PickerField(
          label: TaskFormCopy.typeLabel,
          value: TaskFormCopy.typeName(_type),
          helperText: QuickAddCopy.typeHelp(_defaults.estimateFor(_type)),
          onTap: _pickType,
        ),
        if (_failure != null) FormBlock(child: FieldError(message: _failure!)),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // Dragging the sheet away is allowed only while nothing was edited.
    final dragOk = !_dirty;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.session.dragEnabled.value = dragOk;
    });
    final ios = isCupertinoPlatform(Theme.of(context).platform);
    return EscapeCancels(
      onCancel: _saving ? null : _cancel,
      child: UnsavedChangesGuard(
        hasChanges: _dirty,
        child: ios ? _ios(context) : _android(context),
      ),
    );
  }

  Widget _ios(BuildContext context) {
    final inset = windowControlsInset(context, sheet: true);
    return Scaffold(
      appBar: CupertinoNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        leading: Padding(
          padding: EdgeInsets.only(left: inset),
          child: BarTextButton(label: _cancelLabel, onPressed: _cancel),
        ),
        middle: barTitle(QuickAddCopy.title, inset: inset),
        trailing: BarTextButton(
          label: TaskFormCopy.save,
          onPressed: _saving ? null : _save,
        ),
      ),
      body: FormPage(
        children: [
          ..._sections(),
          FormSection(
            children: [
              InlineActionButton(
                label: QuickAddCopy.saveAndAddAnother,
                icon: Icons.add,
                iosIcon: CupertinoIcons.add_circled,
                onPressed: _saving ? null : () => _save(another: true),
              ),
              InlineActionButton(
                label: QuickAddCopy.moreOptions,
                icon: Icons.tune,
                iosIcon: CupertinoIcons.slider_horizontal_3,
                onPressed: _moreOptions,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _android(BuildContext context) {
    final theme = Theme.of(context);
    final sections = _sections();
    // The title and the fields scroll; the actions stay pinned at the bottom,
    // so Save is always reachable at large text sizes and above the keyboard.
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: LayoutBuilder(
          builder: (context, sheet) => Column(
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
                      for (final section in sections) ...[
                        const SizedBox(height: Space.lg),
                        section,
                      ],
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: AppButton.text(
                          label: QuickAddCopy.moreOptions,
                          onPressed: _moreOptions,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // At large text on a short window the buttons alone are taller
              // than the sheet: they scroll too, from the Save end.
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: sheet.maxHeight * 0.6),
                child: SingleChildScrollView(
                  reverse: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.lg,
                      Space.sm,
                      Space.lg,
                      Space.lg,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      // Tight enough for one row from 360 dp.
                      spacing: Space.xs,
                      runSpacing: Space.sm,
                      children: [
                        TextButton(
                          onPressed: _cancel,
                          child: Text(_cancelLabel),
                        ),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.lg,
                            ),
                          ),
                          onPressed: _saving
                              ? null
                              : () => _save(another: true),
                          child: const Text(QuickAddCopy.saveAndAddAnother),
                        ),
                        FilledButton(
                          onPressed: _saving ? null : _save,
                          child: const Text(TaskFormCopy.save),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Save and add another" confirmation under the title: a check mark and the
/// name of the task just saved, announced to a screen reader.
class _AddedNotice extends StatelessWidget {
  const _AddedNotice({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final color = context.semantic.success;
    final style = ios ? context.appText.iosCaption : theme.textTheme.bodySmall;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ios
                ? CupertinoIcons.check_mark_circled
                : Icons.check_circle_outline,
            size: 18,
            color: color,
          ),
          const SizedBox(width: Space.xs),
          Expanded(
            child: Text(
              QuickAddCopy.addedAnother(title),
              style: style?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
