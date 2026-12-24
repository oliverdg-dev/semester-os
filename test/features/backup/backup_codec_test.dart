import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/domain/backup_document.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../support/backup_support.dart';
import '../../support/fake_zones.dart';

typedef Json = Map<String, dynamic>;

/// A second copy of the first row of [key], with [fields] changed.
void _add(Json json, String key, Json fields) =>
    (json[key] as List).add({...rowOf(json, key), ...fields});

void _set(Json json, String key, String field, Object? value) =>
    rowOf(json, key)[field] = value;

/// One broken file per rule: what it is, the change and the code.
final _cases = <(String, void Function(Json), String)>[
  ('no schemaVersion', (j) => j.remove('schemaVersion'), '002'),
  ('null schemaVersion', (j) => j['schemaVersion'] = null, '002'),
  ('text schemaVersion', (j) => j['schemaVersion'] = '1', '002'),
  ('fractional schemaVersion', (j) => j['schemaVersion'] = 1.5, '002'),
  ('schemaVersion 0', (j) => j['schemaVersion'] = 0, '002'),
  ('higher version', (j) => j['schemaVersion'] = 2, '004'),
  ('a table missing', (j) => j.remove('tasks'), '003'),
  ('a table that is no list', (j) => j['subjects'] = <String, int>{}, '003'),
  ('a row that is no object', (j) => j['subjects'] = [1], '003'),
  ('settings no object', (j) => j['settings'] = [], '003'),
  (
    'calibration no list',
    (j) => j['estimateCalibration'] = <String, int>{},
    '003',
  ),
  (
    'task of a missing subject',
    (j) => _set(j, 'tasks', 'subjectId', 'gone'),
    '005',
  ),
  (
    'session of a missing task',
    (j) => _set(j, 'studySessions', 'taskId', 'gone'),
    '006',
  ),
  (
    'milestone of a missing task',
    (j) => _set(j, 'milestones', 'taskId', 'gone'),
    '007',
  ),
  ('duplicate subject id', (j) => _add(j, 'subjects', {}), '008'),
  ('duplicate task id', (j) => _add(j, 'tasks', {}), '008'),
  ('duplicate milestone id', (j) => _add(j, 'milestones', {}), '008'),
  (
    'duplicate study time id',
    (j) => _add(j, 'availability', {'dayOfWeek': 2}),
    '008',
  ),
  (
    'duplicate busy time id',
    (j) => _add(j, 'availabilityExceptions', {}),
    '008',
  ),
  ('duplicate session id', (j) => _add(j, 'studySessions', {}), '008'),
  (
    'duplicate calibration',
    (j) => j['estimateCalibration'] = [
      {'taskType': 'exam'},
      {'taskType': 'exam'},
    ],
    '008',
  ),
  (
    'study time ends at its start',
    (j) => _set(j, 'availability', 'endMinute', 1080),
    '009',
  ),
  (
    'busy time ends before it starts',
    (j) => _set(j, 'availabilityExceptions', 'endMinute', 1),
    '009',
  ),
  (
    'study times overlap by a minute',
    (j) => _add(j, 'availability', {
      'id': 'w2',
      'startMinute': 1259,
      'endMinute': 1300,
      'isEnabled': false,
    }),
    '009',
  ),
  (
    'seven study times on a day',
    (j) => j['availability'] = [
      for (var i = 0; i < 7; i++)
        {
          ...rowOf(j, 'availability'),
          'id': 'w$i',
          'startMinute': i * 60,
          'endMinute': i * 60 + 30,
        },
    ],
    '009',
  ),
  (
    'two paused sessions',
    (j) {
      _set(j, 'studySessions', 'status', 'paused');
      _add(j, 'studySessions', {'id': 'x2', 'status': 'paused'});
    },
    '011',
  ),
  (
    'an active and a paused session',
    (j) {
      _set(j, 'studySessions', 'status', 'active');
      _add(j, 'studySessions', {'id': 'x2', 'status': 'paused'});
    },
    '011',
  ),
  ('null title', (j) => _set(j, 'tasks', 'title', null), '013'),
  ('title missing', (j) => rowOf(j, 'tasks').remove('title'), '013'),
  ('empty title', (j) => _set(j, 'tasks', 'title', ''), '013'),
  ('title of NUL', (j) => _set(j, 'tasks', 'title', '\u0000a'), '013'),
  ('empty course code', (j) => _set(j, 'subjects', 'courseCode', ''), '013'),
  ('empty id', (j) => _set(j, 'subjects', 'id', ''), '013'),
  ('number as title', (j) => _set(j, 'tasks', 'title', 7), '013'),
  ('text as number', (j) => _set(j, 'tasks', 'estimatedMinutes', '7'), '013'),
  ('number as flag', (j) => _set(j, 'studySessions', 'isPinned', 1), '013'),
  (
    'null where a default applies',
    (j) => _set(j, 'tasks', 'priority', null),
    '013',
  ),
  ('unknown type', (j) => _set(j, 'tasks', 'type', 'essay'), '013'),
  ('unknown priority', (j) => _set(j, 'tasks', 'priority', 'urgent'), '013'),
  ('unknown status', (j) => _set(j, 'tasks', 'status', 'done'), '013'),
  (
    'unknown session status',
    (j) => _set(j, 'studySessions', 'status', 'missed'),
    '013',
  ),
  ('unknown theme', (j) => j['settings'] = {'themeMode': 'sepia'}, '013'),
  (
    'unknown calibration type',
    (j) => j['estimateCalibration'] = [
      {'taskType': 'lab'},
    ],
    '013',
  ),
  (
    'completed without a time',
    (j) => _set(j, 'tasks', 'status', 'completed'),
    '013',
  ),
  (
    'a completion time on an open task',
    (j) => _set(j, 'tasks', 'completedAt', 1),
    '013',
  ),
  (
    'impossible date',
    (j) => _set(j, 'tasks', 'deadlineDate', '2026-02-30'),
    '013',
  ),
  (
    'date with a time',
    (j) => _set(j, 'availabilityExceptions', 'date', '2026-10-20T00:00'),
    '013',
  ),
  ('minute 1440', (j) => _set(j, 'tasks', 'deadlineMinute', 1440), '013'),
  ('minute -1', (j) => _set(j, 'tasks', 'deadlineMinute', -1), '013'),
  ('estimate 0', (j) => _set(j, 'tasks', 'estimatedMinutes', 0), '013'),
  ('estimate 10001', (j) => _set(j, 'tasks', 'estimatedMinutes', 10001), '013'),
  ('estimate 60.0', (j) => _set(j, 'tasks', 'estimatedMinutes', 60.0), '013'),
  ('weight 101', (j) => _set(j, 'tasks', 'gradeWeightPct', 101), '013'),
  ('color 10', (j) => _set(j, 'subjects', 'colorIndex', 10), '013'),
  ('weekday 8', (j) => _set(j, 'availability', 'dayOfWeek', 8), '013'),
  ('end 1441', (j) => _set(j, 'availability', 'endMinute', 1441), '013'),
  (
    'session ends at its start',
    (j) => _set(j, 'studySessions', 'plannedEnd', 1791885600000),
    '013',
  ),
  (
    'instant past year 9999',
    (j) => _set(j, 'studySessions', 'plannedEnd', 253402300800000),
    '013',
  ),
  (
    'negative studied seconds',
    (j) => _set(j, 'studySessions', 'accumulatedSeconds', -1),
    '013',
  ),
  (
    'reasons that are no text',
    (j) => _set(j, 'studySessions', 'reasons', {'r': 1}),
    '013',
  ),
  ('break 61', (j) => j['settings'] = {'breakMinutes': 61}, '013'),
  (
    'subject name too long',
    (j) => _set(j, 'subjects', 'name', 'a' * 101),
    '012',
  ),
  (
    'course code too long',
    (j) => _set(j, 'subjects', 'courseCode', 'a' * 21),
    '012',
  ),
  ('task title too long', (j) => _set(j, 'tasks', 'title', 'a' * 201), '012'),
  (
    'description too long',
    (j) => _set(j, 'tasks', 'description', 'a' * 5001),
    '012',
  ),
  (
    'milestone title too long',
    (j) => _set(j, 'milestones', 'title', 'a' * 201),
    '012',
  ),
  (
    'note too long',
    (j) => _set(j, 'availabilityExceptions', 'note', 'a' * 201),
    '012',
  ),
  ('id too long', (j) => _set(j, 'subjects', 'id', 'a' * 65), '012'),
];

