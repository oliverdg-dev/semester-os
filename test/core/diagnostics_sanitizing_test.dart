import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:drift/isolate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/dev/seed_semester.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/error_log_observer.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/failure_feedback.dart';
import 'package:semester_os/features/tasks/data/task_repository.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../support/diagnostics_checks.dart';

/// Nothing a student typed reaches diagnostics or the console
/// (ARCHITECTURE §10). Malformed backups:
/// test/features/backup/backup_diagnostics_test.dart.

const _title = 'Research summary';

final _input = TaskInput(
  title: _title,
  description: 'Chapters 1 to 7. Closed book.',
  type: TaskType.assignment,
  deadline: CivilDateTime(CivilDate(2026, 10, 30), 600),
  estimatedMinutes: 60,
);

typedef _Attempt = Future<void> Function(AppDatabase db);

Future<void> _rawInsert(
  AppDatabase db, {
  required String id,
  String? title = _title,
  String? subjectId,
  int estimate = 60,
}) => db.customStatement(
  'INSERT INTO tasks (id, subject_id, title, description, type, deadline_date, '
  'deadline_minute, estimated_minutes, created_at, updated_at) VALUES '
  "(?, ?, ?, ?, 'assignment', '2026-10-30', 600, ?, 0, 0)",
  [id, subjectId, title, _title, estimate],
);

TaskRepository _repository(AppDatabase db, {String Function()? ids}) =>
    TaskRepository(db, clock: const Clock(), ids: ids ?? () => 'fresh');

/// name: (the write that fails, whether it goes through a repository).
final _constraints = <String, (_Attempt, bool)>{
  'unique, through TaskRepository.create': (
    (db) => _repository(db, ids: () => SeedSemester.midterm).create(_input),
    true,
  ),
  'custom trigger message, through TaskRepository.create': (
    (db) async {
      await db.customStatement(
        'CREATE TRIGGER refuse BEFORE INSERT ON tasks BEGIN '
        "SELECT RAISE(ABORT, '$_title'); END",
      );
      await _repository(db).create(_input);
    },
    true,
  ),
  'unique, raw': ((db) => _rawInsert(db, id: SeedSemester.midterm), false),
  'check': ((db) => _rawInsert(db, id: 'a', estimate: 0), false),
  'not null': ((db) => _rawInsert(db, id: 'a', title: null), false),
  'foreign key': ((db) => _rawInsert(db, id: 'a', subjectId: _title), false),
};

class _Throws {
  _Throws(Object error) {
    throw error;
  }
}

/// Every frame is of `package:` or `dart:` code, never a file.
void _expectNoPaths(List<String> frames) {
  for (final frame in frames) {
    expect(
      frame,
      matches(RegExp(r'^(#\d+ .*\((package|dart):|(package|dart):)')),
    );
    expect(frame, isNot(contains('file:')));
    expect(frame, isNot(contains('/Users/')));
  }
}

Future<(Object, StackTrace)> _caught(Future<void> Function() body) async {
  try {
    await body();
  } on Object catch (error, stack) {
    return (error, stack);
  }
  fail('nothing was thrown');
}

/// [error] through every route into [log].
Future<void> _everyRoute(
  ErrorLog log,
  Object error,
  StackTrace stack, {
  required void Function(Object? forwarded) onForwarded,
}) async {
  log.record(error, stack);

  final container = ProviderContainer(
    retry: noRetry,
    observers: [ErrorLogObserver(log)],
  );
  final failing = FutureProvider<int>(
    (ref) async => Error.throwWithStackTrace(error, stack),
  );
  container.listen(failing, (_, _) {}, onError: (_, _) {});
  await pumpEventQueue();
  container.dispose();

  final flutterHandler = FlutterError.onError;
  final platformHandler = PlatformDispatcher.instance.onError;
  try {
    FlutterError.onError = (details) => onForwarded(details.exception);
    installGlobalErrorHandlers(log);
    FlutterError.onError!(FlutterErrorDetails(exception: error, stack: stack));
    expect(PlatformDispatcher.instance.onError!(error, stack), isTrue);
  } finally {
    FlutterError.onError = flutterHandler;
    PlatformDispatcher.instance.onError = platformHandler;
  }
}

