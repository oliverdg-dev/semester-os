import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../onboarding/domain/onboarding.dart';
import '../../onboarding/presentation/onboarding_copy.dart';
import '../../onboarding/presentation/onboarding_widgets.dart';
import '../../planner/application/plan_providers.dart';
import '../../planner/domain/scheduling_settings.dart';
import '../../tasks/presentation/task_form_copy.dart';
import '../application/settings_providers.dart';
import '../domain/planning_defaults.dart';

/// Copy and validation messages of Settings > Planning defaults.
abstract final class PlanningDefaultsCopy {
  static const title = 'Planning defaults';
  static const subtitle =
      'Session length, daily limit, estimates and week start';
  static const save = 'Save';
  static const saved = 'Planning defaults saved';
  static const estimatesHeader = 'Estimates by type (minutes)';
  static const changeHeader = 'When to suggest a new plan';
  static const weekStartLabel = 'Week starts on';

  /// The two amounts of the significant-difference rule (SCHEDULING_ALGORITHM,
  /// ARCHITECTURE §9): a task whose study time differs from its estimate by at
  /// least the percentage AND at least the minutes prompts a new plan.
  static const diffPctLabel = 'Changes by at least';
  static const diffMinutesLabel = 'And at least';
  static const diffHelp =
      'SemesterOS suggests a new plan when the time a task really takes '
      'differs from its estimate by at least this percentage and at least '
      'this many minutes.';

  /// Shown after a value, and as a screen reader says it.
  static const minutesUnit = 'min';
  static const minutesSpoken = 'minutes';
  static const percentUnit = '%';
  static const percentSpoken = 'percent';

  static String estimateLabel(TaskType type) => TaskFormCopy.typeName(type);

  static String estimateRange() =>
      'Enter minutes from ${AppLimits.defaultEstimateMinMinutes} to '
      '${AppLimits.defaultEstimateMaxMinutes}.';
  static String diffPctRange() =>
      'Enter a percentage from ${AppLimits.significantDiffPctMin} to '
      '${AppLimits.significantDiffPctMax}.';
  static String diffMinutesRange() =>
      'Enter minutes from ${AppLimits.significantDiffMinutesMin} to '
      '${AppLimits.significantDiffMinutesMax}.';

  static const weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// "Monday" for ISO weekday 1.
  static String weekdayName(int isoWeekday) => weekdays[isoWeekday - 1];

  static String? issueMessage(FieldIssue issue) {
    for (final type in TaskType.values) {
      if (issue.field == PlanningDefaults.estimateField(type)) {
        return estimateRange();
      }
    }
    return switch (issue.field) {
      PlanningDefaults.significantDiffPctField => diffPctRange(),
      PlanningDefaults.significantDiffMinutesField => diffMinutesRange(),
      _ => null,
    };
  }
}

/// Settings > Planning defaults: session length, break and daily limit, the
/// estimate each task type starts with, the day the week starts on, and what
/// counts as a significant estimate change. iOS gets an inset grouped list,
/// Android Material fields (BD6).
class PlanningDefaultsScreen extends ConsumerWidget {
  const PlanningDefaultsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final defaults = ref.watch(planningDefaultsProvider);
    final scheduling = ref.watch(schedulingSettingsProvider);
    if (defaults.hasValue && scheduling.hasValue) {
      return _PlanningDefaultsBody(
        initial: defaults.requireValue,
        scheduling: scheduling.requireValue,
      );
    }
    final error = defaults.error ?? scheduling.error;
    return DetailScaffold(
      title: PlanningDefaultsCopy.title,
      body: error == null
          ? const DelayedProgress()
          : ErrorState(
              error: error,
              goToToday: true,
              onRetry: () {
                ref.invalidate(planningDefaultsProvider);
                ref.invalidate(schedulingSettingsProvider);
              },
            ),
    );
  }
}

class _PlanningDefaultsBody extends ConsumerStatefulWidget {
  const _PlanningDefaultsBody({
    required this.initial,
    required this.scheduling,
  });

  final PlanningDefaults initial;
  final SchedulingSettings scheduling;

  @override
  ConsumerState<_PlanningDefaultsBody> createState() =>
      _PlanningDefaultsBodyState();
}

class _PlanningDefaultsBodyState extends ConsumerState<_PlanningDefaultsBody> {
  late final Map<TaskType, TextEditingController> _estimates = {
    for (final type in TaskType.values)
      type: TextEditingController(text: '${widget.initial.estimateFor(type)}'),
  };
  late final TextEditingController _diffPct = TextEditingController(
    text: '${widget.initial.significantDiffPct}',
  );
  late final TextEditingController _diffMinutes = TextEditingController(
    text: '${widget.initial.significantDiffMinutes}',
  );
  late int _weekStart = widget.initial.weekStartDay;
  late final SchedulingSettings _storedScheduling = widget.scheduling;
  late SchedulingSettings _scheduling = _storedScheduling;

  final _errors = <String, String>{};
  bool _saving = false;
  bool _saved = false;

  late final String _initialSnapshot = _snapshot();

  String _snapshot() => [
    for (final type in TaskType.values) _estimates[type]!.text.trim(),
    _diffPct.text.trim(),
    _diffMinutes.text.trim(),
    _weekStart,
    _scheduling,
  ].join('\u0001');

  bool get _dirty => !_saved && _snapshot() != _initialSnapshot;

  @override
  void dispose() {
    for (final c in _estimates.values) {
      c.dispose();
    }
    _diffPct.dispose();
    _diffMinutes.dispose();
    super.dispose();
  }

  void _edited(String field) => setState(() => _errors.remove(field));

