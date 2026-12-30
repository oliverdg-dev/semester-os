import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/failure_feedback.dart';
import 'package:semester_os/features/backup/application/backup_providers.dart';
import 'package:semester_os/features/backup/application/backup_service.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';
import 'package:semester_os/features/settings/presentation/settings_screen.dart';

import '../../support/diagnostics_checks.dart';
import '../../support/fake_backup_gateway.dart';
import '../../support/fake_zones.dart';
import '../../support/pump_app.dart';

/// Malformed backups built from the app's own export of the seed: the right
/// code is logged and nothing the student typed reaches diagnostics.

const _title = 'Read chapters 5 and 6';
const _other = 'Memory quiz';

typedef _Json = Map<String, dynamic>;
typedef _Corrupt = String Function(String exported);

_Json _row(_Json json, String key, String field, String value) =>
    (json[key] as List).cast<_Json>().singleWhere((r) => r[field] == value);

_Corrupt _edit(void Function(_Json json) change) => (exported) {
  final json = jsonDecode(exported) as _Json;
  change(json);
  return jsonEncode(json);
};

_Json _task(_Json json) => _row(json, 'tasks', 'title', _title);

/// name: (corruption, expected failure).
final _cases = <String, (_Corrupt, Failure)>{
  'cut off inside a title': (
    (s) => s.substring(0, s.indexOf(_title) + _title.length - 3),
    const BackupDamagedFailure(),
  ),
  'a bare quote breaks the JSON next to a title': (
    (s) => s.replaceFirst(_title, '$_title"oops'),
    const BackupDamagedFailure(),
  ),
  'a title replaced by a number': (
    _edit((j) {
      _task(j)
        ..['description'] = _title
        ..['title'] = 5;
    }),
    const BackupValueFailure(),
  ),
  'a title replaced by an object holding it': (
    _edit((j) => _task(j)['title'] = {'was': _title}),
    const BackupValueFailure(),
  ),
  'an unknown choice holding a title': (
    _edit((j) => _task(j)['type'] = _title),
    const BackupValueFailure(),
  ),
  'two tasks with a title as their id': (
    _edit((j) {
      _task(j)['id'] = _title;
      _row(j, 'tasks', 'title', _other)['id'] = _title;
    }),
    const BackupDuplicateFailure(),
  ),
  'a task linked to a subject that is a title': (
    _edit((j) => _task(j)['subjectId'] = _other),
    const BackupSubjectLinkFailure(),
  ),
  'a session linked to a task that is a title': (
    _edit(
      (j) =>
          (j['studySessions'] as List).cast<_Json>().first['taskId'] = _title,
    ),
    const BackupSessionLinkFailure(),
  ),
  'a milestone linked to a task that is a title': (
    _edit(
      (j) => (j['milestones'] as List).cast<_Json>().first['taskId'] = _title,
    ),
    const BackupMilestoneLinkFailure(),
  ),
  'a title over the length limit': (
    _edit((j) => _task(j)['title'] = '$_title ' * 20),
    const BackupTooLongFailure(),
  ),
  'half a surrogate pair in a title': (
    _edit((j) => _task(j)['title'] = '$_title \ud800'),
    const BackupValueFailure(),
  ),
  'a title as the schema version': (
    _edit((j) => j['schemaVersion'] = _title),
    const BackupNotBackupFailure(),
  ),
  'a title as the settings': (
    _edit((j) => j['settings'] = _title),
    const BackupDamagedFailure(),
  ),
  'not JSON, only a title': ((_) => _title, const BackupNotBackupFailure()),
};

/// The bytes the app's own "Back up now" hands to the save dialog.
Future<String> _export(AppDatabase db) async {
  final gateway = FakeBackupGateway();
  final service = BackupService(
    BackupRepository(db, clock: const Clock()),
    gateway,
    zone: manila(),
    log: ErrorLog(),
  );
  expect(await service.backUp(stillWanted: () => true), BackupOutcome.saved);
  return utf8.decode(gateway.calls.single.bytes);
}

/// The seeded database, its user text and its export.
Future<(AppDatabase, Set<String>, String)> _seeded(WidgetTester tester) async {
  final db = AppDatabase.memory();
  addTearDown(db.close);
  final (corpus, exported) = (await tester.runAsync(() async {
    await seedWithAllUserText(db);
    return (await userText(db), await _export(db));
  }))!;
  expect(exported, contains(_title));
  return (db, corpus, exported);
}

