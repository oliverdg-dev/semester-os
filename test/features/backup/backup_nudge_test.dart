import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/domain/backup_document.dart';
import 'package:semester_os/features/backup/domain/backup_nudge.dart';

import '../../support/backup_support.dart';
import '../../support/fake_zones.dart';
import '../../support/repo_harness.dart' show dumpData;

/// The rule of the backup reminder (E11) and what it reads and writes.
int _at(ZoneConverter zone, String date, [int hour = 12, int minute = 0]) =>
    zone.toInstant(CivilDateTime(CivilDate.parse(date), hour * 60 + minute));

/// "Now" is Tue 13 Oct 2026 at noon in [zone]; the other two are local dates.
bool _due({
  int tasks = 1,
  String? exported,
  String? dismissed,
  String now = '2026-10-13',
  ZoneConverter? zone,
}) {
  final z = zone ?? manila();
  return backupNudgeDue(
    tasks: tasks,
    facts: (
      lastExportAt: exported == null ? null : _at(z, exported),
      dismissedAt: dismissed == null ? null : _at(z, dismissed),
      firstTaskAt: null,
    ),
    nowUtcMs: _at(z, now),
    zone: z,
  );
}

final _longAgo = DateTime.utc(2025).millisecondsSinceEpoch;

/// The version 1 fixture with every task created long before the restore.
BackupDocument _oldSemester() => decodeBackup(
  jsonBytes(
    changed((json) {
      for (var i = 0; i < (json['tasks'] as List).length; i++) {
        rowOf(json, 'tasks', i)['createdAt'] = _longAgo;
      }
    }),
  ),
);

