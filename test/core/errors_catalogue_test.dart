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
}
