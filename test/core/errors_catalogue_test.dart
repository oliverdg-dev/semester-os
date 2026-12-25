import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/validation.dart';
import 'package:semester_os/core/errors/failure.dart';

/// The rows of docs/ERRORS.md: code -> (where, user message cell).
Map<String, List<String>> errorRows() {
  final rows = <String, List<String>>{};
  for (final line in File('docs/ERRORS.md').readAsLinesSync()) {
    final cells = line.split('|').map((c) => c.trim()).toList();
    // | code | where | message | cause | fix |  -> 7 cells with the outer empties
    if (cells.length >= 6 && RegExp(r'^SEM-[A-Z]+-\d{3}$').hasMatch(cells[1])) {
      rows[cells[1]] = cells.sublist(2, cells.length - 1);
    }
  }
  return rows;
}

/// The instance field declarations of every class in [source] (or of the class
/// [only]), whatever their type, without initializers.
List<String> fieldsOf(String source, {String? only}) {
  // Comments go and strings empty out, so their brackets and `;` do not count.
  final code = source.replaceAllMapped(
    RegExp(r'''//.*|/\*[\s\S]*?\*/|'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"'''),
    (m) => m[0]!.startsWith('/') ? '' : "''",
  );
  final fields = <String>[];
  for (final type in RegExp(r'\bclass (\w+)[^{;]*\{').allMatches(code)) {
    final name = type[1]!;
    if (only != null && name != only) continue;
    // Members end at a `;` or a closing brace directly in the class body.
    var depth = 0;
    var start = type.end;
    int? equals;
    for (var i = type.end; depth >= 0; i++) {
      final c = code[i];
      if ('([{'.contains(c)) depth++;
      if (')]}'.contains(c)) depth--;
      if (depth == 0 && c == '=') equals ??= i;
      final block = c == '}' && depth == 0 && equals == null;
      if (!block && !(c == ';' && depth == 0)) continue;
      final arrow = equals != null && code[equals + 1] == '>';
      final head = code
          .substring(start, equals ?? i)
          .replaceAll(RegExp(r'@\w+(\([^)]*\))?'), '')
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ');
      final member =
          block ||
          arrow ||
          head.endsWith(')') ||
          RegExp(r'^(static|const|factory) |\b(get|set|operator)\b')
              .hasMatch(head) ||
          RegExp('^$name\\b[.(]').hasMatch(head);
      if (!member) fields.add(head);
      start = i + 1;
      equals = null;
    }
  }
  return fields;
}

