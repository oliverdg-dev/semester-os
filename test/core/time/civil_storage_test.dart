import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../support/fake_zones.dart';

/// Civil values go into the schema as ISO text plus minutes, instants as UTC
/// epoch milliseconds (ARCHITECTURE §5), and read back unchanged.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.memory());
  tearDown(() => db.close());

  const now = 1760000000000;

  test(
    'a deadline is stored as civil text and survives a time-zone change',
    () async {
      final deadline = CivilDateTime.endOfDay(CivilDate(2026, 10, 20));
      await db
          .into(db.tasks)
          .insert(
            TasksCompanion.insert(
              id: 't1',
              createdAt: now,
              updatedAt: now,
              title: 'Essay',
              type: TaskType.assignment,
              deadlineDate: deadline.date.toIso(),
              deadlineMinute: deadline.minuteOfDay,
              estimatedMinutes: 120,
            ),
          );

      final row = await db.select(db.tasks).getSingle();
      expect(row.deadlineDate, '2026-10-20');
      expect(row.deadlineMinute, 1439);

      final loaded = CivilDateTime(
        CivilDate.parse(row.deadlineDate),
        row.deadlineMinute,
      );
      final newYorkInstant = newYork().toInstant(loaded);
      expect(newYork().fromInstant(newYorkInstant).minuteOfDay, 1439);
      expect(manila().fromInstant(manila().toInstant(loaded)), loaded);
      expect(newYorkInstant, isNot(manila().toInstant(loaded)));
    },
  );

  test('study times and busy times are stored as civil minutes', () async {
    await db
        .into(db.availability)
        .insert(
          AvailabilityCompanion.insert(
            id: 'a1',
            createdAt: now,
            updatedAt: now,
            dayOfWeek: CivilDate(2026, 10, 12).weekday,
            startMinute: 18 * 60,
            endMinute: 21 * 60 + 30,
          ),
        );
    await db
        .into(db.availabilityExceptions)
        .insert(
          AvailabilityExceptionsCompanion.insert(
            id: 'e1',
            createdAt: now,
            updatedAt: now,
            date: CivilDate(2026, 11, 1).toIso(),
            startMinute: 60,
            endMinute: 150,
          ),
        );

    final a = await db.select(db.availability).getSingle();
    expect((a.dayOfWeek, a.startMinute, a.endMinute), (1, 1080, 1290));
    final e = await db.select(db.availabilityExceptions).getSingle();
    expect(CivilDate.parse(e.date), CivilDate(2026, 11, 1));

    // 01:30 on the fall-back day resolves to the earlier occurrence.
    final instant = newYork().toInstant(
      CivilDateTime(CivilDate.parse(e.date), 90),
    );
    expect(instant, DateTime.utc(2026, 11, 1, 5, 30).millisecondsSinceEpoch);
  });

  test('the database refuses civil text that is not a real date', () async {
    Future<void> insert(String date) => db
        .into(db.tasks)
        .insert(
          TasksCompanion.insert(
            id: 'bad',
            createdAt: now,
            updatedAt: now,
            title: 'Essay',
            type: TaskType.assignment,
            deadlineDate: date,
            deadlineMinute: 1439,
            estimatedMinutes: 120,
          ),
        );
    expect(CivilDate.tryParse('2026-02-30'), isNull);
    await expectLater(insert('2026-02-30'), throwsA(anything));
    await insert(CivilDate(2028, 2, 29).toIso());
  });

  test('instants are UTC epoch milliseconds', () async {
    final instant = DateTime.utc(2026, 10, 20, 15, 59).millisecondsSinceEpoch;
    await db.customStatement(
      'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
      'estimated_minutes, created_at, updated_at) '
      "VALUES ('t', 'x', 'quiz', '2026-10-20', 1439, 30, ?, ?)",
      [instant, instant],
    );
    final row = await db.select(db.tasks).getSingle();
    expect(row.createdAt, instant);
    expect(
      DateTime.fromMillisecondsSinceEpoch(row.createdAt, isUtc: true).hour,
      15,
    );
  });
}
