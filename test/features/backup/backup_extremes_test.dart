import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';

import '../../support/backup_reads.dart';
import '../../support/backup_support.dart';
import '../../support/fake_zones.dart';

// A file that passes validation and is restored must never break a read the
// app makes, however extreme its numbers and dates are.

typedef Json = Map<String, dynamic>;

/// The harness "now": Tuesday 13 October 2026, 07:00 UTC.
final _now = DateTime.utc(2026, 10, 13, 7).millisecondsSinceEpoch;
const _hour = Duration.millisecondsPerHour;
const _minInstant = AppLimits.backupMinInstant;
const _maxInstant = AppLimits.backupMaxInstant;
const _longest = AppLimits.plannedSessionMaxMinutes * 60000;

/// A semester with every kind of row the reads tell apart, as decoded JSON (so
/// any value can be put anywhere).
Json _base() => jsonDecode(jsonEncode(_semester())) as Json;

Json _semester() {
  Json stamp(Json row) => {
    ...row,
    'createdAt': _now - 72 * _hour,
    'updatedAt': _now - 72 * _hour,
  };
  Json task(String id, String type, String date, {int? completedAt}) => stamp({
    'id': id,
    'subjectId': 's1',
    'title': id,
    'type': type,
    'deadlineDate': date,
    'deadlineMinute': 1439,
    'estimatedMinutes': 120,
    'gradeWeightPct': 20,
    if (completedAt != null) 'status': 'completed',
    'completedAt': completedAt,
  });
  Json session(
    String id,
    String taskId,
    int hoursFromNow, {
    String status = 'planned',
    bool pinned = false,
    bool adHoc = false,
    bool started = false,
    int seconds = 0,
    int? actual,
  }) {
    final start = _now + hoursFromNow * _hour;
    final finished = status == 'completed' || status == 'skipped';
    return stamp({
      'id': id,
      'taskId': taskId,
      'plannedStart': start,
      'plannedEnd': start + _hour,
      'status': status,
      'isPinned': pinned,
      'isAdHoc': adHoc,
      'startedAt': started ? start : null,
      'endedAt': finished ? start + _hour : null,
      'accumulatedSeconds': seconds,
      'actualMinutes': actual,
    });
  }

  return {
    'schemaVersion': 1,
    'exportedAt': _now,
    'planAnsweredAt': _now - 48 * _hour,
    'subjects': [
      stamp({'id': 's1', 'name': 'Maths', 'colorIndex': 3}),
    ],
    'tasks': [
      task('open', 'assignment', '2026-10-20'),
      task('exam', 'exam', '2026-10-30'),
      task('late', 'reading', '2026-10-10'),
      for (var i = 0; i < 3; i++)
        task('done$i', 'quiz', '2026-10-12', completedAt: _now - 24 * _hour),
    ],
    'milestones': [
      stamp({'id': 'm1', 'taskId': 'open', 'title': 'one', 'sortOrder': 0}),
      stamp({'id': 'm2', 'taskId': 'open', 'title': 'two', 'sortOrder': 1}),
    ],
    'availability': [
      for (var day = 1; day <= 7; day++)
        stamp({
          'id': 'w$day',
          'dayOfWeek': day,
          'startMinute': 900,
          'endMinute': 1320,
        }),
      stamp({'id': 'wx', 'dayOfWeek': 3, 'startMinute': 60, 'endMinute': 120}),
    ],
    'availabilityExceptions': [
      stamp({
        'id': 'b1',
        'date': '2026-10-15',
        'startMinute': 900,
        'endMinute': 960,
      }),
    ],
    'studySessions': [
      for (var i = 0; i < 2; i++)
        session(
          'c$i',
          'done0',
          -30 + i * 2,
          status: 'completed',
          started: true,
          seconds: 3600,
          actual: 60,
        ),
      session(
        'c2',
        'done1',
        -26,
        status: 'completed',
        started: true,
        actual: 50,
      ),
      session(
        'c3',
        'done2',
        -24,
        status: 'completed',
        started: true,
        actual: 70,
      ),
      session('skip', 'open', -5, status: 'skipped', actual: 0),
      session('missed', 'late', -3),
      session(
        'paused',
        'open',
        -1,
        status: 'paused',
        started: true,
        seconds: 600,
      ),
      session('parked', 'exam', 2, pinned: true, started: true, seconds: 300),
      session('pinned', 'exam', 26, pinned: true),
      session('planned', 'open', 28),
      session('adhoc', 'late', -48, adHoc: true, pinned: true),
    ],
    'settings': <String, dynamic>{},
    'estimateCalibration': [
      {'taskType': 'quiz', 'lastAppliedAt': null},
    ],
  };
}

/// Where a value can go: the rows of [list] (all of them, or the one with
/// [only]) get what [values] says, plus whatever must move with it.
typedef _Field = ({
  String list,
  String key,
  List<Object?> values,
  String? only,
});

_Field _field(String list, String key, List<Object?> values, {String? only}) =>
    (list: list, key: key, values: values, only: only);