void main() {
  // Every Failure the app defines, with representative instances.
  final failures = <Failure>[
    const UnexpectedFailure(),
    const DatabaseCorruptFailure(),
    const DatabaseTooNewFailure(found: 2, supported: 1),
    const DatabaseWriteFailure(),
    const DatabaseRuntimeCorruptFailure(),
    const DatabaseRecoveryFailure(),
    const DatabaseUpgradeFailure(),
    const InvalidInputFailure([FieldIssue('title', IssueKind.required)]),
    const NotFoundFailure(),
    const LiveSessionExistsFailure(),
    const TaskHasLiveSessionFailure(),
    const SessionOverlapFailure(),
    const SessionOutsideStudyTimesFailure(),
    const SessionTransitionFailure(),
    const PlanChangedFailure(),
    const PlanTimePassedFailure(),
    const PlanGenerationFailure(),
    const ReminderScheduleFailure(),
    const BackupTooLargeFailure(),
    const BackupNotBackupFailure(),
    const BackupDamagedFailure(),
    const BackupNewerFailure(2),
    const BackupSubjectLinkFailure(),
    const BackupSessionLinkFailure(),
    const BackupMilestoneLinkFailure(),
    const BackupDuplicateFailure(),
    const BackupStudyTimeFailure(),
    const BackupLiveSessionsFailure(),
    const BackupTooLongFailure(),
    const BackupValueFailure(),
    const BackupExportFailure(),
    const BackupSaveFailure(),
    const BackupRestoreFailure(),
    const BackupOpenFailure(),
  ];

  final source = File('lib/core/errors/failure.dart').readAsStringSync();
  final declared = RegExp(r'final class (\w+) extends Failure')
      .allMatches(source)
      .map((m) => m.group(1)!)
      .toSet();

  test('every Failure subclass in failure.dart is listed in this test', () {
    expect(failures.map((f) => f.runtimeType.toString()).toSet(), declared);
  });

  test('every Failure class has a row in docs/ERRORS.md (by its code)', () {
    // Read the code straight from each class's source, so a class missing from
    // the list above still has to be documented.
    final rows = errorRows();
    for (final name in declared) {
      final body = RegExp(
        'final class $name extends Failure \\{(.*?)\\n\\}',
        dotAll: true,
      ).firstMatch(source)!.group(1)!;
      final code = RegExp(r"String get code\s*=>\s*'(SEM-[A-Z]+-\d{3})'")
          .firstMatch(body)
          ?.group(1);
      expect(code, isNotNull, reason: '$name declares a literal code');
      expect(
        rows,
        contains(code),
        reason: '$name ($code) needs an ERRORS.md row',
      );
    }
  });

  test('every failure code has a row in docs/ERRORS.md', () {
    final doc = File('docs/ERRORS.md').readAsStringSync();
    for (final f in failures) {
      expect(doc, contains('| ${f.code} |'), reason: f.runtimeType.toString());
    }
  });

  test("each row's user message is the class's user message", () {
    final rows = errorRows();
    for (final f in failures) {
      // The one message with a number in it.
      final row = rows[f.code]![1].replaceAll('{n}', '2');
      expect(row, '"${f.userMessage}"', reason: '${f.runtimeType} (${f.code})');
    }
  });

  test('codes are unique and well-formed', () {
    final codes = failures.map((f) => f.code).toList();
    expect(codes.toSet(), hasLength(codes.length));
    for (final c in codes) {
      expect(c, matches(RegExp(r'^SEM-[A-Z]+-\d{3}$')));
    }
  });

  test('ERRORS.md lists each code once', () {
    final codes = [
      for (final line in File('docs/ERRORS.md').readAsLinesSync())
        ?RegExp(r'^\| (SEM-[A-Z]+-\d{3}) \|').firstMatch(line)?.group(1),
    ];
    expect(codes.toSet(), hasLength(codes.length));
  });

  test('a failure shows as its type and code, never its data', () {
    expect(
      const InvalidInputFailure([FieldIssue('title', IssueKind.required)])
          .toString(),
      'InvalidInputFailure(SEM-DATA-001)',
    );
  });

  // Diagnostics and `toString` keep no user text (ARCHITECTURE §10). Before
  // adding a field here, check that it cannot hold any: `message` is only ever
  // the app's own copy.
  test('no Failure has a field that could hold what the student typed', () {
    expect(
      fieldsOf(source),
      unorderedEquals([
        'final int found',
        'final int supported',
        'final bool diskFull',
        'final List<FieldIssue> issues',
        'final String? message',
        'final String? liveSessionId',
        'final String? otherSessionId',
        'final int format',
      ]),
    );
    for (final f in failures) {
      expect('$f', '${f.runtimeType}(${f.code})');
    }
  });

  // What InvalidInputFailure.issues holds.
  test('no FieldIssue field could hold what the student typed', () {
    final validation = File('lib/core/domain/validation.dart')
        .readAsStringSync();
    expect(
      fieldsOf(validation, only: 'FieldIssue'),
      unorderedEquals([
        'final String field',
        'final IssueKind kind',
        'final int? limit',
      ]),
    );
  });

  // The two tests above are only as good as this reading of the source.
  test('every shape of instance field is read, and nothing else', () {
    expect(
      fieldsOf('''
final class A extends B {
  const A(this.one, {this.two}) : assert(one != '{');
  A.named() : one = 1;
  static const x = 1;
  static final y = <String>[];
  // final int commented;
  @override
  String get code => 'a;b {';
  set value(int v) {}
  bool operator ==(Object other) => other is A;
  String toString() {
    return '';
  }

  final Map<String, String>? values;
  final (String, String)? pair;
  String? loose;
  var untyped;
  late final String later = compute(() => 1);
  final String a, b;
  final list = <int>[];
}
'''),
      [
        'final Map<String, String>? values',
        'final (String, String)? pair',
        'String? loose',
        'var untyped',
        'late final String later',
        'final String a, b',
        'final list',
      ],
    );
  });
}
