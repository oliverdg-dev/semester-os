import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('the engine imports no Flutter, Drift or platform packages', () {
    final forbidden = RegExp(
      r'''^\s*(import|export)\s+['"](package:(flutter|drift|sqlite3|path_provider)[/:]|dart:ui)''',
      multiLine: true,
    );
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        if (forbidden.hasMatch(entity.readAsStringSync())) {
          offenders.add(entity.path);
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test('the engine never reads the clock or the host time zone', () {
    // plan() takes `now` and a ZoneConverter as input (SCHEDULING_ALGORITHM §1);
    // local DateTime values would make results depend on the host zone.
    final hostDependent = RegExp(
      r'DateTime\.now\(|(?<![A-Za-z])DateTime\(|\.toLocal\(|\.timeZoneName|'
      r'Stopwatch|DateTime\.fromMillisecondsSinceEpoch\((?![^;]*isUtc: true)',
    );
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        final source = entity.readAsStringSync().replaceAll(
          RegExp(r'^\s*///.*$', multiLine: true),
          '',
        );
        if (hostDependent.hasMatch(source)) offenders.add(entity.path);
      }
    }
    expect(offenders, isEmpty);
  });

  test('pubspec declares no Flutter dependency', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      pubspec.contains(RegExp(r'^\s+(flutter|sdk: flutter)', multiLine: true)),
      isFalse,
    );
  });
}