const _instants = [_minInstant, _maxInstant];
const _dates = ['0002-01-01', '9998-12-31'];

final _fields = <_Field>[
  _field('', 'exportedAt', _instants),
  _field('', 'planAnsweredAt', _instants),
  for (final list in [
    'subjects',
    'tasks',
    'milestones',
    'availability',
    'availabilityExceptions',
    'studySessions',
  ]) ...[
    _field(list, 'createdAt', _instants),
    _field(list, 'updatedAt', _instants),
  ],
  _field('subjects', 'colorIndex', [0, 9]),
  _field('tasks', 'deadlineDate', _dates),
  _field('tasks', 'deadlineMinute', [0, 1439]),
  _field('tasks', 'estimatedMinutes', [1, 10000]),
  _field('tasks', 'gradeWeightPct', [0, 100]),
  _field('tasks', 'completedAt', _instants),
  _field('milestones', 'sortOrder', [0, AppLimits.backupMaxCount]),
  _field('availability', 'dayOfWeek', [1, 7], only: 'wx'),
  _field('availability', 'startMinute', [0, 119], only: 'wx'),
  _field('availability', 'endMinute', [61, 899], only: 'wx'),
  _field('availabilityExceptions', 'date', _dates),
  _field('availabilityExceptions', 'startMinute', [0, 959]),
  _field('availabilityExceptions', 'endMinute', [901, 1440]),
  _field('studySessions', 'plannedStart', _instants),
  _field('studySessions', 'plannedEnd', _instants),
  // The longest planned session, from now and at both ends of time.
  _field('studySessions', 'longest', [_now - _hour, _minInstant, _maxInstant]),
  _field('studySessions', 'startedAt', _instants),
  _field('studySessions', 'endedAt', _instants),
  _field('studySessions', 'accumulatedSeconds', [
    0,
    AppLimits.backupMaxSeconds,
  ]),
  _field('studySessions', 'actualMinutes', [0, AppLimits.backupMaxMinutes]),
  _field('settings', 'preferredSessionMinutes', [15, 180]),
  _field('settings', 'breakMinutes', [0, 60]),
  _field('settings', 'dailyLimitMinutes', [30, 960]),
  _field('settings', 'weekStartDay', [1, 7]),
  for (final type in [
    'Assignment',
    'Project',
    'Quiz',
    'Exam',
    'Reading',
    'Other',
  ])
    _field('settings', 'defaultEstimate$type', [15, 480]),
  _field('settings', 'significantDiffPct', [5, 100]),
  _field('settings', 'significantDiffMinutes', [5, 240]),
  _field('settings', 'examRevisionDays', [0, 30]),
  _field('settings', 'onboardingCompletedAt', [-_maxInstant, 0, _maxInstant]),
  _field('settings', 'updatedAt', _instants),
  _field('estimateCalibration', 'lastAppliedAt', _instants),
  _field('estimateCalibration', 'dismissedAtQualifyingCount', [
    0,
    AppLimits.backupMaxCount,
  ]),
];

void _apply(Json json, _Field field, Object? value) {
  final (:list, :key, values: _, :only) = field;
  if (list.isEmpty) {
    json[key] = value;
    return;
  }
  final rows = list == 'settings'
      ? [json[list] as Json]
      : (json[list] as List).cast<Json>();
  for (final row in rows) {
    if (only != null && row['id'] != only) continue;
    if (key == 'completedAt' && row['status'] != 'completed') continue;
    if (key == 'endedAt' && row['endedAt'] == null) continue;
    switch (key) {
      case 'plannedStart':
        final start = min(value! as int, _maxInstant - _hour);
        row['plannedStart'] = start;
        row['plannedEnd'] = start + _hour;
      case 'plannedEnd':
        final end = max(value! as int, _minInstant + _hour);
        row['plannedEnd'] = end;
        row['plannedStart'] = end - _hour;
      case 'longest':
        final start = min(value! as int, _maxInstant - _longest);
        row['plannedStart'] = start;
        row['plannedEnd'] = start + _longest;
      default:
        row[key] = value;
    }
  }
}

