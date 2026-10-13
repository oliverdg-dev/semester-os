import 'dart:io';

import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';

/// Reads the `SchedulerConfig` table from docs/SCHEDULING_ALGORITHM.md §7.
Map<String, String> _documentedDefaults() {
  final doc = File('../../docs/SCHEDULING_ALGORITHM.md').readAsStringSync();
  final section = doc.split('## 7. Configuration').last.split('\n## ').first;
  final rows = <String, String>{};
  final rowPattern = RegExp(r'^\| `([^`]+)` \| ([^|]+) \|', multiLine: true);
  for (final match in rowPattern.allMatches(section)) {
    rows[match.group(1)!] = match.group(2)!.trim();
  }
  return rows;
}

/// The Notes column of the same table, by key.
Map<String, String> _documentedNotes() {
  final doc = File('../../docs/SCHEDULING_ALGORITHM.md').readAsStringSync();
  final section = doc.split('## 7. Configuration').last.split('\n## ').first;
  final rows = <String, String>{};
  final rowPattern = RegExp(
    r'^\| `([^`]+)` \| [^|]+ \|([^|]*)\|',
    multiLine: true,
  );
  for (final match in rowPattern.allMatches(section)) {
    rows[match.group(1)!] = match.group(2)!.trim();
  }
  return rows;
}

/// The field names declared in lib/src/scheduler_config.dart, as documented
/// keys (`weights.x` for the scoring weights).
Set<String> _declaredFields() {
  final source = File('lib/src/scheduler_config.dart').readAsStringSync();
  Set<String> fieldsOf(String className) {
    final start = source.indexOf('class $className');
    final end = source.indexOf('\n}\n', start);
    final body = source.substring(start, end);
    return {
      for (final m in RegExp(
        r'^  final [\w<>, ]+ (\w+);',
        multiLine: true,
      ).allMatches(body))
        m.group(1)!,
    };
  }

  return {
    for (final f in fieldsOf('ScoringWeights')) 'weights.$f',
    for (final f in fieldsOf('SchedulerConfig'))
      if (f != 'weights') f,
  };
}

Map<String, double> _parsePairs(String text) {
  final pairs = <String, double>{};
  for (final part in text.split(',')) {
    final bits = part.trim().split(RegExp(r'\s+'));
    pairs[bits.first] = double.parse(bits.last);
  }
  return pairs;
}

void main() {
  const config = SchedulerConfig();
  final documented = _documentedDefaults();

  test('the configuration table is present in the scheduling doc', () {
    expect(documented, isNotEmpty);
  });

  test('every documented key is a SchedulerConfig field and vice versa', () {
    // Add a field to SchedulerConfig, add its row to §7 and to this list.
    const configKeys = {
      'weights.urgency',
      'weights.priority',
      'weights.importance',
      'weights.pressure',
      'priorityValues',
      'typeImportance',
      'minSessionMinutes',
      'maxSessionsPerTaskPerDay',
      'defaultHorizonCapDays',
      'startRoundingMinutes',
      'overloadLookaheadDays',
      'deadlineSoonDays',
      'highImportanceThreshold',
      'termCapacityCapDays',
    };
    expect(documented.keys.toSet(), configKeys);
  });

  test('every field declared in the source is documented in section 7', () {
    // Parses the class bodies, so a field added without a doc row fails here
    // even if nobody remembers the key list above.
    expect(_declaredFields(), documented.keys.toSet());
  });

  test('every documented field has a default and an explanation', () {
    final notes = _documentedNotes();
    for (final key in documented.keys) {
      expect(documented[key], isNotEmpty, reason: '$key has no default');
      expect(notes[key], isNotEmpty, reason: '$key has no note');
    }
  });

  test('the §5 score formula uses the same weights as the §7 table', () {
    final doc = File('../../docs/SCHEDULING_ALGORITHM.md').readAsStringSync();
    final formula = RegExp(
      r'score = ([0-9.]+)·urgency \+ ([0-9.]+)·priority \+ '
      r'([0-9.]+)·importance \+ ([0-9.]+)·pressure',
    ).firstMatch(doc);
    expect(formula, isNotNull);
    expect(double.parse(formula!.group(1)!), config.weights.urgency);
    expect(double.parse(formula.group(2)!), config.weights.priority);
    expect(double.parse(formula.group(3)!), config.weights.importance);
    expect(double.parse(formula.group(4)!), config.weights.pressure);
  });

  test('scoring weights match the documented defaults', () {
    expect(
      config.weights.urgency,
      double.parse(documented['weights.urgency']!),
    );
    expect(
      config.weights.priority,
      double.parse(documented['weights.priority']!),
    );
    expect(
      config.weights.importance,
      double.parse(documented['weights.importance']!),
    );
    expect(
      config.weights.pressure,
      double.parse(documented['weights.pressure']!),
    );
  });

  test('weights sum to 1 so scores stay in [0, 1]', () {
    final w = config.weights;
    expect(
      w.urgency + w.priority + w.importance + w.pressure,
      closeTo(1.0, 1e-9),
    );
  });

  test('priority values match the documented defaults', () {
    final doc = _parsePairs(documented['priorityValues']!);
    for (final p in TaskPriority.values) {
      expect(config.priorityValues[p], doc[p.name], reason: p.name);
    }
  });

  test('type importance matches the documented defaults', () {
    final doc = _parsePairs(documented['typeImportance']!);
    for (final t in TaskType.values) {
      expect(config.typeImportance[t], doc[t.name], reason: t.name);
    }
  });

  test('integer limits match the documented defaults', () {
    expect(
      config.minSessionMinutes,
      int.parse(documented['minSessionMinutes']!),
    );
    expect(
      config.maxSessionsPerTaskPerDay,
      int.parse(documented['maxSessionsPerTaskPerDay']!),
    );
    expect(
      config.defaultHorizonCapDays,
      int.parse(documented['defaultHorizonCapDays']!),
    );
    expect(
      config.startRoundingMinutes,
      int.parse(documented['startRoundingMinutes']!),
    );
    expect(
      config.overloadLookaheadDays,
      int.parse(documented['overloadLookaheadDays']!),
    );
    expect(config.deadlineSoonDays, int.parse(documented['deadlineSoonDays']!));
    expect(
      config.termCapacityCapDays,
      int.parse(documented['termCapacityCapDays']!),
    );
  });

  test('the importance threshold matches the documented default', () {
    expect(
      config.highImportanceThreshold,
      double.parse(documented['highImportanceThreshold']!),
    );
  });
}
