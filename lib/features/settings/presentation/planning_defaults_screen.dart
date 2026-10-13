import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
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
import '../../tasks/presentation/task_form_copy.dart';
import '../application/settings_providers.dart';
import '../domain/planning_defaults.dart';

/// Copy and validation messages of Settings > Planning defaults.
abstract final class PlanningDefaultsCopy {
  static const title = 'Planning defaults';
  static const subtitle =
      'Estimates by type, week start, plan-change threshold';
  static const save = 'Save';
  static const saved = 'Planning defaults saved';
  static const estimatesHeader = 'Estimates by type';
  static const weekHeader = 'Week';
  static const changeHeader = 'Plan changes';
  static const weekStartLabel = 'Week starts on';
  static const diffPctLabel = 'Significant difference (%)';
  static const diffMinutesLabel = 'Significant difference (minutes)';
  static const diffHelp =
      'An estimate change counts as significant from both amounts.';
  static const minutesUnit = 'minutes';
  static const percentUnit = '%';

  static String estimateLabel(TaskType type) =>
      '${TaskFormCopy.typeName(type)} estimate';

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

/// Settings > Planning defaults: the estimate each task type starts with, the
/// day the week starts on, and what counts as a significant estimate change.
/// iOS gets an inset grouped list, Android Material fields (BD6).
class PlanningDefaultsScreen extends ConsumerWidget {
  const PlanningDefaultsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(planningDefaultsProvider)
        .when(
          loading: () => const DetailScaffold(
            title: PlanningDefaultsCopy.title,
            body: DelayedProgress(),
          ),
          error: (error, _) => DetailScaffold(
            title: PlanningDefaultsCopy.title,
            body: ErrorState(error: error),
          ),
          data: (defaults) => _PlanningDefaultsBody(initial: defaults),
        );
  }
}

class _PlanningDefaultsBody extends ConsumerStatefulWidget {
  const _PlanningDefaultsBody({required this.initial});

  final PlanningDefaults initial;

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

  final _errors = <String, String>{};
  bool _saving = false;
  bool _saved = false;

  late final String _initialSnapshot = _snapshot();

