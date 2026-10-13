import 'package:flutter/material.dart';

import '../../../../app/theme/tokens.dart';
import '../../../../core/config/app_limits.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/time/civil_time.dart';
import '../../../../core/widgets/form_widgets.dart';

/// Copy of the deadline fields (UX_FLOWS §4).
abstract final class DeadlineCopy {
  static const dateLabel = 'Deadline';
  static const datePlaceholder = 'Choose a date';
  static const timeLabel = 'Time (optional)';
  static const endOfDay = 'End of day';
  static const clearTime = 'Clear time';
  static const dateRequired = 'Choose a deadline.';

  /// "09:00" for [minuteOfDay].
  static String clock(int minuteOfDay) =>
      '${(minuteOfDay ~/ 60).toString().padLeft(2, '0')}:'
      '${(minuteOfDay % 60).toString().padLeft(2, '0')}';
}

/// Deadline date and optional time of day, shared by quick add and the task
/// form. A date alone means the end of the day (23:59), shown as "Due Fri 16
/// Oct, end of day".
class DeadlineFields extends StatelessWidget {
  const DeadlineFields({
    super.key,
    required this.date,
    required this.minuteOfDay,
    required this.onPickDate,
    required this.onPickTime,
    required this.onClearTime,
    this.dateError,
  });

  final CivilDate? date;

  /// Chosen time of day, or null for a date-only deadline.
  final int? minuteOfDay;
  final VoidCallback onPickDate;
  final VoidCallback onPickTime;
  final VoidCallback onClearTime;
  final String? dateError;

  @override
  Widget build(BuildContext context) {
    final chosen = date;
    final due = chosen == null
        ? null
        : formatDue(
            CivilDateTime(chosen, minuteOfDay ?? AppLimits.endOfDayMinute),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PickerField(
          label: DeadlineCopy.dateLabel,
          value: due,
          placeholder: DeadlineCopy.datePlaceholder,
          errorText: dateError,
          onTap: onPickDate,
        ),
        const SizedBox(height: Space.lg),
        PickerField(
          label: DeadlineCopy.timeLabel,
          value: minuteOfDay == null
              ? DeadlineCopy.endOfDay
              : DeadlineCopy.clock(minuteOfDay!),
          onTap: onPickTime,
        ),
        if (minuteOfDay != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: onClearTime,
              child: const Text(DeadlineCopy.clearTime),
            ),
          ),
      ],
    );
  }
}
