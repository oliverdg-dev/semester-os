/// Calendar dates and minutes of the day with no time zone. The engine reasons
/// in these and converts to instants through a `ZoneConverter`
/// (SCHEDULING_ALGORITHM §8). Pure Dart; never reads the host zone.
library;

/// Minutes in a day, and the exclusive upper bound of a window end.
const int minutesPerDay = 24 * 60;

/// A calendar date with no time zone ("20 October").
final class CivilDate implements Comparable<CivilDate> {
  CivilDate(this.year, this.month, this.day) {
    if (year < 1 || year > 9999) {
      throw ArgumentError.value(year, 'year', 'must be 1..9999');
    }
    if (month < 1 || month > 12) {
      throw ArgumentError.value(month, 'month', 'must be 1..12');
    }
    if (day < 1 || day > daysInMonth(year, month)) {
      throw ArgumentError.value(day, 'day', 'not a day of the month');
    }
  }

  /// The wall-clock date of [dateTime]'s own fields (no conversion).
  factory CivilDate.fromDateTime(DateTime dateTime) =>
      CivilDate(dateTime.year, dateTime.month, dateTime.day);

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

  /// ISO weekday: 1 = Monday ... 7 = Sunday.
  int get weekday => DateTime.utc(year, month, day).weekday;

  /// The date [days] later (negative for earlier). Calendar arithmetic, so
  /// daylight saving never shifts it.
  CivilDate addDays(int days) =>
      CivilDate.fromDateTime(DateTime.utc(year, month, day + days));

  /// Whole civil days from [other] to this date (positive when this is later).
  int daysSince(CivilDate other) => DateTime.utc(
    year,
    month,
    day,
  ).difference(DateTime.utc(other.year, other.month, other.day)).inDays;

  @override
  int compareTo(CivilDate other) {
    final byYear = year.compareTo(other.year);
    if (byYear != 0) return byYear;
    final byMonth = month.compareTo(other.month);
    return byMonth != 0 ? byMonth : day.compareTo(other.day);
  }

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

  /// `2026-10-20`.
  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';
}

/// A calendar date plus a minute of the day (0..1439), no time zone.
final class CivilDateTime implements Comparable<CivilDateTime> {
  CivilDateTime(this.date, this.minuteOfDay) {
    if (minuteOfDay < 0 || minuteOfDay >= minutesPerDay) {
      throw ArgumentError.value(minuteOfDay, 'minuteOfDay', 'must be 0..1439');
    }
  }

  /// A date-only deadline: 23:59 on [date].
  CivilDateTime.endOfDay(this.date) : minuteOfDay = minutesPerDay - 1;

  final CivilDate date;
  final int minuteOfDay;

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

  /// `2026-10-20T23:59`.
  @override
  String toString() =>
      '${date}T${(minuteOfDay ~/ 60).toString().padLeft(2, '0')}:'
      '${(minuteOfDay % 60).toString().padLeft(2, '0')}';
}
