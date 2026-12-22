import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../core/widgets/grouped_list.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../planner/application/plan_providers.dart';
import '../../settings/application/settings_providers.dart';
import '../../settings/domain/planning_defaults.dart';
import '../domain/availability.dart';
import 'busy_time_form_screen.dart';
import 'study_time_form_screen.dart';
import 'study_times_copy.dart';

/// Settings > Study times (UX_FLOWS §5): a pushed screen around
/// [StudyTimesEditor].
class StudyTimesScreen extends StatelessWidget {
  const StudyTimesScreen({super.key});

  @override
  Widget build(BuildContext context) => const DetailScaffold(
    title: StudyTimesCopy.title,
    body: StudyTimesEditor(),
  );
}

/// The study-times editor: seven day rows with their time ranges, "Copy to
/// weekdays" and the one-off busy times. It scrolls by itself and owns no
/// navigation bar, so onboarding can show the same editor in its own page.
class StudyTimesEditor extends ConsumerWidget {
  const StudyTimesEditor({super.key, this.goToToday = true});

  /// Whether a failed load offers "Go to Today" (not while onboarding).
  final bool goToToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final windows = ref.watch(studyWindowsProvider);
    final busy = ref.watch(busyTimesProvider);
    final defaults = ref.watch(planningDefaultsProvider);
    for (final v in <AsyncValue<Object?>>[windows, busy]) {
      if (v.hasError && !v.hasValue) {
        return ErrorState(
          error: v.error!,
          goToToday: goToToday,
          onRetry: () {
            ref.invalidate(studyWindowsProvider);
            ref.invalidate(busyTimesProvider);
          },
        );
      }
    }
    if (!(windows.hasValue && busy.hasValue)) return const DelayedProgress();

    final all = windows.requireValue;
    final weekStart =
        defaults.value?.weekStartDay ?? PlanningDefaults.standard.weekStartDay;
    // The student's week: it starts on the day set in Planning defaults.
    final days = [for (var i = 0; i < 7; i++) (weekStart - 1 + i) % 7 + 1];
    final zone = ref.watch(zoneConverterProvider);
    final today = zone
        .fromInstant(ref.watch(clockProvider).now().millisecondsSinceEpoch)
        .date;

