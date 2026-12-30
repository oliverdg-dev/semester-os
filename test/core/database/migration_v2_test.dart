import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/dev/seed_semester.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../drift/app_database/generated/schema_v1.dart' as v1;

/// Schema 1 to 2 on real files (ARCHITECTURE §10): only additions, all or
/// nothing, a backup first.

const _v1Tables = [
  'subjects',
  'tasks',
  'milestones',
  'availability',
  'availability_exceptions',
  'study_sessions',
  'settings',
  'estimate_calibration',
  'data_version',
];

/// An empty version 1 schema (tables, indexes, triggers) built from the
/// committed snapshot, with the two singleton rows.
Future<void> writeV1(String path) async {
  final db = v1.DatabaseAtV1(NativeDatabase(File(path)));
  await db.customSelect('SELECT 1').get();
  await db.customStatement('INSERT INTO settings (updated_at) VALUES (1)');
  await db.customStatement('INSERT INTO data_version DEFAULT VALUES');
  await db.close();
}

/// Fills every table of the version 1 file at [path] with the seed semester
/// plus the rows the seed has none of.
Future<void> seedV1(String path) async {
  final source = AppDatabase.memory();
  await SeedSemester.load(source);
  final rows = <String, List<Map<String, Object?>>>{};
  for (final table in _v1Tables) {
    rows[table] = [
      for (final r in await source.customSelect('SELECT * FROM $table').get())
        Map.of(r.data)..remove('reasons'),
    ];
  }
  await source.close();

  final file = sqlite3.open(path);
  // The triggers would count these inserts; the stored counter is replaced
  // last.
  for (final table in _v1Tables) {
    if (rows[table]!.isEmpty) continue;
    file.execute('DELETE FROM $table');
    for (final row in rows[table]!) {
      file.execute(
        'INSERT INTO $table (${row.keys.join(', ')}) '
        'VALUES (${List.filled(row.length, '?').join(', ')})',
        row.values.toList(),
      );
    }
  }
  void addIfEmpty(String table, String sql) {
    if (file.select('SELECT 1 FROM $table LIMIT 1').isEmpty) file.execute(sql);
  }

  addIfEmpty(
    'availability',
    'INSERT INTO availability (id, day_of_week, start_minute, end_minute, '
        "created_at, updated_at) VALUES ('w', 1, 540, 720, 1, 1)",
  );
  addIfEmpty(
    'availability_exceptions',
    'INSERT INTO availability_exceptions (id, date, start_minute, end_minute, '
        "note, created_at, updated_at) VALUES ('e', '2026-10-15', 1, 2, 'n', "
        '1, 1)',
  );
  addIfEmpty(
    'estimate_calibration',
    "INSERT INTO estimate_calibration VALUES ('exam', 5, 2)",
  );
  file.close();
}

/// Every row of the version 1 tables, the added column left out.
Map<String, List<Map<String, Object?>>> dump(String path) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return {
      for (final table in _v1Tables)
        table: [
          for (final r in db.select('SELECT * FROM $table ORDER BY 1'))
            Map<String, Object?>.of(r)..remove('reasons'),
        ],
    };
  } finally {
    db.close();
  }
}

T _read<T>(String path, T Function(Database db) body) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return body(db);
  } finally {
    db.close();
  }
}

int versionOf(String path) => _read(path, (db) => db.userVersion);

List<Object?> columnsOf(String path, String table) => _read(
  path,
  (db) => [
    for (final r in db.select('PRAGMA table_info($table)'))
      '${r['name']} ${r['type']} ${r['notnull']} ${r['dflt_value']} ${r['pk']}',
  ],
);

Set<String> indexesAndTriggers(String path) => _read(
  path,
  (db) => {
    for (final r in db.select(
      "SELECT sql FROM sqlite_master WHERE type IN ('index', 'trigger') "
      'AND sql IS NOT NULL',
    ))
      (r['sql'] as String).replaceAll(RegExp(r'\s+'), ' '),
  },
);

void execute(String path, String sql) => sqlite3.open(path)
  ..execute(sql)
  ..close();