void main() {
  group('the rule', () {
    test('a saved backup 0, 29, 30 and 31 days old', () {
      expect(_due(exported: '2026-10-13'), isFalse);
      expect(_due(exported: '2026-09-14'), isFalse, reason: '29 days');
      expect(_due(exported: '2026-09-13'), isTrue, reason: '30 days');
      expect(_due(exported: '2026-09-12'), isTrue, reason: '31 days');
    });

    test('never backed up', () => expect(_due(), isTrue));

    test('zero tasks: never, however old the backup', () {
      expect(_due(tasks: 0), isFalse);
      expect(_due(tasks: 0, exported: '2025-01-01'), isFalse);
      expect(_due(tasks: 1), isTrue);
    });

    test('"Later" 0, 10, 29, 30 and 31 days ago', () {
      expect(_due(dismissed: '2026-10-13'), isFalse);
      expect(_due(dismissed: '2026-10-03'), isFalse, reason: '10 days');
      expect(_due(dismissed: '2026-09-14'), isFalse, reason: '29 days');
      expect(_due(dismissed: '2026-09-13'), isTrue, reason: '30 days');
      expect(_due(dismissed: '2026-09-12'), isTrue);
    });

    test('both dates: either recent one hides it, two old ones do not', () {
      const old = '2026-08-01';
      expect(_due(exported: old, dismissed: '2026-10-03'), isFalse);
      expect(_due(exported: '2026-10-03', dismissed: old), isFalse);
      expect(_due(exported: old, dismissed: old), isTrue);
    });

    test('calendar days, not periods of 24 hours: it turns at midnight', () {
      final z = manila();
      bool due(int exportedAt, int now) => backupNudgeDue(
        tasks: 1,
        facts: (lastExportAt: exportedAt, dismissedAt: null, firstTaskAt: null),
        nowUtcMs: now,
        zone: z,
      );
      final late = _at(z, '2026-09-13', 23, 59);
      expect(due(late, _at(z, '2026-10-12', 23, 59)), isFalse);
      // Less than 30 times 24 hours later, but the thirtieth day.
      expect(due(late, _at(z, '2026-10-13', 0)), isTrue);
      final early = _at(z, '2026-09-14', 0);
      // Nearly 30 times 24 hours later, still the twenty-ninth day.
      expect(due(early, _at(z, '2026-10-13', 23, 59)), isFalse);
      expect(due(early, _at(z, '2026-10-14', 0)), isTrue);
    });

    for (final (name, zone, exported, day29, day30) in [
      // New York springs forward on 8 March 2026 (a 23 hour day).
      ('spring forward', newYork(), '2026-02-20', '2026-03-21', '2026-03-22'),
      // and falls back on 1 November (25 hours).
      ('fall back', newYork(), '2026-10-10', '2026-11-08', '2026-11-09'),
      ('southern', sydney(), '2026-09-20', '2026-10-19', '2026-10-20'),
    ]) {
      test('daylight saving, $name: still exactly 30 days', () {
        for (final hour in [0, 23]) {
          bool due(String today) => backupNudgeDue(
            tasks: 1,
            facts: (
              lastExportAt: _at(zone, exported, 23 - hour),
              dismissedAt: null,
              firstTaskAt: null,
            ),
            nowUtcMs: _at(zone, today, hour),
            zone: zone,
          );
          expect(due(day29), isFalse, reason: 'hour $hour');
          expect(due(day30), isTrue, reason: 'hour $hour');
        }
      });
    }

    test('a change of zone reads both dates in the new zone', () {
      // 13 Sep 01:00 in Manila is still 12 Sep in New York.
      final exported = _at(manila(), '2026-09-14', 1);
      final now = _at(manila(), '2026-10-13', 12);
      bool due(ZoneConverter zone) => backupNudgeDue(
        tasks: 1,
        facts: (lastExportAt: exported, dismissedAt: null, firstTaskAt: null),
        nowUtcMs: now,
        zone: zone,
      );
      expect(due(manila()), isFalse, reason: '29 days');
      expect(due(newYork()), isTrue, reason: '30 days there');
    });

    test('a date one day ahead counts as today, further ahead not at all', () {
      for (final ahead in ['2026-10-13', '2026-10-14']) {
        expect(_due(exported: ahead), isFalse, reason: ahead);
        expect(_due(dismissed: ahead), isFalse, reason: ahead);
      }
      // The clock was set back: the date cannot be trusted to hide anything.
      for (final ahead in ['2026-10-15', '2027-10-13', '2099-01-01']) {
        expect(_due(exported: ahead), isTrue, reason: ahead);
        expect(_due(dismissed: ahead), isTrue, reason: ahead);
      }
      // A recent real date still hides it beside a bad one.
      expect(_due(exported: '2099-01-01', dismissed: '2026-10-12'), isFalse);
    });

    test('a small correction across midnight keeps a backup just saved', () {
      final z = manila();
      expect(
        backupNudgeDue(
          tasks: 1,
          facts: (
            lastExportAt: _at(z, '2026-10-14', 0, 1),
            dismissedAt: null,
            firstTaskAt: null,
          ),
          nowUtcMs: _at(z, '2026-10-13', 23, 59),
          zone: z,
        ),
        isFalse,
      );
    });

    test('the clock set forward brings it at once', () {
      expect(_due(exported: '2026-10-13', now: '2027-01-01'), isTrue);
    });
  });

  group('the repository', () {
    final clock = Clock.fixed(DateTime.utc(2026, 10, 12, 1));
    final stamp = clock.now().millisecondsSinceEpoch;

    test('"Later" survives a restart and touches nothing else', () async {
      final dir = Directory.systemTemp.createTempSync('semesteros_nudge');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/app.sqlite');
      var db = AppDatabase.file(file);
      var backup = BackupRepository(db, clock: clock);
      expect(await backup.watchNudgeFacts().first, (
        lastExportAt: null,
        dismissedAt: null,
        firstTaskAt: null,
      ));
      Future<List<Map<String, Object?>>> rows(String table) async => [
        for (final r in await db.customSelect('SELECT * FROM $table').get())
          {...r.data}..remove('backup_nudge_dismissed_at'),
      ];
      final settings = await rows('settings');
      final version = await rows('data_version');

      await backup.dismissNudge();
      expect(await rows('settings'), settings);
      expect(await rows('data_version'), version);
      await db.close();

      db = AppDatabase.file(file);
      addTearDown(db.close);
      backup = BackupRepository(db, clock: clock);
      expect(await backup.watchNudgeFacts().first, (
        lastExportAt: null,
        dismissedAt: stamp,
        firstTaskAt: null,
      ));
    });

    test('a failed "Later" writes nothing', () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      await db.customStatement(
        'CREATE TRIGGER no_later BEFORE UPDATE ON settings '
        "BEGIN SELECT RAISE(ABORT, 'full'); END",
      );
      final before = await dumpData(db);
      await expectLater(
        BackupRepository(db, clock: clock).dismissNudge(),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await dumpData(db), before);
      await db.customStatement('DELETE FROM settings');
      await db.customStatement('DROP TRIGGER no_later');
      await expectLater(
        BackupRepository(db, clock: clock).dismissNudge(),
        throwsA(isA<NotFoundFailure>()),
      );
    });

    for (final (name, later) in [
      ('none', null),
      ('an old', DateTime.utc(2025)),
      ('a future', DateTime.utc(2099)),
    ]) {
      test('a restore puts its own time over $name "Later" date and keeps the '
          'export date, also after a restart', () async {
        final dir = Directory.systemTemp.createTempSync('semesteros_nudge');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/app.sqlite');
        var db = AppDatabase.file(file);
        var backup = BackupRepository(db, clock: clock);
        if (later != null) {
          await BackupRepository(db, clock: Clock.fixed(later)).dismissNudge();
        }
        await backup.markExported(77);
        await backup.restore(_oldSemester());
        await db.close();

        db = AppDatabase.file(file);
        addTearDown(db.close);
        backup = BackupRepository(db, clock: clock);
        expect(await backup.watchNudgeFacts().first, (
          lastExportAt: 77,
          dismissedAt: stamp,
          firstTaskAt: _longAgo,
        ));
      });
    }

    for (final (name, zone, date, hour, day29, day30) in [
      // 13 Oct 01:00 in Manila is still 12 Oct in UTC.
      (
        'local date ahead of UTC',
        manila(),
        '2026-10-13',
        1,
        '2026-11-11',
        '2026-11-12',
      ),
      // 23:00 in New York is already the next day in UTC.
      (
        'local date behind UTC',
        newYork(),
        '2026-06-10',
        23,
        '2026-07-09',
        '2026-07-10',
      ),
      (
        'spring forward',
        newYork(),
        '2026-02-20',
        23,
        '2026-03-21',
        '2026-03-22',
      ),
      ('fall back', newYork(), '2026-10-10', 0, '2026-11-08', '2026-11-09'),
    ]) {
      test('after a restore of an old semester, $name: quiet until local '
          'midnight starting day 30', () async {
        final db = AppDatabase.memory();
        addTearDown(db.close);
        final restoredAt = _at(zone, date, hour);
        final backup = BackupRepository(
          db,
          clock: Clock.fixed(
            DateTime.fromMillisecondsSinceEpoch(restoredAt, isUtc: true),
          ),
        );
        await backup.restore(_oldSemester());
        final facts = await backup.watchNudgeFacts().first;
        bool due(int now) =>
            backupNudgeDue(tasks: 1, facts: facts, nowUtcMs: now, zone: zone);
        expect(due(restoredAt), isFalse);
        expect(due(_at(zone, day29, 0)), isFalse);
        expect(due(_at(zone, day29, 23, 59)), isFalse);
        expect(due(_at(zone, day30, 0)), isTrue);
      });
    }
  });
}