const _title = 'SECRET-thesis-on-my-diagnosis';

/// The fixture with a private word in every text field, so a leak shows.
Json _private() => changed((j) {
  _set(j, 'subjects', 'name', '$_title subject');
  _set(j, 'subjects', 'courseCode', 'SECRET-101');
  _set(j, 'tasks', 'title', _title);
  _set(j, 'tasks', 'description', '$_title description');
  _set(j, 'milestones', 'title', '$_title step');
  _set(j, 'availabilityExceptions', 'note', '$_title note');
});

Future<BackupDocument> _decodeElsewhere(Uint8List bytes) =>
    Isolate.run(() => decodeBackup(bytes));

void main() {
  group('the hand-written version 1 file', () {
    test('is read with the documented defaults for what it leaves out', () {
      final d = decodeBackup(jsonBytes(fixtureJson()));
      expect(d.exportedAt, isNull);
      expect(d.subjects.single.courseCode, isNull);
      final t = d.tasks.first;
      expect(t.type, TaskType.assignment);
      expect(t.priority, TaskPriority.medium);
      expect(t.status, TaskStatus.incomplete);
      expect(t.description, isNull);
      expect(t.gradeWeightPct, isNull);
      expect(t.completedAt, isNull);
      expect(d.tasks.last.subjectId, isNull);
      expect(d.milestones.single.isCompleted, isFalse);
      expect(d.milestones.single.sortOrder, 0);
      expect(d.windows.single.isEnabled, isTrue);
      expect(d.busyTimes.single.note, isNull);
      final s = d.sessions.single;
      expect(s.status, SessionStatus.planned);
      expect(s.isPinned, isFalse);
      expect(s.isAdHoc, isFalse);
      expect(s.startedAt, isNull);
      expect(s.endedAt, isNull);
      expect(s.accumulatedSeconds, 0);
      expect(s.actualMinutes, isNull);
      expect(s.reasons, isNull);
      expect(d.calibration, isEmpty);
      expect(d.settings, defaultBackupSettings(0));
      expect(d.settings.preferredSessionMinutes, 50);
      expect(d.settings.breakMinutes, 10);
      expect(d.settings.dailyLimitMinutes, 240);
      expect(d.settings.examRevisionDays, 7);
      expect(d.settings.weekStartDay, 1);
      expect(d.settings.defaultEstimateExam, 240);
      expect(d.settings.significantDiffPct, 25);
      expect(d.settings.showTaskNamesInNotifications, isTrue);
      expect(d.settings.notificationsEnabled, isFalse);
      expect(d.settings.onboardingCompletedAt, isNull);
    });

    test('ignores fields it does not know, a byte order mark too', () {
      final json = changed((j) {
        j['madeBy'] = 'a later build';
        _set(j, 'tasks', 'colour', [1, 2]);
        j['settings'] = {'fontSize': 3};
      });
      final plain = decodeBackup(jsonBytes(fixtureJson()));
      expect(decodeBackup(jsonBytes(json)), plain);
      expect(
        decodeBackup(
          Uint8List.fromList([0xEF, 0xBB, 0xBF, ...jsonBytes(fixtureJson())]),
        ),
        plain,
      );
    });

    test('restores an active session as paused', () {
      final json = changed((j) => _set(j, 'studySessions', 'status', 'active'));
      expect(
        decodeBackup(jsonBytes(json)).sessions.single.status,
        SessionStatus.paused,
      );
    });

    test('accepts overlapping sessions and overlapping busy times', () {
      final json = changed((j) {
        _add(j, 'studySessions', {'id': 'x2'});
        _add(j, 'availabilityExceptions', {'id': 'b2'});
        _add(j, 'availability', {
          'id': 'w2',
          'startMinute': 1260,
          'endMinute': 1440,
        });
      });
      final d = decodeBackup(jsonBytes(json));
      expect(d.sessions, hasLength(2));
      expect(d.busyTimes, hasLength(2));
      expect(d.windows, hasLength(2));
    });
  });

  group('each broken file is refused with its code', () {
    for (final (name, change, code) in _cases) {
      test('$name: SEM-BACKUP-$code', () {
        expect(failureOf(jsonBytes(changed(change))).code, 'SEM-BACKUP-$code');
      });
    }

    test('the newer version is named', () {
      final failure = failureOf(
        jsonBytes(changed((j) => j['schemaVersion'] = 7)),
      );
      expect(failure.userMessage, contains('(format 7)'));
    });

    for (final (name, bytes, code) in [
      ('nothing', Uint8List(0), '002'),
      ('plain text', textBytes('my notes'), '002'),
      ('a picture', Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 1]), '002'),
      ('a list', textBytes('[]'), '002'),
      ('a string', textBytes('"x"'), '002'),
      ('null', textBytes('null'), '002'),
      ('an empty object', textBytes('{}'), '002'),
      ('cut off', textBytes('{"schemaVersion": 1, "tasks": ['), '003'),
      ('cut off after a BOM', textBytes('\uFEFF {"a":'), '003'),
      (
        'invalid UTF-8',
        Uint8List.fromList([0x7B, 0x22, 0xC3, 0x28, 0x22, 0x3A, 0x31, 0x7D]),
        '003',
      ),
      (
        'invalid UTF-8 that is no object',
        Uint8List.fromList([0xC3, 0x28]),
        '002',
      ),
      ('NaN', textBytes('{"schemaVersion": NaN}'), '003'),
      ('Infinity', textBytes('{"schemaVersion": Infinity}'), '003'),
      ('version 1e400', textBytes('{"schemaVersion": 1e400}'), '002'),
    ]) {
      test('$name: SEM-BACKUP-$code', () {
        expect(failureOf(bytes).code, 'SEM-BACKUP-$code');
      });
    }

    test('a number too big for the app (1e400, 2^70) in a field', () {
      final text = jsonEncode(fixtureJson());
      for (final huge in ['1e400', '-1e400', '1180591620717411303424']) {
        final bytes = textBytes(
          text.replaceFirst(
            '"estimatedMinutes":120',
            '"estimatedMinutes":$huge',
          ),
        );
        expect(failureOf(bytes).code, 'SEM-BACKUP-013', reason: huge);
      }
    });

    test('nesting deeper than the limit, but not brackets inside text', () {
      Uint8List nested(int depth) {
        final inner = '${'[' * (depth - 1)}${']' * (depth - 1)}';
        final text = jsonEncode(fixtureJson());
        return textBytes('{"extra":$inner,${text.substring(1)}');
      }

      expect(
        () => decodeBackup(nested(AppLimits.backupMaxDepth)),
        returnsNormally,
      );
      expect(
        failureOf(nested(AppLimits.backupMaxDepth + 1)).code,
        'SEM-BACKUP-003',
      );
      expect(failureOf(textBytes('[' * 1000000)).code, 'SEM-BACKUP-002');
      final brackets = changed(
        (j) => _set(j, 'tasks', 'description', 'a"b\\"${'[{' * 100}'),
      );
      expect(() => decodeBackup(jsonBytes(brackets)), returnsNormally);
    });
  });

  group('limits', () {
    test('exactly 10 MB is read, one byte more is refused unread', () {
      final text = jsonEncode(fixtureJson());
      final exact = textBytes(
        text + ' ' * (AppLimits.backupMaxBytes - utf8.encode(text).length),
      );
      expect(exact.length, 10 * 1024 * 1024);
      expect(() => decodeBackup(exact), returnsNormally);
      expect(
        failureOf(Uint8List.fromList([...exact, 0x20])).code,
        'SEM-BACKUP-001',
      );
      // Not even looked at: these bytes are no text.
      final noise = Uint8List(AppLimits.backupMaxBytes + 1)
        ..fillRange(0, 10, 0xFF);
      expect(failureOf(noise).code, 'SEM-BACKUP-001');
    });

    test('the longest allowed texts, counted in code points', () {
      final json = changed((j) {
        _set(j, 'subjects', 'name', '\u{1F600}' * 100);
        _set(j, 'subjects', 'courseCode', 'é' * 20);
        _set(j, 'subjects', 'id', 'a' * 64);
        _set(j, 'tasks', 'subjectId', 'a' * 64);
        _set(j, 'tasks', 'title', '\u{1F600}' * 200);
        _set(j, 'tasks', 'description', 'a' * 5000);
        _set(j, 'milestones', 'title', 'a' * 200);
        _set(j, 'availabilityExceptions', 'note', '\u{1F600}' * 200);
      });
      final d = decodeBackup(jsonBytes(json));
      expect(d.tasks.first.title.runes, hasLength(200));
      expect(d.tasks.first.description, hasLength(5000));
    });

    test('the study-time overlap rule is the editor rule', () {
      final random = Random(7);
      var refused = 0;
      for (var i = 0; i < 500; i++) {
        final a = random.nextInt(20) * 30;
        final b = random.nextInt(20) * 30;
        final ends = [a + 30 + random.nextInt(4) * 30, b + 60];
        final editor =
            StudyWindowInput(
              dayOfWeek: 1,
              startMinute: b,
              endMinute: ends[1],
            ).conflictsWith([
              StudyWindow(
                id: 'w1',
                dayOfWeek: 1,
                startMinute: a,
                endMinute: ends[0],
                isEnabled: true,
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
            ]);
        final json = changed((j) {
          _set(j, 'availability', 'startMinute', a);
          _set(j, 'availability', 'endMinute', ends[0]);
          _add(j, 'availability', {
            'id': 'w2',
            'startMinute': b,
            'endMinute': ends[1],
          });
        });
        var accepted = true;
        try {
          decodeBackup(jsonBytes(json));
        } on BackupStudyTimeFailure {
          accepted = false;
          refused++;
        }
        expect(accepted, editor.isEmpty, reason: '$a-${ends[0]} $b-${ends[1]}');
      }
      expect(refused, greaterThan(20));
      expect(refused, lessThan(480));
    });
  });

  group('privacy', () {
    test('no failure carries anything of the file', () {
      final log = ErrorLog(clock: Clock.fixed(DateTime.utc(2026)));
      var checked = 0;
      final broken = <Uint8List>[
        for (final (_, change, _) in _cases)
          jsonBytes(() {
            final json = _private();
            change(json);
            return json;
          }()),
        textBytes(jsonEncode(_private()).substring(0, 300)),
        textBytes('$_title is not JSON'),
        textBytes('{"$_title": $_title}'),
      ];
      for (final bytes in broken) {
        try {
          decodeBackup(bytes);
        } on Failure catch (failure, stack) {
          final entry = log.record(failure, stack);
          final seen = '$failure ${failure.userMessage} ${entry.format()}'
              .toLowerCase();
          expect(seen, isNot(contains('secret')));
          expect(entry.code, startsWith('SEM-BACKUP-'));
          checked++;
        }
      }
      // A case that only its own text made invalid would not be counted.
      expect(checked, broken.length);
    });
  });

  group('Isolate.run', () {
    test('returns the document', () async {
      final bytes = jsonBytes(fixtureJson());
      expect(await _decodeElsewhere(bytes), decodeBackup(bytes));
    });

    test('throws the typed failure', () async {
      await expectLater(
        _decodeElsewhere(textBytes('{"schemaVersion": 3}')),
        throwsA(isA<BackupNewerFailure>().having((f) => f.format, 'format', 3)),
      );
    });
  });

  group('backupFileName', () {
    test('is zero padded', () {
      expect(
        backupFileName(CivilDateTime(CivilDate(2027, 1, 2), 3 * 60 + 4)),
        'semesteros-backup-2027-01-02-0304.json',
      );
      expect(
        backupFileName(CivilDateTime(CivilDate(2026, 12, 31), 1439)),
        'semesteros-backup-2026-12-31-2359.json',
      );
    });

    test('follows the wall clock of the zone, across a clock change', () {
      final instant = DateTime.utc(2026, 12, 31, 20).millisecondsSinceEpoch;
      expect(
        backupFileName(manila().fromInstant(instant)),
        'semesteros-backup-2027-01-01-0400.json',
      );
      expect(
        backupFileName(newYork().fromInstant(instant)),
        'semesteros-backup-2026-12-31-1500.json',
      );
      // 2027-03-14: New York jumps from 02:00 to 03:00.
      final spring = DateTime.utc(2027, 3, 14, 7).millisecondsSinceEpoch;
      expect(
        backupFileName(newYork().fromInstant(spring)),
        'semesteros-backup-2027-03-14-0300.json',
      );
    });
  });
}