void main() {
  final zones = <String, ZoneConverter>{
    'Manila': manila(),
    'New York': newYork(),
  };

  Future<void> run(Json json, ZoneConverter zone, String what) async {
    final document = decodeBackup(jsonBytes(json));
    try {
      await runAppReads(document, zone);
    } on Object catch (error, stack) {
      Error.throwWithStackTrace('$what: $error', stack);
    }
  }

  test('the bounds are the years 2 to 9998', () {
    expect(_minInstant, DateTime.utc(2).millisecondsSinceEpoch);
    expect(_maxInstant, DateTime.utc(9999).millisecondsSinceEpoch - 1);
    // Small enough that adding one in the app cannot wrap around.
    expect(AppLimits.backupMaxCount, lessThan(1 << 32));
  });

  for (final MapEntry(key: place, value: zone) in zones.entries) {
    group(place, () {
      test('the base semester', () => run(_base(), zone, 'base'));

      for (final field in _fields) {
        for (final value in field.values) {
          final name = '${field.list}.${field.key} = $value';
          test(name, () async {
            final json = _base();
            _apply(json, field, value);
            await run(json, zone, name);
          });
        }
      }

      for (final (name, pick) in [('lowest', 0), ('highest', 1)]) {
        test('everything at its $name at once', () async {
          final json = _base();
          for (final field in _fields) {
            if (field.key == 'longest' || field.only != null) continue;
            _apply(json, field, field.values[pick % field.values.length]);
          }
          await run(json, zone, name);
        });
      }
    });
  }

  test('seeded random mixes', () async {
    var restored = 0;
    for (var seed = 0; seed < 150; seed++) {
      final random = Random(seed);
      final json = _base();
      for (final field in _fields) {
        if (random.nextInt(3) != 0) continue;
        var value = field.values[random.nextInt(field.values.length)];
        // Sometimes anything between the two ends.
        if (value is int && random.nextBool()) {
          final low = field.values.first! as int;
          final high = field.values.last! as int;
          value = low + ((high - low) * random.nextDouble()).floor();
        }
        _apply(json, field, value);
      }
      try {
        decodeBackup(jsonBytes(json));
      } on Failure {
        continue; // Two picks that do not go together.
      }
      await run(json, zones.values.elementAt(seed % 2), 'seed $seed');
      restored++;
    }
    expect(restored, greaterThan(100), reason: 'most mixes must get through');
  });

  test('just past each bound is refused', () {
    for (final (list, key, value) in <(String, String, Object)>[
      ('', 'exportedAt', _maxInstant + 1),
      ('', 'planAnsweredAt', _minInstant - 1),
      ('tasks', 'createdAt', _minInstant - 1),
      ('tasks', 'deadlineDate', '0001-12-31'),
      ('tasks', 'deadlineDate', '9999-01-01'),
      ('availabilityExceptions', 'date', '9999-01-01'),
      ('milestones', 'sortOrder', AppLimits.backupMaxCount + 1),
      ('studySessions', 'plannedEnd', _maxInstant + 1),
      ('studySessions', 'startedAt', _minInstant - 1),
      ('studySessions', 'accumulatedSeconds', AppLimits.backupMaxSeconds + 1),
      ('studySessions', 'actualMinutes', AppLimits.backupMaxMinutes + 1),
      ('studySessions', 'actualMinutes', 9223372036854775807),
      ('settings', 'onboardingCompletedAt', -_maxInstant - 1),
      (
        'estimateCalibration',
        'dismissedAtQualifyingCount',
        AppLimits.backupMaxCount + 1,
      ),
    ]) {
      final json = _base();
      if (list.isEmpty) {
        json[key] = value;
      } else if (list == 'settings') {
        (json[list] as Json)[key] = value;
      } else {
        rowOf(json, list)[key] = value;
      }
      expect(
        failureOf(jsonBytes(json)).code,
        'SEM-BACKUP-013',
        reason: '$list.$key = $value',
      );
    }
  });

  test('a planned session over 2 days is refused, 2 days is not', () {
    final json = _base();
    final row = rowOf(json, 'studySessions');
    row['plannedEnd'] = (row['plannedStart'] as int) + _longest;
    expect(() => decodeBackup(jsonBytes(json)), returnsNormally);
    row['plannedEnd'] = (row['plannedStart'] as int) + _longest + 1;
    expect(failureOf(jsonBytes(json)).code, 'SEM-BACKUP-013');
  });

  test('an id that breaks a route or an insert is refused', () {
    for (final id in ['new', 'x\ud800', 'x\udc00']) {
      final json = _base();
      rowOf(json, 'subjects')['id'] = id;
      for (final task in (json['tasks'] as List).cast<Json>()) {
        task['subjectId'] = id;
      }
      expect(
        failureOf(textBytes(jsonEncode(json))).code,
        'SEM-BACKUP-013',
        reason: id.codeUnits.toString(),
      );
    }
  });

  test('the database would not keep half a surrogate pair', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final row = await db
        .customSelect(
          'SELECT ?1 AS t',
          variables: [Variable.withString('a\ud800b')],
        )
        .getSingle();
    expect(row.read<String>('t'), isNot('a\ud800b'));
  });

  test('a whole surrogate pair is kept', () {
    final json = _base();
    rowOf(json, 'tasks')['title'] = '\u{1F4DA}';
    expect(decodeBackup(jsonBytes(json)).tasks, isNotEmpty);
  });

  test('half a surrogate pair is refused in every text', () {
    for (final (list, key) in [
      ('subjects', 'name'),
      ('subjects', 'courseCode'),
      ('tasks', 'title'),
      ('tasks', 'description'),
      ('milestones', 'title'),
      ('availabilityExceptions', 'note'),
      ('studySessions', 'reasons'),
    ]) {
      final json = _base();
      rowOf(json, list)[key] = 'a\ud800b';
      expect(
        failureOf(textBytes(jsonEncode(json))).code,
        'SEM-BACKUP-013',
        reason: '$list.$key',
      );
    }
  });
}
