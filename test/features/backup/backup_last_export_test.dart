import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';

void main() {
  final clock = Clock.fixed(DateTime.utc(2026, 10, 12, 1));

  test('the saved date survives a restart and touches nothing else', () async {
    final dir = Directory.systemTemp.createTempSync('semesteros_backup');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/app.sqlite');
    var db = AppDatabase.file(file);
    var backup = BackupRepository(db, clock: clock);
    expect(await backup.watchLastExport().first, isNull);
    Future<List<Map<String, Object?>>> rows(String table) async => [
      for (final r in await db.customSelect('SELECT * FROM $table').get())
        {...r.data}..remove('last_successful_export_at'),
    ];
    final settings = await rows('settings');
    final version = await rows('data_version');

    await backup.markExported(1234);
    expect(await rows('settings'), settings);
    expect(await rows('data_version'), version);
    await db.close();

    db = AppDatabase.file(file);
    addTearDown(db.close);
    backup = BackupRepository(db, clock: clock);
    expect(await backup.watchLastExport().first, 1234);
  });

  test('a missing settings row is a failure, not silence', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    await db.customStatement('DELETE FROM settings');
    final backup = BackupRepository(db, clock: clock);
    await expectLater(backup.markExported(1), throwsA(isA<NotFoundFailure>()));
  });

  test('export says when it read, and encodes on another isolate', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    int? readAt;
    final bytes = await BackupRepository(
      db,
      clock: clock,
    ).export(onRead: (at) => readAt = at);
    expect(readAt, clock.now().millisecondsSinceEpoch);
    expect(decodeBackup(bytes).exportedAt, readAt);
  });

  test('the production encoder leaves the screen free meanwhile', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final document = await BackupRepository(db, clock: clock).read();
    var ran = false;
    Timer.run(() => ran = true);
    final bytes = await encodeBackupInIsolate(document);
    expect(ran, isTrue, reason: 'an event ran while it encoded');
    expect(decodeBackup(bytes), document);
  });

  test('a refusal comes back from the isolate as SEM-BACKUP-020', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    // The database takes this id; an import does not.
    await db
        .into(db.subjects)
        .insert(
          SubjectsCompanion.insert(
            id: 'new',
            name: 'x',
            colorIndex: 0,
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await expectLater(
      BackupRepository(db, clock: clock).export(),
      throwsA(isA<BackupExportFailure>()),
    );
  });
}
