import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/config/app_limits.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/time/civil_time.dart';
import '../../../../core/widgets/form_widgets.dart';
import '../../../../core/widgets/grouped_list.dart';
import '../../../../core/widgets/text_widths.dart';

/// Copy of the deadline fields (UX_FLOWS §4).
abstract final class DeadlineCopy {
  static const dateLabel = 'Deadline';
  static const datePlaceholder = 'Choose a date';

  /// The time field of quick add, where the time is a rare extra.
  static const timeLabel = 'Time (optional)';

  /// The time row of the full form, shown while "End of day" is off.
  static const timeRowLabel = 'Time';

  /// A date alone means the end of the day (23:59): the switch of the full
  /// form and the value of quick add's time field.
  static const endOfDay = 'End of day';
  static const clearTime = 'Clear time';
  static const dateRequired = 'Choose a deadline.';
  static const today = 'Today';
  static const tomorrow = 'Tomorrow';

  /// The time a deadline gets when "End of day" is switched off.
  static const defaultMinute = 9 * 60;

  /// "09:00" for [minuteOfDay].
  static String clock(int minuteOfDay) =>
      '${(minuteOfDay ~/ 60).toString().padLeft(2, '0')}:'
      '${(minuteOfDay % 60).toString().padLeft(2, '0')}';
}

/// How far back a new deadline may be picked: a year. A deadline already in
/// the past can still be recorded (a late assignment), but the picker does not
/// open on the year 2000. Editing a task whose deadline is older keeps that
/// date pickable. Kept here, with the picker that uses it, rather than in
/// `AppLimits` (it is a picker window, not a stored range).
abstract final class DeadlineRange {
  static const lookbackDays = 365;

  /// The first date the picker offers: a year before [today], or [existing]
  /// when that is earlier.
  static CivilDate first(CivilDate today, {CivilDate? existing}) {
    final floor = today.addDays(-lookbackDays);
    return existing != null && existing.compareTo(floor) < 0 ? existing : floor;
  }
}

/// Which deadline controls to show.
enum DeadlineLayout {
  /// The full form: the date, an "End of day" switch and, while it is off, a
  /// time row.
  form,

  /// Quick add: the date and an optional time side by side on Android, two
  /// rows on iOS, "Clear time" once a time is set, and Today / Tomorrow chips
  /// when [DeadlineFields.today] is given.
  compact,
}

/// Deadline date and optional time of day, shared by quick add and the task
/// form. A date alone means the end of the day (23:59), shown as "Due Fri 16
/// Oct, end of day". Builds its own [FormSection].
class DeadlineFields extends StatelessWidget {
  const DeadlineFields({
    super.key,
    required this.date,
    required this.minuteOfDay,
    required this.onPickDate,
    required this.onPickTime,
    required this.onEndOfDayChanged,
    this.layout = DeadlineLayout.form,
    this.dateError,
    this.today,
    this.onChooseDate,
  });

  final CivilDate? date;

  /// Chosen time of day, or null for a date-only deadline.
  final int? minuteOfDay;
  final VoidCallback onPickDate;
  final VoidCallback onPickTime;

  /// The student switched "End of day" on (true: the time is cleared) or off
  /// (false: the time becomes [DeadlineCopy.defaultMinute]).
  final ValueChanged<bool> onEndOfDayChanged;
  final DeadlineLayout layout;
  final String? dateError;

  /// The student's date today; with [onChooseDate] it adds the Today and
  /// Tomorrow chips above the deadline.
  final CivilDate? today;
  final ValueChanged<CivilDate>? onChooseDate;

  bool get _chips => today != null && onChooseDate != null;