void main() {
  for (final background in [false, true]) {
    final where = background ? 'background isolate' : 'in memory';
    for (final MapEntry(key: name, value: (attempt, repository))
        in _constraints.entries) {
      testWidgets('$name, $where: no user text in any route', (tester) async {
        final log = ErrorLog();
        late Set<String> corpus;
        await tester.runAsync(() async {
          driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
          final folder = Directory.systemTemp.createTempSync('semesteros_diag');
          addTearDown(() => folder.deleteSync(recursive: true));
          final db = background
              ? AppDatabase.file(File('${folder.path}/db'))
              : AppDatabase.memory();
          try {
            await seedWithAllUserText(db);
            corpus = await userText(db);
            var (error, stack) = await _caught(() => attempt(db));

            if (repository) {
              // What the screen gets, and what it records.
              expect(error, isA<DatabaseWriteFailure>());
              expect('$error', isNot(contains(_title)));
              recordFailure(log, error, stack);
              // The error the repository replaced, from the same write.
              (error, stack) = await _caught(
                () => _rawInsert(
                  db,
                  id: name.startsWith('unique') ? SeedSemester.midterm : 'a',
                ),
              );
            }
            // Proof the case means something: the raw text holds the title.
            expect('$error', contains(_title));
            expect(
              error,
              background ? isA<DriftRemoteException>() : isA<SqliteException>(),
            );

            final forwarded = <Object?>[];
            await _everyRoute(log, error, stack, onForwarded: forwarded.add);
            expect(forwarded, [same(error)], reason: 'debug forwards it');
          } finally {
            await db.close();
          }
        });
        expect(log.entries, hasLength(repository ? 5 : 4));
        expect(log.entries.every((e) => e.frames.isNotEmpty), isTrue);
        await expectNoUserText(tester, log, corpus);
      });
    }
  }

  group('stack frames', () {
    // Shaped like a frame of each format the filter keeps.
    const message =
        'Essay draft\n'
        '#0      Essay.draft (package:semester_os/x.dart:1:1)\n'
        'package:semester_os/y.dart 2:2  Wireframes.draft';

    void expectClean(Object error, StackTrace stack) {
      expect('$error', contains(message));
      for (final word in ['Essay', 'Wireframes']) {
        expect('$stack', isNot(contains(word)));
      }
      final entry = ErrorLog().record(error, stack);
      expect(entry.frames, isNotEmpty);
      expect(entry.format(), isNot(contains('Essay')));
      expect(entry.format(), isNot(contains('Wireframes')));
      _expectNoPaths(entry.frames);
    }

    test('a crafted message never becomes a frame: closure', () async {
      final (error, stack) = await _caught(() async {
        await null;
        [0].map<void>((_) => throw StateError(message)).toList();
      });
      expectClean(error, stack);
      // VM frames of closures are kept, spaces and all.
      expect(
        ErrorLog().record(error, stack).frames,
        contains(contains('<anonymous closure>')),
      );
    });

    test('a crafted message never becomes a frame: constructor', () async {
      final (error, stack) = await _caught(
        () async => _Throws(StateError(message)),
      );
      expectClean(error, stack);
    });

    test('a remote trace of the database isolate has no message', () async {
      final folder = Directory.systemTemp.createTempSync('semesteros_diag');
      addTearDown(() => folder.deleteSync(recursive: true));
      final db = AppDatabase.file(File('${folder.path}/db'));
      addTearDown(db.close);
      await db.customStatement(
        'CREATE TRIGGER refuse BEFORE INSERT ON tasks BEGIN '
        "SELECT RAISE(ABORT, '$message'); END",
      );
      final (error, stack) = await _caught(
        () => _rawInsert(db, id: 'a', title: 'x'),
      );
      expect(error, isA<DriftRemoteException>());
      final remote = (error as DriftRemoteException).remoteStackTrace;
      expect('$remote', contains('package:drift/'));
      expect('$remote', isNot(contains('Essay')));
      expectClean(error, stack);
    });

    test('a failed write on the app\'s own file database', () async {
      final folder = Directory.systemTemp.createTempSync('semesteros_diag');
      addTearDown(() => folder.deleteSync(recursive: true));
      final db = (await openDatabaseSafely(DbFiles(folder), ErrorLog())).db!;
      addTearDown(db.close);
      await seedWithAllUserText(db);
      final corpus = await userText(db);
      final (raw, rawStack) = await _caught(
        () => _rawInsert(db, id: SeedSemester.midterm),
      );
      final (wrapped, wrappedStack) = await _caught(
        () => _repository(db, ids: () => SeedSemester.midterm).create(_input),
      );
      expect(raw, isA<DriftRemoteException>());
      expect('$raw', contains(_title));
      expect(wrapped, isA<DatabaseWriteFailure>());

      final log = ErrorLog();
      for (final entry in [
        log.record(raw, rawStack),
        log.record(wrapped, wrappedStack),
      ]) {
        expect(entry.frames, isNotEmpty);
        expect(entry.frames.length, lessThanOrEqualTo(8));
        expect(userTextIn(entry.format(), corpus), isEmpty);
        _expectNoPaths(entry.frames);
      }
      // Drift's own frames come first; the app's caller is still there.
      expect(
        log.last!.frames,
        contains(contains('package:semester_os/features/tasks/')),
      );
    });

    List<String> framesOf(Iterable<String> lines) => ErrorLog()
        .record(StateError('x'), StackTrace.fromString(lines.join('\n')))
        .frames;

    test('both formats are kept', () {
      const real = [
        '#0      new Foo (package:semester_os/x.dart:1:21)',
        '#1      main.<anonymous closure> (package:semester_os/x.dart:3:28)',
        '#2      new Foo.<anonymous closure> (package:semester_os/x.dart:3)',
        '#3      List.forEach (dart:core-patch/growable_array.dart:428:8)',
        'package:drift/native.dart 434:30                  '
            '_NativeDelegate.runCustom.<fn>',
        'dart:async/future.dart 325:27  new Future.sync',
        'dart:async  _CustomZone.runUnary',
        'package:drift/native.dart 434  Sqlite3Delegate.==',
      ];
      expect(framesOf(real), real);
    });

    test('anything else is dropped', () {
      expect(
        framesOf(const [
          'Essay draft',
          '  Pick a topic',
          '#0      Calculus II',
          '<asynchronous suspension>',
          '===== asynchronous gap ===========================',
          'unparsed  Essay draft',
          // Text before or after a frame.
          'Essay #1      main (package:semester_os/x.dart:1:1)',
          '#1      main (package:semester_os/x.dart:1:1) Wireframes',
          'Essay package:semester_os/x.dart 1:1  main',
          'package:semester_os/x.dart 1:1  main Wireframes',
          'package:semester_os/x.dart 1:1 Essay',
          '#1      Essay draft (package:semester_os/x.dart:1:1)',
          // File paths hold the name of a person.
          '#2      main (file:///Users/reyes/x.dart:1:1)',
          '#3      main (/Users/reyes/x.dart:1:1)',
          'file:///Users/reyes/x.dart 1:1  main',
          '/Users/reyes/x.dart 1:1  main',
          'test/core/x_test.dart 1:1  main',
        ]),
        isEmpty,
      );
    });

    test('eight frames, and the app\'s own among them', () {
      String lib(int i) => 'package:drift/a.dart $i:1  drift$i';
      String app(int i) => 'package:semester_os/a.dart $i:1  app$i';
      final drift = List.generate(12, lib);
      final own = List.generate(6, app);
      expect(framesOf(drift), drift.sublist(0, 8));
      expect(framesOf([...own, ...drift]), [...own, ...drift.take(2)]);
      expect(framesOf([...drift.take(7), ...own]), [...drift.take(7), own[0]]);
      expect(framesOf([...drift, ...own]), [...drift.take(4), ...own.take(4)]);
      expect(framesOf([...drift, own[0]]), [...drift.take(4), own[0]]);
    });
  });

  test('a type name never carries a value', () async {
    final log = ErrorLog();
    for (final thrown in <Object>[
      _title,
      [_title],
      {_title: _title},
      (title: _title),
      Exception(_title),
      ArgumentError.value(_title),
      () => _title,
    ]) {
      final type = log.record(thrown).type.toLowerCase();
      expect(type, isNot(contains('research')), reason: type);
      expect(type, isNot(contains('summary')), reason: type);
    }
  });

  group('console', () {
    test('logging and the platform handler print nothing', () async {
      final printed = <String>[];
      final debug = debugPrint;
      final platform = PlatformDispatcher.instance.onError;
      final flutter = FlutterError.onError;
      try {
        debugPrint = (message, {wrapWidth}) => printed.add('$message');
        runZoned(
          () {
            installGlobalErrorHandlers(ErrorLog());
            PlatformDispatcher.instance.onError!(
              StateError(_title),
              StackTrace.current,
            );
          },
          zoneSpecification: ZoneSpecification(
            print: (_, _, _, line) => printed.add(line),
          ),
        );
      } finally {
        debugPrint = debug;
        PlatformDispatcher.instance.onError = platform;
        FlutterError.onError = flutter;
      }
      expect(printed, isEmpty);
    });

    test('no code of the app writes to the console', () {
      final writes = RegExp(
        r'\b(print|debugPrint\w*|debugDump\w*)\s*\(|dart:developer|'
        r'\b(stdout|stderr)\b|logStatements|debugLogDiagnostics|package:logging',
      );
      final found = [
        for (final root in ['lib', 'packages/semester_scheduler/lib'])
          for (final file in Directory(
            root,
          ).listSync(recursive: true).whereType<File>())
            if (file.path.endsWith('.dart'))
              for (final line in file.readAsLinesSync())
                if (writes.hasMatch(line)) '${file.path}: $line',
      ];
      expect(found, isEmpty);
    });
  });
}