    return FormPage(
      children: [
        FormSection(
          header: StudyTimesCopy.weeklyHeader,
          footer: StudyTimesCopy.weeklyFooter,
          children: [
            for (final day in days)
              FormBlock(
                child: _DayRow(
                  day: day,
                  windows: [
                    for (final w in all)
                      if (w.dayOfWeek == day) w,
                  ],
                  onAdd: () => _openStudyForm(context, ref, day: day),
                  onEdit: (w) =>
                      _openStudyForm(context, ref, day: day, window: w),
                ),
              ),
          ],
        ),
        FormSection(
          footer: StudyTimesCopy.copyFooter,
          children: [
            InlineActionButton(
              label: StudyTimesCopy.copy,
              icon: Icons.copy_all_outlined,
              iosIcon: CupertinoIcons.doc_on_doc,
              onPressed: () => _copyToWeekdays(context, ref, all, days),
            ),
          ],
        ),
        FormSection(
          header: StudyTimesCopy.busyHeader,
          footer: StudyTimesCopy.busyFooter,
          children: [
            for (final b in busy.requireValue)
              _BusyRow(
                busy: b,
                today: today,
                onTap: () => _openBusyForm(context, ref, today, busy: b),
              ),
            InlineActionButton(
              label: StudyTimesCopy.addBusy,
              icon: Icons.add,
              iosIcon: CupertinoIcons.add,
              onPressed: () => _openBusyForm(context, ref, today),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _openStudyForm(
    BuildContext context,
    WidgetRef ref, {
    required int day,
    StudyWindow? window,
  }) async {
    final outcome = await Navigator.of(context).push<FormOutcome>(
      MaterialPageRoute(
        builder: (_) => StudyTimeFormScreen(day: day, window: window),
      ),
    );
    if (outcome != null && context.mounted) outcome.show(context, ref);
  }

  Future<void> _openBusyForm(
    BuildContext context,
    WidgetRef ref,
    CivilDate today, {
    BusyTime? busy,
  }) async {
    final outcome = await Navigator.of(context).push<FormOutcome>(
      MaterialPageRoute(
        builder: (_) => BusyTimeFormScreen(busy: busy, today: today),
      ),
    );
    if (outcome != null && context.mounted) outcome.show(context, ref);
  }

  /// Copies one day onto Monday to Friday. Times already on those days are
  /// never replaced without asking, and the copy is one transaction with Undo.
  Future<void> _copyToWeekdays(
    BuildContext context,
    WidgetRef ref,
    List<StudyWindow> all,
    List<int> weekOrder,
  ) async {
    List<StudyWindow> of(int d) => [
      for (final w in all)
        if (w.dayOfWeek == d) w,
    ];
    // Only a day that has times can be copied: those are the choices.
    final sources = [
      for (final d in weekOrder)
        if (of(d).isNotEmpty) d,
    ];
    if (sources.isEmpty) {
      await showNoticeDialog(context, message: StudyTimesCopy.nothingToCopy);
      return;
    }
    final from = await showOptionPicker<int>(
      context,
      title: StudyTimesCopy.copyFrom,
      options: [
        for (final d in sources)
          AdaptiveAction(label: StudyTimesCopy.dayName(d), value: d),
      ],
    );
    if (from == null || !context.mounted) return;
    final source = of(from);
    final targets = [
      for (var d = DateTime.monday; d <= DateTime.friday; d++)
        if (d != from) d,
    ];
    final replaced = [
      for (final d in targets)
        if (of(d).isNotEmpty && !sameDayTimes(of(d), source)) d,
    ];
    if (replaced.isNotEmpty) {
      final ok = await showConfirmDialog(
        context,
        title: StudyTimesCopy.replaceTitle,
        message: StudyTimesCopy.replaceMessage(replaced, from),
        confirmLabel: StudyTimesCopy.replace,
        destructive: false,
      );
      if (!ok || !context.mounted) return;
    }
    try {
      final token = await ref
          .read(availabilityRepositoryProvider)
          .copyDay(from: from, to: targets);
      if (!context.mounted) return;
      if (token == null) {
        showConfirmationSnackBar(context, StudyTimesCopy.alreadyMatch(from));
      } else {
        showUndoSnackBar(
          context,
          ref,
          message: StudyTimesCopy.copied(from),
          token: token,
        );
      }
    } on Object catch (error, stack) {
      if (context.mounted) reportFailure(context, ref, error, stack);
    }
  }
}

/// One day: its name, a chip per time range and "Add".
class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.day,
    required this.windows,
    required this.onAdd,
    required this.onEdit,
  });

  final int day;
  final List<StudyWindow> windows;
  final VoidCallback onAdd;
  final ValueChanged<StudyWindow> onEdit;

  @override
  Widget build(BuildContext context) {
    final ios = isCupertinoPlatform(Theme.of(context).platform);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: ios ? 0 : Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              StudyTimesCopy.dayName(day),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          const SizedBox(height: Space.xs),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final w in windows)
                _Chip(
                  label: formatMinuteRange(w.startMinute, w.endMinute),
                  semanticLabel: StudyTimesCopy.chipLabel(w),
                  onTap: () => onEdit(w),
                ),
              _Chip(
                label: StudyTimesCopy.add,
                semanticLabel: StudyTimesCopy.addLabel(day),
                icon: ios ? CupertinoIcons.add : Icons.add,
                onTap: onAdd,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A time range or "Add" as a pill: a tinted Cupertino button on iOS, a
/// Material action chip on Android, each at least 44 pt / 48 dp tall.
class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.icon,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ios = isCupertinoPlatform(Theme.of(context).platform);
    final Widget chip;
    if (ios) {
      final body = context.appText.iosBody;
      chip = CupertinoButton.tinted(
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
        minimumSize: const Size(Space.iosMinTarget, Space.iosMinTarget),
        onPressed: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: Space.xs),
            ],
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: body.fontFamily,
                  fontSize: body.fontSize,
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      chip = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        // widthFactor: a bare Center would fill the Wrap's whole line.
        child: Center(
          widthFactor: 1,
          child: ActionChip(
            avatar: icon == null ? null : Icon(icon, size: 18),
            label: Text(label, style: context.appText.numeric),
            onPressed: onTap,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: chip,
    );
  }
}

/// One busy time: its date, range and note. The whole row opens the editor.
class _BusyRow extends StatelessWidget {
  const _BusyRow({
    required this.busy,
    required this.today,
    required this.onTap,
  });

  final BusyTime busy;
  final CivilDate today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final date = StudyTimesCopy.busyDate(busy.date, today);
    final range = formatMinuteRange(busy.startMinute, busy.endMinute);
    final note = busy.note;
    final spoken = [date, spokenText(range), ?note, 'edit'].join(', ');
    if (isCupertinoPlatform(Theme.of(context).platform)) {
      return GroupedRow(
        title: date,
        subtitle: note,
        value: range,
        chevron: true,
        onTap: onTap,
        semanticLabel: spoken,
      );
    }
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(date, style: theme.textTheme.bodyLarge),
                    ),
                    const SizedBox(width: Space.md),
                    Text(range, style: context.appText.numeric),
                  ],
                ),
                if (note != null)
                  Text(
                    note,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