/// Taps "Restore from a backup" in the real app over [db], picking [file].
Future<ErrorLog> _restoreInApp(
  WidgetTester tester,
  AppDatabase db,
  String file, {
  bool confirm = false,
}) async {
  setWindowSize(tester, 400, 900);
  final log = ErrorLog();
  Future<void> frames() async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    await tester.tap(finder);
    await frames();
  }

  await tester.pumpWidget(
    AppHost(
      files: DbFiles(Directory.systemTemp),
      log: log,
      initial: DatabaseOpenResult.opened(db),
      overrides: [
        clockProvider.overrideWithValue(
          Clock.fixed(DateTime.utc(2026, 10, 12, 1)),
        ),
        zoneConverterProvider.overrideWithValue(manila()),
        backupFileGatewayProvider.overrideWithValue(
          FakeBackupGateway()..picked = utf8.encode(file),
        ),
        // An isolate never answers in a widget test.
        backupDecoderProvider.overrideWithValue(
          (path) async => decodeBackup(File(path).readAsBytesSync()),
        ),
      ],
    ),
  );
  await frames();
  await tester.tap(find.byTooltip('Settings').first);
  await frames();
  await tester.scrollUntilVisible(
    find.text(BackupCopy.title),
    200,
    scrollable: find
        .descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pump();
  await tester.tap(find.text(BackupCopy.title));
  await frames();
  await tap(find.text(BackupCopy.restore));
  if (confirm) {
    await tester.tap(find.text(BackupCopy.replace));
    await frames();
  }
  await tester.pumpWidget(const SizedBox());
  return log;
}

void main() {
  for (final MapEntry(key: name, value: (corrupt, expected))
      in _cases.entries) {
    testWidgets('$name: logs ${expected.code} and no user text', (
      tester,
    ) async {
      final (db, corpus, exported) = await _seeded(tester);
      final file = corrupt(exported);
      // The file really holds what the student typed.
      expect(userTextIn(file, corpus), isNotEmpty);

      final log = await _restoreInApp(tester, db, file);

      expect(log.entries.map((e) => e.code), [expected.code]);
      expect(log.last!.type, '${expected.runtimeType}');
      await expectNoUserText(tester, log, corpus);
    });
  }

  test('the parser error a broken file causes does quote its text', () {
    // What the codec swallows: without that, these cases prove nothing.
    expect(
      () => jsonDecode('{"title": "$_title"oops}'),
      throwsA(
        isA<FormatException>().having((e) => '$e', 'text', contains(_title)),
      ),
    );
  });

  testWidgets('a failed write of a good file logs SEM-BACKUP-014 only', (
    tester,
  ) async {
    final (db, corpus, exported) = await _seeded(tester);
    final raw = (await tester.runAsync(() async {
      await db.customStatement(
        'CREATE TRIGGER refuse BEFORE INSERT ON tasks BEGIN '
        "SELECT RAISE(ABORT, '$_title'); END",
      );
      try {
        await db.customStatement("INSERT INTO tasks (id) VALUES ('probe')");
      } on Object catch (error) {
        return '$error';
      }
      return '';
    }))!;
    expect(raw, contains(_title));

    final log = await _restoreInApp(tester, db, exported, confirm: true);

    expect(log.entries.map((e) => e.code), ['SEM-BACKUP-014']);
    await expectNoUserText(tester, log, corpus);
  });

  testWidgets('a failed export logs SEM-BACKUP-020 only', (tester) async {
    final (db, corpus, _) = await _seeded(tester);
    final log = ErrorLog();
    await tester.runAsync(() async {
      // A row the app itself never writes, so its export is refused.
      await db.customStatement(
        "UPDATE tasks SET id = 'new' WHERE id = "
        "'5eed0002-0000-4000-8000-000000000012'",
      );
      try {
        await _export(db);
        fail('exported');
      } on Failure catch (failure, stack) {
        recordFailure(log, failure, stack);
      }
    });
    expect(log.entries.map((e) => e.code), ['SEM-BACKUP-020']);
    await expectNoUserText(tester, log, corpus);
  });

  testWidgets('the real decoder isolate refuses every case the same way', (
    tester,
  ) async {
    final (_, corpus, exported) = await _seeded(tester);
    final log = ErrorLog();
    await tester.runAsync(() async {
      final folder = Directory.systemTemp.createTempSync('semesteros_diag');
      addTearDown(() => folder.deleteSync(recursive: true));
      for (final (corrupt, expected) in _cases.values) {
        final file = File('${folder.path}/$_title.json')
          ..writeAsStringSync(corrupt(exported));
        try {
          await decodeBackupInIsolate(file.path);
          fail('accepted');
        } on Failure catch (failure, stack) {
          expect(failure.code, expected.code);
          log.record(failure, stack);
        }
      }
      // A path holding a title that cannot be read.
      try {
        await decodeBackupInIsolate('${folder.path}/missing/$_title.json');
        fail('accepted');
      } on Failure catch (failure, stack) {
        expect(failure.code, 'SEM-BACKUP-015');
        log.record(failure, stack);
      }
    });
    await expectNoUserText(tester, log, corpus);
  });
}