  String _snapshot() => [
    for (final type in TaskType.values) _estimates[type]!.text.trim(),
    _diffPct.text.trim(),
    _diffMinutes.text.trim(),
    _weekStart,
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
      await ref.read(settingsRepositoryProvider).savePlanningDefaults(defaults);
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
    final cupertino = isCupertinoPlatform(Theme.of(context).platform);
    final estimateRows = [
      for (final type in TaskType.values)
        _NumberRow(
          label: PlanningDefaultsCopy.estimateLabel(type),
          unit: PlanningDefaultsCopy.minutesUnit,
          controller: _estimates[type]!,
          errorText: _errors[PlanningDefaults.estimateField(type)],
          onChanged: () => _edited(PlanningDefaults.estimateField(type)),
        ),
    ];
    final weekRow = _PickerRow(
      label: PlanningDefaultsCopy.weekStartLabel,
      value: PlanningDefaultsCopy.weekdayName(_weekStart),
      onTap: _pickWeekStart,
    );
    final changeRows = [
      _NumberRow(
        label: PlanningDefaultsCopy.diffPctLabel,
        unit: PlanningDefaultsCopy.percentUnit,
        controller: _diffPct,
        errorText: _errors[PlanningDefaults.significantDiffPctField],
        onChanged: () => _edited(PlanningDefaults.significantDiffPctField),
      ),
      _NumberRow(
        label: PlanningDefaultsCopy.diffMinutesLabel,
        unit: PlanningDefaultsCopy.minutesUnit,
        controller: _diffMinutes,
        errorText: _errors[PlanningDefaults.significantDiffMinutesField],
        onChanged: () => _edited(PlanningDefaults.significantDiffMinutesField),
      ),
    ];
    final sections = [
      _Group(header: PlanningDefaultsCopy.estimatesHeader, rows: estimateRows),
      _Group(header: PlanningDefaultsCopy.weekHeader, rows: [weekRow]),
      _Group(
        header: PlanningDefaultsCopy.changeHeader,
        footer: PlanningDefaultsCopy.diffHelp,
        rows: changeRows,
      ),
    ];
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
        body: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(
              top: cupertino ? 0 : Space.sm,
              bottom: Space.xxl,
            ),
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: Space.maxContentWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: sections,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A group of rows under a header: an inset grouped section on iOS, a titled
/// block of labelled fields on Android.
class _Group extends StatelessWidget {
  const _Group({required this.header, required this.rows, this.footer});

  final String header;
  final String? footer;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isCupertinoPlatform(theme.platform)) {
      final scheme = theme.colorScheme;
      return CupertinoListSection.insetGrouped(
        header: Text(header.toUpperCase()),
        footer: footer == null ? null : Text(footer!),
        backgroundColor: theme.scaffoldBackgroundColor,
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.all(Radius.circular(10)),
        ),
        separatorColor: scheme.outlineVariant,
        children: rows,
      );
    }
    final gutter = pageGutter(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, Space.lg, gutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              header,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          for (final row in rows) ...[const SizedBox(height: Space.md), row],
          if (footer != null) ...[
            const SizedBox(height: Space.sm),
            Text(footer!, style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// A whole-number setting: a labelled Material field on Android; on iOS a list
/// row with the value at the trailing edge, its error under the title.
class _NumberRow extends StatelessWidget {
  const _NumberRow({
    required this.label,
    required this.unit,
    required this.controller,
    required this.errorText,
    required this.onChanged,
  });

  final String label;
  final String unit;
  final TextEditingController controller;
  final String? errorText;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!isCupertinoPlatform(theme.platform)) {
      return AdaptiveTextField(
        label: '$label ($unit)',
        controller: controller,
        keyboardType: TextInputType.number,
        errorText: errorText,
        textInputAction: TextInputAction.next,
        onChanged: (_) => onChanged(),
      );
    }
    final scheme = theme.colorScheme;
    return CupertinoListTile.notched(
      // The unit is part of the title, so the field stays narrow and the title
      // wraps at large text sizes.
      title: Text('$label ($unit)', style: TextStyle(color: scheme.onSurface)),
      subtitle: errorText == null ? null : FieldError(message: errorText!),
      trailing: SizedBox(
        width: MediaQuery.textScalerOf(context).scale(64),
        child: Semantics(
          label: '$label ($unit)',
          textField: true,
          child: CupertinoTextField(
            controller: controller,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.end,
            textInputAction: TextInputAction.next,
            padding: const EdgeInsets.symmetric(
              horizontal: Space.sm,
              vertical: Space.sm,
            ),
            style: TextStyle(
              fontFamily: kIosSystemFontFamily,
              fontSize: 17,
              color: scheme.onSurface,
            ),
            decoration: BoxDecoration(
              border: Border.all(
                color: errorText == null
                    ? scheme.outlineVariant
                    : context.semantic.capacity,
              ),
              borderRadius: const BorderRadius.all(Radii.chip),
            ),
            onChanged: (_) => onChanged(),
          ),
        ),
      ),
    );
  }
}

/// A choice setting: a bordered picker field on Android; a list row with the
/// value and a chevron on iOS.
class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!isCupertinoPlatform(theme.platform)) {
      return PickerField(label: label, value: value, onTap: onTap);
    }
    final scheme = theme.colorScheme;
    return CupertinoListTile.notched(
      title: Text(label, style: TextStyle(color: scheme.onSurface)),
      additionalInfo: Text(
        value,
        style: TextStyle(color: scheme.onSurfaceVariant),
      ),
      trailing: const CupertinoListTileChevron(),
      onTap: onTap,
    );
  }
}
