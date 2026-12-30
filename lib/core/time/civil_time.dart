import '../config/app_limits.dart';

/// A calendar date with no time zone: what a student means by "due 20
/// October". Stored as ISO text (`2026-10-20`) so it keeps its meaning when the
/// phone changes time zone (ARCHITECTURE §5, §6). Pure Dart.
final class CivilDate implements Comparable<CivilDate> {
  CivilDate(this.year, this.month, this.day) {
    if (year < 1 || year > 9999) {
      throw ArgumentError.value(year, 'year', 'must be 1..9999');
    }
    if (month < 1 || month > 12) {
      throw ArgumentError.value(month, 'month', 'must be 1..12');
    }
    if (day < 1 || day > daysInMonth(year, month)) {
      throw ArgumentError.value(day, 'day', 'not a day of $year-$month');
    }
  }

  /// Parses strict ISO `YYYY-MM-DD`. Rejects other shapes and impossible dates
  /// such as `2026-02-30` (the database CHECK `date(x) IS x` agrees).
  factory CivilDate.parse(String iso) =>
      tryParse(iso) ??
      (throw FormatException('Not an ISO calendar date (YYYY-MM-DD)', iso));

  static CivilDate? tryParse(String iso) {
    final m = _isoPattern.firstMatch(iso);
    if (m == null) return null;
    final year = int.parse(m[1]!);
    final month = int.parse(m[2]!);
    final day = int.parse(m[3]!);
    if (year < 1 ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > daysInMonth(year, month)) {
      return null;
    }
    return CivilDate(year, month, day);
  }

  /// The wall-clock date of [dateTime] (its own fields, no conversion).
  factory CivilDate.fromDateTime(DateTime dateTime) =>
      CivilDate(dateTime.year, dateTime.month, dateTime.day);

  static final _isoPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  final int year;
  final int month;
  final int day;

  static bool isLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

  static int daysInMonth(int year, int month) => switch (month) {
    2 => isLeapYear(year) ? 29 : 28,
    4 || 6 || 9 || 11 => 30,
    _ => 31,
  };

  /// `YYYY-MM-DD`, the stored form.
  String toIso() =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  /// ISO weekday: 1 = Monday ... 7 = Sunday (same as `availability.dayOfWeek`).
  int get weekday => DateTime.utc(year, month, day).weekday;

  /// The date [days] later (negative for earlier). Calendar arithmetic, so
  /// daylight saving never shifts it.
  CivilDate addDays(int days) =>
      CivilDate.fromDateTime(DateTime.utc(year, month, day + days));

  @override
  int compareTo(CivilDate other) => toIso().compareTo(other.toIso());

  bool isBefore(CivilDate other) => compareTo(other) < 0;
  bool isAfter(CivilDate other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is CivilDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => toIso();
}

/// A calendar date plus a minute of the day (0..1439) with no time zone:
/// "20 October, 23:59". Deadlines, study times and busy times are stored this
/// way; [ZoneConverter] turns one into an instant when something needs a real
/// moment.
final class CivilDateTime implements Comparable<CivilDateTime> {
  CivilDateTime(this.date, this.minuteOfDay) {
    if (minuteOfDay < 0 || minuteOfDay > AppLimits.lastMinuteOfDay) {
      throw ArgumentError.value(
        minuteOfDay,
        'minuteOfDay',
        'must be 0..${AppLimits.lastMinuteOfDay}',
      );
    }
  }

  /// A date-only deadline: 23:59 on [date] (ARCHITECTURE §5).
  CivilDateTime.endOfDay(this.date) : minuteOfDay = AppLimits.endOfDayMinute;

  final CivilDate date;

  /// Minutes since local midnight, 0..1439.
  final int minuteOfDay;

  int get hour => minuteOfDay ~/ 60;
  int get minute => minuteOfDay % 60;

  @override
  int compareTo(CivilDateTime other) {
    final byDate = date.compareTo(other.date);
    return byDate != 0 ? byDate : minuteOfDay.compareTo(other.minuteOfDay);
  }

  @override
  bool operator ==(Object other) =>
      other is CivilDateTime &&
      other.date == date &&
      other.minuteOfDay == minuteOfDay;

  @override
  int get hashCode => Object.hash(date, minuteOfDay);

  /// `2026-10-20T23:59` (no zone designator, on purpose).
  @override
  String toString() =>
      '${date.toIso()}T${hour.toString().padLeft(2, '0')}:'
      '${minute.toString().padLeft(2, '0')}';
}
