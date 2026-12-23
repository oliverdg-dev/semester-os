import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/db_fixtures.dart';

void main() {
  late Directory dir;
  late DbFiles files;
  late ErrorLog log;
  final openDbs = <AppDatabase>[];

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('semesteros_boot');
    files = DbFiles(dir);
    log = ErrorLog();
  });
  tearDown(() async {
    for (final db in openDbs) {
      await db.close().catchError((Object _) {});
    }
    openDbs.clear();
    dir.deleteSync(recursive: true);
  });

  Future<DatabaseOpenResult> open({
    DbFiles? withFiles,
    AppDatabase Function(File)? openFile,
  }) async {
    final result = await openDatabaseSafely(
      withFiles ?? files,
      log,
      openFile: openFile ?? AppDatabase.file,
    );
    if (result.db != null) openDbs.add(result.db!);
    return result;
  }

  group('openDatabaseSafely', () {
    test(
      'a missing file opens a fresh database with its singleton rows',
      () async {
        final result = await open();
        expect(result.failure, isNull);
        final row = await result.db!
            .customSelect('SELECT count(*) AS n FROM settings')
            .getSingle();
        expect(row.read<int>('n'), 1);
        expect(log.entries, isEmpty);
      },
    );

    test(
      'an uncheckpointed-WAL database opens and its rows are visible',
      () async {
        createUncheckpointedWalDb(
          files.dbPath,
          scratchDir: dir.path,
          rows: 4,
          schemaTables: true,
        );
        final result = await open();
        expect(result.failure, isNull);
        final row = await result.db!
            .customSelect('SELECT count(*) AS n FROM t')
            .getSingle();
        expect(row.read<int>('n'), 4);
      },
    );

    test('a header-valid corrupt file is refused with SEM-DB-001', () async {
      createHealthyDb(files.dbPath, rows: 300);
      corruptAfterHeader(files.dbPath);
      final result = await open();
      expect(result.db, isNull);
      expect(result.failure, isA<DatabaseCorruptFailure>());
      expect(result.canRestore, isFalse);
      expect(log.last?.code, 'SEM-DB-001');
    });

    test(
      'a newer user_version is refused with SEM-DB-002 and both versions',
      () async {
        createHealthyDb(files.dbPath, version: 7);
        final result = await open();
        final failure = result.failure! as DatabaseTooNewFailure;
        expect(
          (failure.found, failure.supported),
          (7, AppDatabase.currentSchemaVersion),
        );
        expect(log.last?.code, 'SEM-DB-002');
      },
    );

    test('a header-valid file with only index damage is refused (quick_check rows)', () async {
      corruptIndexOnly(files.dbPath);
      final result = await open();
      expect(result.failure, isA<DatabaseCorruptFailure>());
      expect(log.last?.code, 'SEM-DB-001');
    });

    test('a refusal reports whether a usable backup exists', () async {
      createHealthyDb(files.backupPath, rows: 2);
      File(files.dbPath).writeAsStringSync('not a database' * 500);
      final result = await open();
      expect(result.failure, isA<DatabaseCorruptFailure>());
      expect(result.canRestore, isTrue);
    });

    test(
      'a -wal left without its database file is refused, not replayed',
      () async {
        createUncheckpointedWalDb(files.dbPath, scratchDir: dir.path);
        File(files.dbPath).deleteSync();
        final result = await open();
        expect(result.failure, isA<DatabaseCorruptFailure>());
        expect(File(files.dbPath).existsSync(), isFalse);
      },
    );

    test(
      'a database the engine cannot open after the guard passes is refused',
      () async {
        createHealthyDb(
          files.dbPath,
          version: AppDatabase.currentSchemaVersion,
        );
        final result = await open(
          openFile: (_) => AppDatabase(
            NativeDatabase.memory(
              setup: (_) => throw StateError('engine refuses to start'),
            ),
          ),
        );
        expect(result.failure, isA<DatabaseCorruptFailure>());
      },
    );

    test(
      'an older schema version is backed up with VACUUM INTO before opening',
      () async {
        createHealthyDb(files.dbPath, rows: 3, schemaTables: true);
        final result = await open();
        expect(result.failure, isNull);
        expect(File(files.backupPath).existsSync(), isTrue);
        expect(rowCount(files.backupPath), 3);
      },
    );

    test(
      'no backup is made for a current-version or brand-new database',
      () async {
        createHealthyDb(
          files.dbPath,
          version: AppDatabase.currentSchemaVersion,
          schemaTables: true,
        );
        await open();
        expect(File(files.backupPath).existsSync(), isFalse);
        await openDbs.removeLast().close();
        File(files.dbPath).deleteSync();
        await open();
        expect(File(files.backupPath).existsSync(), isFalse);
      },
    );
  });

  test('only a full disk is reported as one', () async {
    for (final (error, full) in [
      (
        const FileSystemException(
          'write',
          'x',
          OSError('No space left on device', 28),
        ),
        true,
      ),
      (
        SqliteException(
          extendedResultCode: 13,
          message: 'database or disk is full',
        ),
        true,
      ),
      (
        const FileSystemException(
          'write',
          'x',
          OSError('Permission denied', 13),
        ),
        false,
      ),
      (StateError('broken step'), false),
    ]) {
      createHealthyDb(files.dbPath, schemaTables: true);
      final result = await openDatabaseSafely(
        _FailingBackup(files.directory, error),
        log,
      );
      final failure = result.failure! as DatabaseUpgradeFailure;
      expect(failure.diskFull, full, reason: '$error');
      File(files.dbPath).deleteSync();
    }
  });

  group('AppHost', () {
    final key = GlobalKey();

    /// Pumps real asynchronous work (isolates, file IO) until [finder] shows.
    Future<void> settleUntil(WidgetTester tester, Finder finder) async {
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
        if (finder.evaluate().isNotEmpty) return;
      }
      fail('never found $finder');
    }

    Widget probeApp(BuildContext context) => MaterialApp(
      home: Scaffold(
        body: Consumer(
          builder: (context, ref, _) {
            ref.watch(appDatabaseProvider);
            return Text('app is running', key: key);
          },
        ),
      ),
    );

    Future<void> pumpHost(
      WidgetTester tester,
      DatabaseOpenResult initial, {
      WidgetBuilder appBuilder = _unusedApp,
      DbFiles? withFiles,
    }) async {
      await tester.pumpWidget(
        AppHost(
          files: withFiles ?? files,
          log: log,
          initial: initial,
          appBuilder: appBuilder == _unusedApp ? probeApp : appBuilder,
        ),
      );
      await tester.pump();
    }

    testWidgets('a healthy database shows the app', (tester) async {
      final initial = await tester.runAsync(open);
      await pumpHost(tester, initial!);
      expect(find.text('app is running'), findsOneWidget);
      expect(find.text('Start fresh'), findsNothing);
    });

    testWidgets(
      'a refused database shows recovery; Start fresh moves the files and opens a new database',
      (tester) async {
        createHealthyDb(files.dbPath, rows: 300);
        corruptAfterHeader(files.dbPath);
        File(files.walPath).writeAsStringSync('stale wal');
        File(files.shmPath).writeAsStringSync('stale shm');
        final initial = await tester.runAsync(open);
        await pumpHost(tester, initial!);

        expect(
          find.text("SemesterOS couldn't open your data safely."),
          findsOneWidget,
        );
        expect(find.text('Restore from a backup'), findsNothing);

        await tester.tap(find.text('Start fresh'));
        await settleUntil(tester, find.text('app is running'));

        // A fresh database exists, the three old files are kept under a stamp.
        final names = fileNames(dir);
        expect(names, contains('semesteros.db'));
        final stampedDb = names.firstWhere(
          (n) => RegExp(r'^semesteros\.\d{8}T\d{6}Z\.db$').hasMatch(n),
        );
        expect(names, containsAll(['$stampedDb-wal', '$stampedDb-shm']));
        expect(
          File(p.join(dir.path, '$stampedDb-wal')).readAsStringSync(),
          'stale wal',
        );
        final db = sqlite3.open(files.dbPath);
        addTearDown(db.close);
        expect(db.select('SELECT count(*) AS n FROM settings').first['n'], 1);
      },
    );

    testWidgets('a failed upgrade: Try again opens the data once it can', (
      tester,
    ) async {
      createHealthyDb(files.dbPath, schemaTables: true);
      final block = Directory('${files.backupPath}.tmp')..createSync();
      final initial = await tester.runAsync(open);
      expect(initial!.failure, isA<DatabaseUpgradeFailure>());
      await pumpHost(tester, initial);
      block.deleteSync();

      await tester.tap(find.text('Try again'));
      await settleUntil(tester, find.text('app is running'));
      expect(rowCount(files.dbPath), 3);
    });

    testWidgets('Restore from a backup installs it and opens the app on it', (
      tester,
    ) async {
      createHealthyDb(files.backupPath, rows: 5, schemaTables: true);
      File(files.dbPath).writeAsStringSync('junk' * 2000);
      final initial = await tester.runAsync(open);
      await pumpHost(tester, initial!);
      expect(find.text('Restore from a backup'), findsOneWidget);

      await tester.tap(find.text('Restore from a backup'));
      await settleUntil(tester, find.text('app is running'));

      expect(rowCount(files.dbPath), 5);
      expect(File(files.backupPath).existsSync(), isTrue);
      expect(
        fileNames(dir).where((n) => n.endsWith('Z.db')),
        hasLength(1),
        reason: 'the junk file is kept under a stamp',
      );
    });

    testWidgets(
      'a newer-version file (SEM-DB-002): Start fresh moves it aside and opens a new database',
      (tester) async {
        createHealthyDb(files.dbPath, rows: 3, version: 5);
        final initial = await tester.runAsync(open);
        expect(initial!.failure, isA<DatabaseTooNewFailure>());
        await pumpHost(tester, initial);
        expect(
          find.text('This data was made by a newer version of SemesterOS.'),
          findsOneWidget,
        );
        expect(find.text('Restore from a backup'), findsNothing);

        await tester.tap(find.text('Start fresh'));
        await settleUntil(tester, find.text('app is running'));

        final moved = fileNames(dir).firstWhere(
          (n) => RegExp(r'^semesteros\.\d{8}T\d{6}Z\.db$').hasMatch(n),
        );
        expect(rowCount(p.join(dir.path, moved)), 3);
        final db = sqlite3.open(files.dbPath);
        addTearDown(db.close);
        expect(db.select('SELECT count(*) AS n FROM settings').first['n'], 1);
      },
    );

    testWidgets(
      'a newer-version file (SEM-DB-002): Restore installs an older backup',
      (tester) async {
        createHealthyDb(files.dbPath, rows: 3, version: 5);
        createHealthyDb(files.backupPath, rows: 8, schemaTables: true);
        File(files.backupPath).setLastModifiedSync(DateTime(2020, 3, 6, 12));
        final initial = await tester.runAsync(open);
        expect(initial!.failure, isA<DatabaseTooNewFailure>());
        expect(initial.canRestore, isTrue);
        await pumpHost(tester, initial);
        // The guard's look at the backup did not touch its date.
        expect(
          find.text('Use the backup saved on this device on Fri 6 Mar 2020.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Restore from a backup'));
        await settleUntil(tester, find.text('app is running'));

        expect(rowCount(files.dbPath), 8);
        final moved = fileNames(dir).firstWhere(
          (n) => RegExp(r'^semesteros\.\d{8}T\d{6}Z\.db$').hasMatch(n),
        );
        expect(rowCount(p.join(dir.path, moved)), 3, reason: 'newer file kept');
      },
    );

    testWidgets(
      'Start fresh that cannot finish shows SEM-DB-005 and keeps every file',
      (tester) async {
        File(files.dbPath).writeAsStringSync('junk' * 2000);
        final failing = DbFiles(
          dir,
          rename: (_, _) => throw const FileSystemException('read-only'),
        );
        final initial = await tester.runAsync(() => open(withFiles: failing));
        await pumpHost(tester, initial!, withFiles: failing);

        await tester.tap(find.text('Start fresh'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Error code SEM-DB-005'), findsOneWidget);
        expect(find.text('app is running'), findsNothing);
        expect(File(files.dbPath).readAsStringSync(), 'junk' * 2000);
        expect(log.entries.map((e) => e.code), contains('SEM-APP-001'));
      },
    );

    group('runtime corruption routing', () {
      testWidgets('a corrupt-code error from a provider switches to recovery', (
        tester,
      ) async {
        final initial = await tester.runAsync(open);
        final failing = FutureProvider<int>(
          (ref) async => throw SqliteException(
            extendedResultCode: 11,
            message: 'database disk image is malformed: Thesis draft for Prof. Reyes',
          ),
        );
        await pumpHost(
          tester,
          initial!,
          appBuilder: (_) => MaterialApp(
            home: Consumer(
              builder: (context, ref, _) =>
                  Text('value ${ref.watch(failing).value}'),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(
          find.text("SemesterOS couldn't read your data safely."),
          findsOneWidget,
        );
        expect(find.text('Start fresh'), findsOneWidget);
        expect(log.last?.code, 'SEM-DB-004');
        expect(log.last?.format(), isNot(contains('Thesis')));
        await tester.tap(find.text('Show details'));
        await tester.pumpAndSettle();
        expect(find.text('Error code SEM-DB-004'), findsOneWidget);
      });

      testWidgets('an ordinary error does not leave the app', (tester) async {
        final initial = await tester.runAsync(open);
        final failing = FutureProvider<int>(
          (ref) async => throw StateError('not corruption'),
        );
        await pumpHost(
          tester,
          initial!,
          appBuilder: (_) => MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => Text(
                ref.watch(failing).hasError ? 'screen error' : 'loading',
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('screen error'), findsOneWidget);
        expect(find.text('Start fresh'), findsNothing);
        expect(log.last?.code, 'SEM-APP-001');
      });

      testWidgets(
        'after recovery the app runs again and a second corruption routes again',
        (tester) async {
          final initial = await tester.runAsync(open);
          var failNow = true;
          final flaky = FutureProvider<int>((ref) async {
            if (failNow) {
              throw SqliteException(extendedResultCode: 26, message: 'notadb');
            }
            return 1;
          });
          await pumpHost(
            tester,
            initial!,
            appBuilder: (_) => MaterialApp(
              home: Consumer(
                builder: (context, ref, _) =>
                    Text('value ${ref.watch(flaky).value}'),
              ),
            ),
          );
          await tester.pump();
          await tester.pump();
          expect(find.text('Start fresh'), findsOneWidget);

          failNow = false;
          await tester.tap(find.text('Start fresh'));
          await settleUntil(tester, find.text('value 1'));
          expect(log.runtimeFailure.value, isNull, reason: 'cleared on reopen');

          failNow = true;
          ProviderScope.containerOf(tester.element(find.text('value 1')))
              .invalidate(flaky);
          await tester.pump();
          await tester.pump();
          await tester.pump();
          expect(find.text('Start fresh'), findsOneWidget);
        },
      );

      testWidgets('a real corrupted file hit by a query reaches recovery', (
        tester,
      ) async {
        // Create the schema, close, then open through the guarded path: the
        // page cache is cold, so the corruption below is read from disk.
        final initial = await tester.runAsync(() async {
          final seed = AppDatabase.file(File(files.dbPath));
          await seed.customSelect('SELECT 1').get();
          await seed.close();
          return open();
        });
        expect(initial!.failure, isNull);
        corruptAfterHeader(files.dbPath);

        final taskCount = FutureProvider<int>((ref) async {
          final db = ref.watch(appDatabaseProvider);
          final rows = await db
              .customSelect('SELECT count(*) AS n FROM tasks')
              .get();
          return rows.first.read<int>('n');
        });
        await pumpHost(
          tester,
          initial,
          appBuilder: (_) => MaterialApp(
            home: Consumer(
              builder: (context, ref, _) =>
                  Text('count ${ref.watch(taskCount).value}'),
            ),
          ),
        );
        await settleUntil(
          tester,
          find.text("SemesterOS couldn't read your data safely."),
        );
        expect(log.last?.code, 'SEM-DB-004');
        expect(find.text('Start fresh'), findsOneWidget);
      });
    });
  });
}

Widget _unusedApp(BuildContext context) => const SizedBox();

class _FailingBackup extends DbFiles {
  _FailingBackup(super.directory, this.error);
  final Object error;
  @override
  bool createBackup() => throw error;
}
