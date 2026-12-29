import 'package:intl/intl.dart';

import '../config/app_limits.dart';
import 'civil_time.dart';

/// Display text for civil dates and durations (docs/UX_FLOWS.md copy).

/// "Fri 16 Oct".
String formatCivilDate(CivilDate date) =>
    DateFormat('EEE d MMM').format(DateTime(date.year, date.month, date.day));

/// [formatCivilDate], with the year when it is not [today]'s: "Fri 16 Oct 2025".
String formatPastCivilDate(CivilDate date, {required CivilDate today}) =>
    date.year == today.year
    ? formatCivilDate(date)
    : '${formatCivilDate(date)} ${date.year}';

/// "Due Fri 16 Oct, end of day" for a date-only deadline (23:59), otherwise
/// "Due Fri 16 Oct, 14:30" (UX_FLOWS §4).
String formatDue(CivilDateTime deadline) {
  final day = formatCivilDate(deadline.date);
  if (deadline.minuteOfDay == AppLimits.endOfDayMinute) {
    return 'Due $day, end of day';
  }
  final hh = deadline.hour.toString().padLeft(2, '0');
  final mm = deadline.minute.toString().padLeft(2, '0');
  return 'Due $day, $hh:$mm';
}

/// "45 m", "2 h", "1 h 30 m", "0 m".
String formatMinutes(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m m';
  if (m == 0) return '$h h';
  return '$h h $m m';
}

/// [text] with every [formatMinutes] duration written out for a screen reader,
/// "2 h 45 m" as "2 hours 45 minutes". Takes no-break spaces too. Give it the
/// app's own words, not a title someone typed.
String spokenDurations(String text) => text
    .replaceAllMapped(RegExp(r'(\d+)[ \u00a0]([hm])(?![A-Za-z0-9])'), (m) {
      final unit = m[2] == 'h' ? 'hour' : 'minute';
      return '${m[1]} $unit${m[1] == '1' ? '' : 's'}';
    })
    .replaceAll('\u00a0', ' ');

/// "18:00" for a minute of the day; 1440 (the end of a window that runs to
/// midnight) reads "24:00". The app shows 24-hour times everywhere.
String formatMinuteOfDay(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:'
    '${(minute % 60).toString().padLeft(2, '0')}';

/// Word joiner: no line break beside it, nothing drawn or spoken.
const _joiner = '\u2060';

/// "18:00–21:00" (an en dash), held on one line.
String formatMinuteRange(int start, int end) =>
    '${formatMinuteOfDay(start)}$_joiner–$_joiner${formatMinuteOfDay(end)}';

/// [text] without the joiners of [formatMinuteRange], for a spoken label.
String spokenText(String text) => text.replaceAll(_joiner, '');

/// [text] with a [formatMinuteRange] read as "18:00 to 19:00".
String spokenRange(String text) => text.replaceAll('$_joiner–$_joiner', ' to ');

/// A running time as a clock: "4:07", "12:34", "1:02:03" (seconds, never
/// negative). Shown with tabular figures.
String formatClock(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final ss = (s % 60).toString().padLeft(2, '0');
  return h == 0 ? '$m:$ss' : '$h:${m.toString().padLeft(2, '0')}:$ss';
}
