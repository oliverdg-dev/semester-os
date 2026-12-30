import 'dart:io';

import 'package:test/test.dart';

/// Every tunable lives in `SchedulerConfig` (and the user settings); no other
/// file under lib/ may hide a threshold, weight or limit in a bare number
/// (SCHEDULING_ALGORITHM §7). This scan finds numeric literals in code (not in
/// comments or strings) and fails on any that is not
///
/// - 0, 1 or 2 (identity, increments, halving, `-1` and the like),
/// - part of a named constant declaration (`const int name = ...;`), or
/// - listed below with the reason it is a fact, not a tunable.
///
/// `scheduler_config.dart` is skipped: it is where the defaults are declared.
const _allowed = <String, Map<String, String>>{
  'civil_time.dart': {
    '1': 'unit',
    '4': 'leap-year rule',
    '12': 'months in a year',
    '29': 'days in February of a leap year',
    '28': 'days in February',
    '30': 'days in a 30-day month',
    '31': 'days in a 31-day month',
    '100': 'leap-year rule',
    '400': 'leap-year rule',
    '6': 'April, June, September and November have 30 days',
    '9': 'April, June, September and November have 30 days',
    '11': 'April, June, September and November have 30 days',
    '9999': 'last supported year',
    '60': 'minutes in an hour',
    '24': 'hours in a day',
  },
  'inputs.dart': {
    '7': 'ISO weekdays are 1..7',
    '100': 'a grade weight is a percentage',
  },
  'zone_converter.dart': {'60': 'minutes in an hour'},
  'scoring.dart': {
    '100': 'a grade weight is a percentage',
    '1e9': 'the comparison grid for scores (documented in SCHEDULING §5)',
  },
};

final _literal = RegExp(r'(?<![\w.$])(\d+(?:\.\d+)?(?:e\d+)?)(?![\w.]*\w)');
final _namedConstant = RegExp(r'^\s*(?:static\s+)?const\s+(?:\w+\s+)?\w+\s*=');

/// [source] with comments and string literals blanked out, line by line.
List<String> codeLines(String source) {
  final out = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    if (source.startsWith('//', i)) {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
    } else if (source.startsWith('/*', i)) {
      final end = source.indexOf('*/', i + 2);
      final stop = end == -1 ? source.length : end + 2;
      out.write('\n' * '\n'.allMatches(source.substring(i, stop)).length);
      i = stop;
    } else if (c == "'" || c == '"') {
      final triple = source.startsWith(c * 3, i);
      final close = triple ? c * 3 : c;
      var j = i + close.length;
      while (j < source.length && !source.startsWith(close, j)) {
        j += source[j] == r'\' ? 2 : 1;
      }
      final stop = (j + close.length).clamp(0, source.length);
      out.write('\n' * '\n'.allMatches(source.substring(i, stop)).length);
      out.write('""');
      i = stop;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString().split('\n');
}

/// Numeric literals in [source] that are neither trivial, in a named constant
/// nor allowed for [file]; each as `line N: literal`.
List<String> magicNumbers(String source, {String file = ''}) {
  final allowed = _allowed[file] ?? const {};
  final found = <String>[];
  final lines = codeLines(source);
  for (var n = 0; n < lines.length; n++) {
    final line = lines[n];
    if (_namedConstant.hasMatch(line)) continue;
    for (final m in _literal.allMatches(line)) {
      final text = m.group(1)!;
      if (text == '0' || text == '1' || text == '2') continue;
      if (text == '0.0' || text == '1.0') continue;
      if (allowed.containsKey(text)) continue;
      found.add('line ${n + 1}: $text');
    }
  }
  return found;
}

void main() {
  test('lib/ has no unexplained numeric literals', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final name = entity.uri.pathSegments.last;
      if (name == 'scheduler_config.dart') continue;
      for (final o in magicNumbers(entity.readAsStringSync(), file: name)) {
        offenders.add('$name $o');
      }
    }
    expect(offenders, isEmpty);
  });

  test('every allowlisted literal is still used (the list cannot rot)', () {
    for (final entry in _allowed.entries) {
      final source = File('lib/src/${entry.key}').readAsStringSync();
      final code = codeLines(source).join('\n');
      for (final literal in entry.value.keys) {
        expect(
          RegExp('(?<![\\w.])${RegExp.escape(literal)}(?![\\w.])')
              .hasMatch(code),
          isTrue,
          reason: '${entry.key}: $literal is allowlisted but unused',
        );
      }
    }
  });

  group('the scanner itself', () {
    test('flags a threshold hidden in a comparison', () {
      expect(magicNumbers('bool f(int x) => x > 15;'), ['line 1: 15']);
      expect(magicNumbers('final w = a * 0.4 + b;'), ['line 1: 0.4']);
      expect(magicNumbers('var n = 55;'), ['line 1: 55']);
    });

    test('flags a number inside a string interpolation-free expression '
        'but not in text or comments', () {
      expect(magicNumbers("final s = 'at most 15';"), isEmpty);
      expect(magicNumbers('// 15 minutes\nvar a = 0;'), isEmpty);
      expect(magicNumbers('/* 15\n 20 */ var a = 1;'), isEmpty);
    });

    test('allows trivial numbers and named constants', () {
      expect(
        magicNumbers('var a = x + 1; var b = y ~/ 2; var c = 0;'),
        isEmpty,
      );
      expect(magicNumbers('const int msPerMinute = 60 * 1000;'), isEmpty);
      expect(magicNumbers('static const limit = 15;'), isEmpty);
    });

    test('reports the right line after a multi-line string', () {
      expect(magicNumbers("var s = '''a\nb''';\nvar n = 9;"), ['line 3: 9']);
    });

    test('honours the per-file allowlist', () {
      expect(magicNumbers('var d = x > 7;', file: 'inputs.dart'), isEmpty);
      expect(magicNumbers('var d = x > 7;', file: 'planner.dart'), [
        'line 1: 7',
      ]);
    });
  });
}
