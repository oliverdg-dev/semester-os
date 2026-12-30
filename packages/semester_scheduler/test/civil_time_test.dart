import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';

void main() {
  group('CivilDate', () {
    test('rejects impossible dates', () {
      expect(() => CivilDate(2026, 2, 29), throwsArgumentError);
      expect(() => CivilDate(2026, 13, 1), throwsArgumentError);
      expect(() => CivilDate(2026, 4, 31), throwsArgumentError);
      expect(() => CivilDate(0, 1, 1), throwsArgumentError);
    });

    test('accepts 29 February only in leap years', () {
      expect(CivilDate(2028, 2, 29).day, 29);
      expect(() => CivilDate(2100, 2, 29), throwsArgumentError);
      expect(CivilDate(2000, 2, 29).day, 29);
    });

    test('addDays crosses month, year and leap boundaries', () {
      expect(CivilDate(2026, 12, 31).addDays(1), CivilDate(2027, 1, 1));
      expect(CivilDate(2028, 2, 28).addDays(1), CivilDate(2028, 2, 29));
      expect(CivilDate(2026, 3, 1).addDays(-1), CivilDate(2026, 2, 28));
      expect(CivilDate(2026, 10, 13).addDays(55), CivilDate(2026, 12, 7));
    });

    test('daysSince counts calendar days across a DST month', () {
      expect(CivilDate(2026, 3, 9).daysSince(CivilDate(2026, 3, 8)), 1);
      expect(CivilDate(2026, 3, 8).daysSince(CivilDate(2026, 3, 9)), -1);
      expect(CivilDate(2026, 11, 2).daysSince(CivilDate(2026, 11, 1)), 1);
      expect(CivilDate(2026, 10, 13).daysSince(CivilDate(2026, 10, 13)), 0);
    });

    test('weekday is ISO (Monday 1, Sunday 7)', () {
      expect(CivilDate(2026, 10, 12).weekday, DateTime.monday);
      expect(CivilDate(2026, 10, 18).weekday, DateTime.sunday);
    });

    test('orders and prints as ISO text', () {
      expect(CivilDate(2026, 1, 2).isBefore(CivilDate(2026, 1, 3)), isTrue);
      expect(CivilDate(2027, 1, 1).isAfter(CivilDate(2026, 12, 31)), isTrue);
      expect(CivilDate(2026, 1, 2).toString(), '2026-01-02');
      expect(CivilDate(2026, 1, 2), CivilDate(2026, 1, 2));
      expect(CivilDate(2026, 1, 2).hashCode, CivilDate(2026, 1, 2).hashCode);
    });
  });

  group('CivilDateTime', () {
    test('minute of day is 0..1439', () {
      final d = CivilDate(2026, 10, 13);
      expect(CivilDateTime(d, 0).minuteOfDay, 0);
      expect(CivilDateTime(d, 1439).minuteOfDay, 1439);
      expect(() => CivilDateTime(d, 1440), throwsArgumentError);
      expect(() => CivilDateTime(d, -1), throwsArgumentError);
    });

    test('a date-only deadline is 23:59', () {
      final d = CivilDate(2026, 10, 13);
      expect(CivilDateTime.endOfDay(d), CivilDateTime(d, 1439));
      expect(CivilDateTime.endOfDay(d).toString(), '2026-10-13T23:59');
    });

    test('orders by date then minute', () {
      final a = CivilDateTime(CivilDate(2026, 1, 1), 600);
      final b = CivilDateTime(CivilDate(2026, 1, 1), 601);
      final c = CivilDateTime(CivilDate(2026, 1, 2), 0);
      expect(a.compareTo(b), lessThan(0));
      expect(b.compareTo(c), lessThan(0));
      expect(c.compareTo(a), greaterThan(0));
    });
  });
}