  @override
  Widget build(BuildContext context) {
    final chosen = date;
    var due = chosen == null
        ? null
        : formatDue(
            CivilDateTime(chosen, minuteOfDay ?? AppLimits.endOfDayMinute),
          );
    // The full form's switch and time row say the rest.
    if (chosen != null && layout == DeadlineLayout.form) {
      due = formatCivilDate(chosen);
      if (minuteOfDay case final at?) due = '$due, ${DeadlineCopy.clock(at)}';
    }
    final dateField = PickerField(
      label: DeadlineCopy.dateLabel,
      value: due,
      placeholder: DeadlineCopy.datePlaceholder,
      errorText: dateError,
      onTap: onPickDate,
    );
    final isEndOfDay = minuteOfDay == null;
    final chips = _chips
        ? [DateChips(today: today!, selected: date, onChoose: onChooseDate!)]
        : const <Widget>[];

    if (layout == DeadlineLayout.form) {
      return FormSection(
        children: [
          dateField,
          SwitchRow(
            label: DeadlineCopy.endOfDay,
            value: isEndOfDay,
            onChanged: onEndOfDayChanged,
          ),
          if (!isEndOfDay)
            PickerField(
              label: DeadlineCopy.timeRowLabel,
              value: DeadlineCopy.clock(minuteOfDay!),
              onTap: onPickTime,
            ),
        ],
      );
    }

    final timeField = PickerField(
      label: DeadlineCopy.timeLabel,
      value: isEndOfDay
          ? DeadlineCopy.endOfDay
          : DeadlineCopy.clock(minuteOfDay!),
      onTap: onPickTime,
    );
    final clear = isEndOfDay
        ? null
        : InlineActionButton(
            label: DeadlineCopy.clearTime,
            icon: Icons.close,
            iosIcon: CupertinoIcons.xmark_circle,
            onPressed: () => onEndOfDayChanged(true),
          );
    if (isCupertinoPlatform(Theme.of(context).platform)) {
      return FormSection(children: [...chips, dateField, timeField, ?clear]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final chip in chips) ...[chip, const SizedBox(height: Space.sm)],
        _DateAndTime(date: dateField, time: timeField),
        ?clear,
      ],
    );
  }
}

/// The date and the time on one row (Android quick add). At large text sizes,
/// or when the window is narrow, they stack so neither truncates.
class _DateAndTime extends StatelessWidget {
  const _DateAndTime({required this.date, required this.time});

  final Widget date;
  final Widget time;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (scale > 1.15 || constraints.maxWidth < 360) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              date,
              const SizedBox(height: Space.lg),
              time,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: date),
            const SizedBox(width: Space.md),
            Expanded(flex: 2, child: time),
          ],
        );
      },
    );
  }
}

/// "Today" and "Tomorrow" shortcuts above the deadline: Material choice chips
/// on Android, tinted buttons in a grouped row on iOS. The one matching the
/// chosen date shows as selected.
class DateChips extends StatelessWidget {
  const DateChips({
    super.key,
    required this.today,
    required this.selected,
    required this.onChoose,
  });

  final CivilDate today;
  final CivilDate? selected;
  final ValueChanged<CivilDate> onChoose;

  @override
  Widget build(BuildContext context) {
    final options = [
      (DeadlineCopy.today, today),
      (DeadlineCopy.tomorrow, today.addDays(1)),
    ];
    if (isCupertinoPlatform(Theme.of(context).platform)) {
      // What a CupertinoButton draws a label in.
      final drawn = CupertinoTheme.of(context).textTheme.actionTextStyle
          .merge(_iosChipStyle(context));
      return GroupedRow.content(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final half = (constraints.maxWidth - Space.sm) / 2;
            final stacked = options.any(
              (o) => textWidths(context, o.$1, drawn).word > half,
            );
            // One under the other rather than split a word; only the widths
            // change, so a focused button keeps its focus.
            return Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final (label, day) in options)
                  SizedBox(
                    width: stacked ? constraints.maxWidth : half,
                    child: Semantics(
                      button: true,
                      selected: selected == day,
                      excludeSemantics: true,
                      label: label,
                      onTap: () => onChoose(day),
                      child: selected == day
                          ? CupertinoButton.filled(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size.fromHeight(
                                Space.iosMinTarget,
                              ),
                              onPressed: () => onChoose(day),
                              child: Text(label, style: _iosChipStyle(context)),
                            )
                          : CupertinoButton.tinted(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size.fromHeight(
                                Space.iosMinTarget,
                              ),
                              onPressed: () => onChoose(day),
                              child: Text(label, style: _iosChipStyle(context)),
                            ),
                    ),
                  ),
              ],
            );
          },
        ),
      );
    }
    return Wrap(
      spacing: Space.sm,
      runSpacing: Space.sm,
      children: [
        for (final (label, day) in options)
          ChoiceChip(
            label: Text(label),
            selected: selected == day,
            onSelected: (_) => onChoose(day),
          ),
      ],
    );
  }

  /// The iOS body face and size; the button supplies the color.
  TextStyle _iosChipStyle(BuildContext context) {
    final body = context.appText.iosBody;
    return TextStyle(fontFamily: body.fontFamily, fontSize: body.fontSize);
  }
}