void main() {
  late Directory dir;
  late DbFiles files;
  late ErrorLog log;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('semesteros_migration');
    files = DbFiles(dir);
    log = ErrorLog();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// Opens through the app's path and closes again.
  Future<DatabaseOpenResult> open() async {
    final result = await openDatabaseSafely(files, log);
    await result.db?.close();
    return result;
  }

  void expectUpgraded() {
    expect(versionOf(files.dbPath), 2);
    expect(columnsOf(files.dbPath, 'study_sessions').last, contains('reasons'));
    expect(columnsOf(files.dbPath, 'attention_reasons'), hasLength(2));
  }

  void expectStillV1(Map<String, List<Map<String, Object?>>> before) {
    expect(versionOf(files.dbPath), 1);
    expect(dump(files.dbPath), before);
    expect(
      columnsOf(files.dbPath, 'study_sessions').join(),
      isNot(contains('reasons')),
    );
  }

  test(
    'a full version 1 file keeps every row, and is backed up first',
    () async {
      await writeV1(files.dbPath);
      await seedV1(files.dbPath);
      final before = dump(files.dbPath);
      for (final table in _v1Tables) {
        expect(before[table], isNotEmpty, reason: '$table has a row to lose');
      }

      final result = await open();
      expect(result.failure, isNull);
      expect(log.entries, isEmpty);
      expectUpgraded();
      expect(dump(files.dbPath), before);
      expect(versionOf(files.backupPath), 1);
      expect(dump(files.backupPath), before);
    },
  );

  test('an empty version 1 file upgrades', () async {
    await writeV1(files.dbPath);
    final before = dump(files.dbPath);
    expect((await open()).failure, isNull);
    expectUpgraded();
    expect(dump(files.dbPath), before);
  });

  test('a table-less version 1 file is created whole, once', () async {
    sqlite3.open(files.dbPath)
      ..userVersion = 1
      ..close();
    expect((await open()).failure, isNull);
    expect(log.entries, isEmpty);
    expectUpgraded();
    expect(dump(files.dbPath)['settings'], hasLength(1));
    expect(dump(files.dbPath)['data_version'], hasLength(1));
  });

  test(
    'rows that are only in an uncheckpointed -wal are upgraded too',
    () async {
      final source = '${dir.path}/source.db';
      await writeV1(source);
      final writer = sqlite3.open(source)
        ..execute('PRAGMA journal_mode = WAL')
        ..execute('PRAGMA wal_autocheckpoint = 0')
        ..execute(
          'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) '
          "VALUES ('t', 'only in wal', 'exam', '2026-10-20', 1, 60, 1, 1)",
        );
      File(source).copySync(files.dbPath);
      File('$source-wal').copySync(files.walPath);
      writer.close();
      expect(File(files.walPath).lengthSync(), greaterThan(0));

      expect((await open()).failure, isNull);
      expectUpgraded();
      expect(dump(files.dbPath)['tasks']!.single['title'], 'only in wal');
      expect(dump(files.backupPath)['tasks']!.single['title'], 'only in wal');
    },
  );

  test('a failure part-way leaves a usable version 1 file with SEM-DB-006, and '
      'the next start can finish', () async {
    await writeV1(files.dbPath);
    await seedV1(files.dbPath);
    // The column is added first; creating the table then fails.
    execute(files.dbPath, 'CREATE INDEX attention_reasons ON tasks(title)');
    final before = dump(files.dbPath);

    for (var start = 0; start < 2; start++) {
      final result = await openDatabaseSafely(files, log);
      expect(result.db, isNull);
      expect(result.failure, isA<DatabaseUpgradeFailure>());
      expect(result.canRestore, isFalse, reason: 'nothing to restore');
      expect(log.last?.code, 'SEM-DB-006');
      expectStillV1(before);
    }

    execute(files.dbPath, 'DROP INDEX attention_reasons');
    expect((await open()).failure, isNull);
    expectUpgraded();
    expect(dump(files.dbPath), before);
  });

  test('no backup, no upgrade', () async {
    await writeV1(files.dbPath);
    await seedV1(files.dbPath);
    final before = dump(files.dbPath);
    // The backup is written to this name first; a directory there fails it.
    final block = Directory('${files.backupPath}.tmp')..createSync();

    final result = await openDatabaseSafely(files, log);
    expect(result.db, isNull);
    expect(result.failure, isA<DatabaseUpgradeFailure>());
    expect(log.last?.code, 'SEM-DB-006');
    expectStillV1(before);
    expect(File(files.backupPath).existsSync(), isFalse);

    block.deleteSync();
    expect((await open()).failure, isNull);
    expectUpgraded();
  });

  test('opening an upgraded file again changes nothing', () async {
    await writeV1(files.dbPath);
    await seedV1(files.dbPath);
    await open();
    final after = dump(files.dbPath);
    final backup = File(files.backupPath).readAsBytesSync();

    expect((await open()).failure, isNull);
    expect(log.entries, isEmpty);
    expect(dump(files.dbPath), after);
    expect(File(files.backupPath).readAsBytesSync(), backup);
  });

  test('a restored version 1 backup is upgraded', () async {
    await writeV1(files.dbPath);
    await seedV1(files.dbPath);
    final before = dump(files.dbPath);
    files.createBackup();
    File(files.dbPath).writeAsStringSync('not a database ' * 100);
    expect((await open()).failure, isA<DatabaseCorruptFailure>());

    files.restoreFromBackup();
    expect(versionOf(files.dbPath), 1);
    expect((await open()).failure, isNull);
    expectUpgraded();
    expect(dump(files.dbPath), before);
  });

  test('indexes, triggers and columns match a fresh database', () async {
    await writeV1(files.dbPath);
    await open();
    final fresh = '${dir.path}/fresh.db';
    final db = AppDatabase(NativeDatabase(File(fresh)));
    await db.customSelect('SELECT 1').get();
    await db.close();

    expect(indexesAndTriggers(files.dbPath), indexesAndTriggers(fresh));
    expect(indexesAndTriggers(fresh), hasLength(greaterThan(15)));
    for (final table in [..._v1Tables, 'attention_reasons']) {
      expect(columnsOf(files.dbPath, table), columnsOf(fresh, table));
    }
  });

  test('an older app refuses the upgraded file with SEM-DB-002', () async {
    await writeV1(files.dbPath);
    await open();
    final older = DbFiles(dir, supportedSchemaVersion: 1);
    final result = await openDatabaseSafely(older, log);
    expect(result.db, isNull);
    expect(result.failure, isA<DatabaseTooNewFailure>());
    expect(versionOf(files.dbPath), 2, reason: 'left alone');
  });
}
