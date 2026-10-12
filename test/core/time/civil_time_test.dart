import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/time/civil_time.dart';

void main() {
  group('CivilDate', () {
    test('round-trips ISO text', () {
      final date = CivilDate.parse('2026-10-20');
      expect((date.year, date.month, date.day), (2026, 10, 20));
      expect(date.toIso(), '2026-10-20');
      expect(CivilDate(5, 1, 2).toIso(), '0005-01-02');
    });

    test('accepts Feb 29 only in leap years', () {
      expect(CivilDate.parse('2028-02-29').day, 29);
      expect(CivilDate.parse('2000-02-29').day, 29, reason: '400-year rule');
      for (final bad in ['2026-02-29', '1900-02-29', '2100-02-29']) {
        expect(() => CivilDate.parse(bad), throwsFormatException, reason: bad);
      }
    });

    test('rejects impossible dates and wrong shapes', () {
      for (final bad in [
        '2026-02-30',
        '2026-04-31',
        '2026-13-01',
        '2026-00-10',
        '2026-01-00',
        '2026-1-5',
        '26-01-05',
        ' 2026-01-05',
        '2026-01-05 ',
        '2026-01-05\n',
        '2026-01-05T00:00',
        '2026/01/05',
        '0000-01-01',
        '',
        'tomorrow',
      ]) {
        expect(CivilDate.tryParse(bad), isNull, reason: '"$bad"');
        expect(() => CivilDate.parse(bad), throwsFormatException);
      }
    });

    test('the constructor validates too', () {
      expect(() => CivilDate(2026, 2, 30), throwsArgumentError);
      expect(() => CivilDate(2026, 0, 1), throwsArgumentError);
      expect(() => CivilDate(10000, 1, 1), throwsArgumentError);
    });

    test('addDays crosses month, year and leap-day boundaries', () {
      expect(CivilDate(2026, 12, 31).addDays(1), CivilDate(2027, 1, 1));
      expect(CivilDate(2027, 1, 1).addDays(-1), CivilDate(2026, 12, 31));
      expect(CivilDate(2028, 2, 28).addDays(1), CivilDate(2028, 2, 29));
      expect(CivilDate(2028, 2, 29).addDays(1), CivilDate(2028, 3, 1));
      expect(CivilDate(2027, 2, 28).addDays(1), CivilDate(2027, 3, 1));
      expect(CivilDate(2026, 1, 31).addDays(30), CivilDate(2026, 3, 2));
      expect(CivilDate(2026, 10, 12).addDays(0), CivilDate(2026, 10, 12));
    });

    test('addDays is calendar arithmetic across a DST date', () {
      // 2026-03-08 is a 23-hour day in New York; the next date is still +1.
      expect(CivilDate(2026, 3, 8).addDays(1), CivilDate(2026, 3, 9));
      expect(CivilDate(2026, 11, 1).addDays(1), CivilDate(2026, 11, 2));
    });

    test('weekday is ISO: Monday 1 to Sunday 7', () {
      expect(CivilDate(2026, 10, 12).weekday, DateTime.monday);
      expect(CivilDate(2026, 10, 18).weekday, DateTime.sunday);
      expect(CivilDate(2028, 2, 29).weekday, DateTime.tuesday);
    });

    test('orders chronologically and compares by value', () {
      final a = CivilDate(2026, 10, 20);
      final b = CivilDate(2026, 10, 21);
      final c = CivilDate(2027, 1, 1);
      expect(a.compareTo(b), lessThan(0));
      expect(c.isAfter(b), isTrue);
      expect(a.isBefore(c), isTrue);
      expect(a, CivilDate.parse('2026-10-20'));
      expect({a, CivilDate.parse('2026-10-20')}, hasLength(1));
      expect([c, a, b]..sort(), [a, b, c]);
    });

    test('fromDateTime uses the wall-clock fields without converting', () {
      expect(
        CivilDate.fromDateTime(DateTime(2026, 12, 31, 23, 59)),
        CivilDate(2026, 12, 31),
      );
      expect(
        CivilDate.fromDateTime(DateTime.utc(2027, 1, 1, 0, 1)),
        CivilDate(2027, 1, 1),
      );
    });
  });

  group('CivilDateTime', () {
    final date = CivilDate(2026, 10, 20);

    test('minute of day accepts exactly 0 and 1439', () {
      expect(CivilDateTime(date, 0).minuteOfDay, 0);
      expect(CivilDateTime(date, 1439).minuteOfDay, 1439);
      expect(() => CivilDateTime(date, -1), throwsArgumentError);
      expect(() => CivilDateTime(date, 1440), throwsArgumentError);
    });

    test('a date-only deadline is 23:59', () {
      final deadline = CivilDateTime.endOfDay(date);
      expect(deadline.minuteOfDay, 1439);
      expect(deadline.minuteOfDay, AppLimits.endOfDayMinute);
      expect((deadline.hour, deadline.minute), (23, 59));
      expect(deadline.toString(), '2026-10-20T23:59');
    });

    test('splits minutes into hour and minute', () {
      expect(CivilDateTime(date, 0).toString(), '2026-10-20T00:00');
      expect(
        (CivilDateTime(date, 61).hour, CivilDateTime(date, 61).minute),
        (1, 1),
      );
      expect(CivilDateTime(date, 605).toString(), '2026-10-20T10:05');
    });

    test('orders by date then minute and compares by value', () {
      final late = CivilDateTime(date, 1439);
      final early = CivilDateTime(date, 0);
      final nextDay = CivilDateTime(date.addDays(1), 0);
      expect(early.compareTo(late), lessThan(0));
      expect(late.compareTo(nextDay), lessThan(0));
      expect(late, CivilDateTime.endOfDay(date));
      expect(late.hashCode, CivilDateTime.endOfDay(date).hashCode);
      expect(early == late, isFalse);
    });
  });
}