  Future<void> _pickWeekStart() async {
    final picked = await showOptionPicker<int>(
      context,
      title: PlanningDefaultsCopy.weekStartLabel,
      options: [
        for (var day = DateTime.monday; day <= DateTime.sunday; day++)
          AdaptiveAction<int>(
            label: PlanningDefaultsCopy.weekdayName(day),
            value: day,
            isSelected: day == _weekStart,
          ),
      ],
    );
    if (picked != null && mounted) setState(() => _weekStart = picked);
  }

  /// Text that is not a whole number reads as -1, outside every range, so it
  /// is reported like any other out-of-range value.
  static int _number(TextEditingController c) =>
      int.tryParse(c.text.trim()) ?? -1;

  PlanningDefaults _read() => PlanningDefaults(
    estimates: {
      for (final type in TaskType.values) type: _number(_estimates[type]!),
    },
    weekStartDay: _weekStart,
    significantDiffPct: _number(_diffPct),
    significantDiffMinutes: _number(_diffMinutes),
  );

  void _showIssues(List<FieldIssue> issues) {
    final errors = <String, String>{};
    for (final issue in issues) {
      final message = PlanningDefaultsCopy.issueMessage(issue);
      if (message != null) errors.putIfAbsent(issue.field, () => message);
    }
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
    });
  }

  Future<void> _save() async {
    final defaults = _read();
    final issues = defaults.validate();
    if (issues.isNotEmpty) {
      _showIssues(issues);
      return;
    }
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    // The snackbar outlives this page: keep a Tasks FAB free of it.
    final margin = fabClearMargin(context);
    try {
      final scheduling = _scheduling;
      final schedulingRepo = ref.read(schedulingSettingsRepositoryProvider);
      await ref
          .read(settingsRepositoryProvider)
          .savePlanningDefaults(
            defaults,
            // Untouched values are not rewritten.
            alongside: scheduling == _storedScheduling
                ? null
                : () => schedulingRepo.save(scheduling),
          );
      if (!mounted) return;
      setState(() => _saved = true);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text(PlanningDefaultsCopy.saved),
            margin: margin,
          ),
        );
      context.pop();
    } on InvalidInputFailure catch (failure) {
      if (mounted) _showIssues(failure.issues);
    } on Object catch (error, stack) {
      // Everything entered stays on screen; the student can retry.
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedChangesGuard(
      hasChanges: _dirty,
      child: DetailScaffold(
        title: PlanningDefaultsCopy.title,
        actions: [
          BarTextButton(
            label: PlanningDefaultsCopy.save,
            onPressed: _saving ? null : _save,
          ),
        ],
        body: FormPage(
          children: [
            MinutesChoice(
              header: OnboardingCopy.sessionHeader,
              options: OnboardingChoices.sessionMinutes,
              selected: _scheduling.preferredSessionMinutes,
              stored: _storedScheduling.preferredSessionMinutes,
              onChanged: (m) => setState(
                () => _scheduling = _scheduling.copyWith(
                  preferredSessionMinutes: m,
                ),
              ),
            ),
            MinutesChoice(
              header: OnboardingCopy.breakHeader,
              options: OnboardingChoices.breakMinutes,
              selected: _scheduling.breakMinutes,
              stored: _storedScheduling.breakMinutes,
              onChanged: (m) => setState(
                () => _scheduling = _scheduling.copyWith(breakMinutes: m),
              ),
            ),
            MinutesChoice(
              header: OnboardingCopy.limitHeader,
              footer: OnboardingCopy.limitsBody,
              options: OnboardingChoices.dailyLimitMinutes,
              selected: _scheduling.dailyLimitMinutes,
              stored: _storedScheduling.dailyLimitMinutes,
              onChanged: (m) => setState(
                () => _scheduling = _scheduling.copyWith(dailyLimitMinutes: m),
              ),
            ),
            FormSection(
              header: PlanningDefaultsCopy.estimatesHeader,
              children: [
                for (final type in TaskType.values)
                  AdaptiveTextField(
                    label: PlanningDefaultsCopy.estimateLabel(type),
                    unit: PlanningDefaultsCopy.minutesUnit,
                    unitSpoken: PlanningDefaultsCopy.minutesSpoken,
                    controller: _estimates[type]!,
                    inline: true,
                    keyboardType: TextInputType.number,
                    errorText: _errors[PlanningDefaults.estimateField(type)],
                    onChanged: (_) =>
                        _edited(PlanningDefaults.estimateField(type)),
                  ),
              ],
            ),
            FormSection(
              children: [
                PickerField(
                  label: PlanningDefaultsCopy.weekStartLabel,
                  value: PlanningDefaultsCopy.weekdayName(_weekStart),
                  onTap: _pickWeekStart,
                ),
              ],
            ),
            FormSection(
              header: PlanningDefaultsCopy.changeHeader,
              footer: PlanningDefaultsCopy.diffHelp,
              children: [
                AdaptiveTextField(
                  label: PlanningDefaultsCopy.diffPctLabel,
                  unit: PlanningDefaultsCopy.percentUnit,
                  unitSpoken: PlanningDefaultsCopy.percentSpoken,
                  controller: _diffPct,
                  inline: true,
                  keyboardType: TextInputType.number,
                  errorText: _errors[PlanningDefaults.significantDiffPctField],
                  onChanged: (_) =>
                      _edited(PlanningDefaults.significantDiffPctField),
                ),
                AdaptiveTextField(
                  label: PlanningDefaultsCopy.diffMinutesLabel,
                  unit: PlanningDefaultsCopy.minutesUnit,
                  unitSpoken: PlanningDefaultsCopy.minutesSpoken,
                  controller: _diffMinutes,
                  inline: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  errorText:
                      _errors[PlanningDefaults.significantDiffMinutesField],
                  onChanged: (_) =>
                      _edited(PlanningDefaults.significantDiffMinutesField),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
