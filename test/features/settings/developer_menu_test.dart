import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/dev/dev_tools.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/settings_list.dart';
import 'package:semester_os/features/backup/application/backup_providers.dart';
import 'package:semester_os/features/backup/data/backup_file_gateway.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_screens.dart';
import 'package:semester_os/features/sessions/application/session_providers.dart';
import 'package:semester_os/features/settings/presentation/developer_screen.dart';
import 'package:semester_os/features/settings/presentation/settings_screen.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../fixtures/seed_semester.dart';
import '../../support/fake_backup_gateway.dart';
import '../../support/fake_reminder_scheduler.dart';
import '../../support/fake_zones.dart';
import '../../support/load_fonts.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Settings > Developer (UX_FLOWS §14), through `AppHost` on a database file.

/// A file database that answers on this isolate (a widget test cannot wait for
/// another one) and remembers that its close finished.
class _Db extends AppDatabase {
  _Db(File file)
    : super(
        DatabaseConnection(
          NativeDatabase(file),
          closeStreamsSynchronously: true,
        ),
      );

  bool closed = false;

  @override
  Future<void> close() async {
    await super.close();
    // A close that takes a while, so "did not wait" shows.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    closed = true;
  }
}

class _App {
  _App(this.tester) {
    dir = Directory.systemTemp.createTempSync('semesteros_dev');
  }

  final WidgetTester tester;
  late final Directory dir;
  final log = ErrorLog();
  final gateway = FakeBackupGateway();
  final reminders = FakeReminderScheduler(allowed: true);
  final opened = <_Db>[];

  /// Whether the database was closed when each file was moved.
  final closedAtMove = <bool>[];
  bool failMove = false;

  /// Notifications still pending as each file was moved.
  final pendingAtMove = <int>[];

  /// The next opens find the file unreadable.
  bool failOpen = false;

  /// SQL run on every database opened from now on.
  String? onOpen;

  late final files = DbFiles(
    dir,
    rename: (from, to) {
      closedAtMove.add(opened.isEmpty || opened.last.closed);
      pendingAtMove.add(reminders.pending.length);
      if (failMove) throw const FileSystemException('read-only');
      File(from).renameSync(to);
    },
  );

  _Db get db => opened.last;

  Future<DatabaseOpenResult> _open(DbFiles files, ErrorLog log) async {
    if (failOpen) {
      return const DatabaseOpenResult.failed(DatabaseCorruptFailure());
    }
    final result = await openDatabaseSafely(
      files,
      log,
      openFile: (file) {
        final db = _Db(file);
        opened.add(db);
        return db;
      },
    );
    if (onOpen case final sql?) await result.db!.customStatement(sql);
    return result;
  }

  /// [prepare] fills the database before the app starts. With no [now] the app
  /// reads the clock of the test's zone.
  Future<void> start({
    bool seed = true,
    Future<void> Function(AppDatabase db)? prepare,
    DateTime? now,
    List<Override> overrides = const [],
    double width = 400,
    double height = 900,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    setWindowSize(tester, width, height);
    final initial = (await tester.runAsync(() async {
      final result = await _open(files, log);
      final db = result.db!;
      if (seed) {
        await SeedSemester.load(db);
      } else {
        // An empty database past onboarding, so the app can be used.
        await db.customStatement(
          'UPDATE settings SET onboarding_completed_at = -1',
        );
      }
      await prepare?.call(db);
      return result;
    }))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        for (final db in opened) {
          await db.close();
        }
      });
      dir.deleteSync(recursive: true);
    });
    await tester.pumpWidget(
      AppHost(
        files: files,
        log: log,
        initial: initial,
        openDatabase: _open,
        reminders: reminders,
        overrides: [
          if (now != null) clockProvider.overrideWithValue(Clock.fixed(now)),
          zoneConverterProvider.overrideWithValue(manila()),
          backupFileGatewayProvider.overrideWithValue(gateway),
          ...overrides,
        ],
      ),
    );
    await frames();
  }

  /// Enough for database answers, also while a running session ticks.
  Future<void> frames() async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(SemesterOsApp)));

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await frames();
  }

  Future<void> openSettings() => tap(
    isIos
        ? find.bySemanticsLabel('Settings').first
        : find.byTooltip('Settings').first,
  );

  Future<void> _scroll(Finder finder, Type screen) async {
    await tester.scrollUntilVisible(
      finder,
      100,
      scrollable: find
          .descendant(
            of: find.byType(screen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(finder);
    await tester.pump();
  }

  Future<void> openMenu() async {
    await openSettings();
    final row = find.text(DeveloperCopy.title);
    await _scroll(row, SettingsScreen);
    await tap(row);
    expect(find.byType(DeveloperScreen), findsOneWidget);
  }

  Future<void> row(String title) async {
    await _scroll(find.text(title), DeveloperScreen);
    await tap(find.text(title));
  }

  Future<void> choose(String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pump();
    await tap(find.text(label));
  }

  /// The database files moved aside, oldest first.
  List<File> get movedAside => [
    for (final f in dir.listSync())
      if (f is File &&
          RegExp(r'semesteros\.\d{8}T\d{6}Z(-\d+)?\.db$').hasMatch(f.path))
        f,
  ]..sort((a, b) => a.path.compareTo(b.path));

  List<int> get bytes => File(files.dbPath).readAsBytesSync();

  /// Read with sqlite3 itself, not through the app.
  List<Map<String, Object?>> sql(String query, [String? path]) {
    final raw = sqlite3.open(path ?? files.dbPath, mode: OpenMode.readOnly);
    try {
      return [for (final r in raw.select(query)) Map.of(r)];
    } finally {
      raw.close();
    }
  }

  Object? value(String query) => sql(query).single.values.single;

  int count(String from) => value('SELECT count(*) FROM $from')! as int;
}

/// Every literal of the seed fixture, read from the file.
void _expectSeed(_App app) {
  expect(app.count('subjects WHERE deleted_at IS NULL'), SeedFacts.subjects);
  const live = 'tasks WHERE deleted_at IS NULL';
  expect(app.count(live), SeedFacts.liveTasks);
  expect(app.count("$live AND status <> 'completed'"), SeedFacts.openTasks);
  expect(app.count("$live AND status = 'completed'"), SeedFacts.completedTasks);
  expect(
    app.count('tasks WHERE deleted_at IS NOT NULL'),
    SeedFacts.deletedTasks,
  );
  expect(
    app.count('milestones WHERE deleted_at IS NULL'),
    SeedFacts.liveMilestones,
  );
  expect(
    app.count('milestones WHERE deleted_at IS NOT NULL'),
    SeedFacts.deletedMilestones,
  );
  expect(
    app.count('study_sessions WHERE deleted_at IS NULL'),
    SeedFacts.liveSessions,
  );
  expect(
    app.count('study_sessions WHERE deleted_at IS NOT NULL'),
    SeedFacts.deletedSessions,
  );
  Map<Object?, Object?> bySubject(String column, String where) => {
    for (final r in app.sql(
      'SELECT s.name AS n, $column AS v FROM tasks t '
      'JOIN subjects s ON s.id = t.subject_id '
      'WHERE t.deleted_at IS NULL $where GROUP BY s.name',
    ))
      r['n']: r['v'],
  };
  expect(bySubject('count(*)', ''), SeedFacts.tasksBySubject);
  const open = "AND t.status <> 'completed'";
  expect(bySubject('count(*)', open), SeedFacts.openBySubject);
  expect(
    bySubject("min(t.deadline_date || ' ' || t.deadline_minute)", open),
    SeedFacts.nextDeadlineBySubject,
  );
  final done = app.sql(
    'SELECT count(*) AS n, sum(actual_minutes) AS m FROM study_sessions '
    "WHERE task_id = '${SeedSemester.problemSet4}' AND deleted_at IS NULL",
  );
  expect(done.single['n'], SeedFacts.problemSet4Sessions);
  expect(done.single['m'], SeedFacts.problemSet4Minutes);
}

/// Opens the new-task form on the Tasks tab, types, and goes to Today.
Future<void> _leaveUnsavedForm(_App app) async {
  await goToTab(app.tester, 'Tasks');
  await openNewTaskForm(app.tester);
  await app.tester.enterText(find.byType(EditableText).first, 'Half typed');
  await app.frames();
  await goToTab(app.tester, 'Today');
}

/// The clock the test drives: [now] is what the app and the menu call real.
Future<void> _at(DateTime Function() now, Future<void> Function() body) =>
    withClock(Clock(now), body);

const _sunday = 'Sunday 20:00';

void main() {
  setUpAll(loadAppFonts);

  testWidgets('the Settings row opens the menu', (tester) async {
    final app = _App(tester);
    await app.start(now: SeedSemester.now);
    await app.openMenu();
    for (final title in [
      DeveloperCopy.seed,
      DeveloperCopy.reset,
      DeveloperCopy.clock,
      DeveloperCopy.recovery,
      DeveloperCopy.dump,
    ]) {
      await app._scroll(find.text(title), DeveloperScreen);
      expect(find.text(title), findsOneWidget);
    }
  }, variant: bothPlatforms);

  testWidgets('during onboarding the developer path leads nowhere', (
    tester,
  ) async {
    final app = _App(tester);
    await app.start(
      seed: false,
      prepare: (db) => db.customStatement(
        'UPDATE settings SET onboarding_completed_at = NULL',
      ),
      now: SeedSemester.now,
    );
    expect(find.byType(OnboardingWelcomeScreen), findsOneWidget);
    await tester.binding.handlePushRoute('/today/settings/developer');
    await app.frames();
    expect(find.byType(DeveloperScreen), findsNothing);
    expect(find.byType(OnboardingWelcomeScreen), findsOneWidget);
  });

  group('a notice is said once', () {
    /// Lets the snackbar go, then forces recovery and takes [button] there.
    Future<void> recoverWith(_App app, String button) async {
      await app.tester.pump(const Duration(seconds: 11));
      await app.frames();
      expect(find.byType(SnackBar), findsNothing);
      await app.openMenu();
      await app.row(DeveloperCopy.recovery);
      await app.choose(button);
      expect(find.byType(SemesterOsApp), findsOneWidget);
    }

    testWidgets('a seed is not announced again after recovery', (tester) async {
      final app = _App(tester);
      await app.start(seed: false, now: SeedSemester.now);
      await app.openMenu();
      await app.row(DeveloperCopy.seed);
      expect(find.text('Sample semester loaded'), findsOneWidget);
      await recoverWith(app, 'Start fresh');
      expect(find.text('Sample semester loaded'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a failed move is not announced again after recovery', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      app.failMove = true;
      await app.row(DeveloperCopy.reset);
      await app.choose(DeveloperCopy.resetConfirm);
      expect(find.textContaining('SEM-DB-005'), findsOneWidget);
      app.failMove = false;
      await recoverWith(app, 'Start fresh');
      expect(find.textContaining('SEM-DB-005'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('nor after Restore from a backup', (tester) async {
      final app = _App(tester);
      await app.start(seed: false, now: SeedSemester.now);
      await app.openMenu();
      await app.row(DeveloperCopy.seed);
      await tester.runAsync(() async => app.files.createBackup());
      await recoverWith(app, 'Restore from a backup');
      expect(find.text('Sample semester loaded'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('nor after a clock change', (tester) async {
      await _at(() => SeedSemester.now, () async {
        final app = _App(tester);
        await app.start(seed: false);
        await app.openMenu();
        await app.row(DeveloperCopy.seed);
        await tester.pump(const Duration(seconds: 11));
        await app.frames();
        await app.openMenu();
        await app.row(DeveloperCopy.clock);
        await app.choose('+1 day');
        expect(find.text('Sample semester loaded'), findsNothing);
      });
    }, variant: bothPlatforms);
  });

  for (final (title, question, seeded) in [
    (DeveloperCopy.reset, DeveloperCopy.resetQuestion, true),
    (DeveloperCopy.seed, DeveloperCopy.seedQuestion, true),
  ]) {
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.escape]) {
      testWidgets('${key.keyLabel} cancels "$question"', (tester) async {
        final app = _App(tester);
        await app.start(seed: seeded, now: SeedSemester.now);
        await app.openMenu();
        final before = app.bytes;
        await app.row(title);
        expect(find.text(question), findsOneWidget);
        await tester.sendKeyEvent(key);
        await app.frames();
        expect(find.text(question), findsNothing);
        expect(app.movedAside, isEmpty);
        expect(app.opened, hasLength(1));
        expect(app.bytes, before);
      }, variant: bothPlatforms);
    }
  }

  group('reset', () {
    for (final fails in [false, true]) {
      testWidgets('reminders are cancelled before the file moves'
          '${fails ? ', also when nothing plans afterwards' : ''}', (
        tester,
      ) async {
        final app = _App(tester);
        await app.start(
          now: SeedSemester.now,
          prepare: (db) => db.customStatement(
            'UPDATE settings SET notifications_enabled = 1',
          ),
        );
        expect(app.reminders.pending, isNotEmpty);
        await app.openMenu();
        app.failOpen = fails;
        await app.row(DeveloperCopy.reset);
        await app.choose(DeveloperCopy.resetConfirm);
        expect(app.pendingAtMove, isNotEmpty);
        expect(app.pendingAtMove, everyElement(0));
        expect(app.reminders.pending, isEmpty);
        expect(
          find.byType(SemesterOsApp),
          fails ? findsNothing : findsOneWidget,
        );
      }, variant: bothPlatforms);
    }

    testWidgets('cancel keeps the file and the app', (tester) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      final before = app.bytes;
      await app.row(DeveloperCopy.reset);
      expect(find.text(DeveloperCopy.kept), findsOneWidget);
      await app.choose('Cancel');
      expect(app.opened, hasLength(1));
      expect(app.db.closed, isFalse);
      expect(app.movedAside, isEmpty);
      expect(app.bytes, before);
      expect(find.byType(DeveloperScreen), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('moves the closed file aside byte for byte and starts as new', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(
        now: SeedSemester.now,
        prepare: (db) =>
            db.customStatement('UPDATE settings SET notifications_enabled = 1'),
      );
      expect(app.reminders.pending, isNotEmpty);
      await app.openMenu();
      final before = app.bytes;
      final cancels = app.reminders.cancels;
      await app.row(DeveloperCopy.reset);
      await app.choose(DeveloperCopy.resetConfirm);

      expect(find.byType(OnboardingWelcomeScreen), findsOneWidget);
      expect(app.closedAtMove, isNotEmpty);
      expect(app.closedAtMove, everyElement(isTrue));
      expect(app.movedAside.single.readAsBytesSync(), before);
      expect(app.count('tasks'), 0);
      expect(app.opened, hasLength(2));
      expect(app.reminders.cancels, greaterThan(cancels));
      expect(app.reminders.pending, isEmpty);
      await tester.pump(const Duration(minutes: 2));
      expect(app.log.entries, isEmpty);
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    testWidgets('a running session and an unsaved form: keep, then discard', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await tester.runAsync(
        () => app.container
            .read(sessionServiceProvider)
            .studyNow(SeedSemester.midterm),
      );
      await app.frames();
      await _leaveUnsavedForm(app);
      await app.openMenu();
      await app.row(DeveloperCopy.reset);
      await app.choose('Keep editing');
      expect(app.opened, hasLength(1));
      expect(find.text(DeveloperCopy.resetQuestion), findsNothing);
      await goToTab(tester, 'Tasks');
      expect(find.text('Half typed'), findsOneWidget);
      await goToTab(tester, 'Today');

      final before = app.bytes;
      await app.row(DeveloperCopy.reset);
      await app.choose('Discard');
      await app.choose(DeveloperCopy.resetConfirm);
      expect(find.byType(OnboardingWelcomeScreen), findsOneWidget);
      final moved = app.movedAside.single;
      expect(moved.readAsBytesSync(), before);
      expect(
        app
            .sql(
              "SELECT count(*) AS n FROM study_sessions WHERE status = 'active'",
              moved.path,
            )
            .single['n'],
        1,
      );
      await tester.pump(const Duration(minutes: 2));
      expect(app.log.entries, isEmpty);
    }, variant: bothPlatforms);

    testWidgets('a second tap asks only once', (tester) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      // Twice before anything else runs: the row's own action, because a
      // second pointer is already refused once the dialog route is pushed.
      final onTap = tester
          .widget<SettingsSection>(find.byType(SettingsSection))
          .tiles
          .singleWhere((t) => t.title == DeveloperCopy.reset)
          .onTap!;
      onTap();
      onTap();
      await app.frames();
      expect(find.text(DeveloperCopy.resetQuestion), findsOneWidget);
      await tester.tap(find.text(DeveloperCopy.resetConfirm));
      await tester.tap(
        find.text(DeveloperCopy.resetConfirm),
        warnIfMissed: false,
      );
      await app.frames();
      expect(app.movedAside, hasLength(1));
      expect(app.opened, hasLength(2));
      expect(app.log.entries, isEmpty);
    }, variant: bothPlatforms);

    testWidgets('a move that fails keeps the data and says so', (tester) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      app.failMove = true;
      await app.row(DeveloperCopy.reset);
      await app.choose(DeveloperCopy.resetConfirm);
      expect(find.textContaining('SEM-DB-005'), findsOneWidget);
      expect(find.byType(OnboardingWelcomeScreen), findsNothing);
      expect(app.movedAside, isEmpty);
      expect(app.count('tasks'), 13);
      // The app runs on the reopened file.
      await goToTab(tester, 'Tasks');
      expect(find.text('Midterm exam'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('seed', () {
    testWidgets('an empty database is filled without asking', (tester) async {
      final app = _App(tester);
      await app.start(seed: false, now: SeedSemester.now);
      await app.openMenu();
      await app.row(DeveloperCopy.seed);
      expect(find.text(DeveloperCopy.seedQuestion), findsNothing);
      expect(app.movedAside, isEmpty);
      expect(app.opened, hasLength(1));
      expect(find.text('Sample semester loaded'), findsOneWidget);
      _expectSeed(app);
      await goToTab(tester, 'Tasks');
      expect(find.text('Midterm exam'), findsOneWidget);
      expect(app.log.entries, isEmpty);
    }, variant: bothPlatforms);

    testWidgets('a database that never finished onboarding is not covered', (
      tester,
    ) async {
      // After a reset the mark is empty: the gate must see the sample data.
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      await app.row(DeveloperCopy.seed);
      await app.choose(DeveloperCopy.replace);
      expect(app.value('SELECT onboarding_completed_at FROM settings'), isNull);
      expect(find.byType(OnboardingWelcomeScreen), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('with data it asks; cancel keeps, replace moves aside', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(
        now: SeedSemester.now,
        prepare: (db) => db.customStatement(
          "UPDATE tasks SET title = 'Mine' WHERE id = "
          "'${SeedSemester.midterm}'",
        ),
      );
      await app.openMenu();
      final before = app.bytes;
      await app.row(DeveloperCopy.seed);
      expect(find.text(DeveloperCopy.seedQuestion), findsOneWidget);
      await app.choose('Cancel');
      expect(app.bytes, before);
      expect(app.movedAside, isEmpty);

      await app.row(DeveloperCopy.seed);
      await app.choose(DeveloperCopy.replace);
      expect(app.movedAside.single.readAsBytesSync(), before);
      expect(app.closedAtMove, everyElement(isTrue));
      _expectSeed(app);
      expect(app.count("tasks WHERE title = 'Mine'"), 0);
      expect(app.log.entries, isEmpty);
    }, variant: bothPlatforms);

    testWidgets('only deleted rows left still asks: their ids are taken', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(
        now: SeedSemester.now,
        prepare: (db) async {
          for (final t in [
            'subjects',
            'tasks',
            'milestones',
            'study_sessions',
          ]) {
            await db.customStatement('UPDATE $t SET deleted_at = 1');
          }
        },
      );
      await app.openMenu();
      await app.row(DeveloperCopy.seed);
      expect(find.text(DeveloperCopy.seedQuestion), findsOneWidget);
      await app.choose(DeveloperCopy.replace);
      _expectSeed(app);
    });

    testWidgets('a double tap seeds once', (tester) async {
      final app = _App(tester);
      await app.start(seed: false, now: SeedSemester.now);
      await app.openMenu();
      final row = find.text(DeveloperCopy.seed);
      await tester.tap(row);
      await tester.tap(row);
      await app.frames();
      _expectSeed(app);
      expect(app.log.entries, isEmpty);
      expect(find.text('Sample semester loaded'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a load that fails leaves a working, empty app that says so', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      app.onOpen =
          'CREATE TRIGGER boom BEFORE INSERT ON milestones '
          "BEGIN SELECT RAISE(ABORT, 'no'); END";
      await app.row(DeveloperCopy.seed);
      await app.choose(DeveloperCopy.replace);
      expect(
        find.text("Couldn't load the sample semester (SEM-APP-001)"),
        findsOneWidget,
      );
      expect(find.byType(OnboardingWelcomeScreen), findsOneWidget);
      expect(app.count('subjects'), 0);
      expect(app.count('tasks'), 0);
      expect(app.movedAside, hasLength(1));
      expect(app.log.entries.map((e) => e.code), ['SEM-APP-001']);
    }, variant: bothPlatforms);
  });

  testWidgets('seed and clock with a session running and a form open in other '
      'tabs', (tester) async {
    await _at(() => SeedSemester.now, () async {
      final app = _App(tester);
      await app.start();
      Future<void> run() async {
        await tester.runAsync(
          () => app.container
              .read(sessionServiceProvider)
              .studyNow(SeedSemester.midterm),
        );
        await app.frames();
      }

      await run();
      await app.openMenu();
      await app.row(DeveloperCopy.clock);
      await app.choose('+3 days');
      // Three days on, the same session is still the running one.
      expect(app.count("study_sessions WHERE status = 'active'"), 1);
      await tester.pump(const Duration(seconds: 3));
      expect(app.log.entries, isEmpty);

      await _leaveUnsavedForm(app);
      await app.openMenu();
      await app.row(DeveloperCopy.seed);
      await app.choose('Keep editing');
      expect(find.text(DeveloperCopy.seedQuestion), findsNothing);
      expect(app.movedAside, isEmpty);
      await app.row(DeveloperCopy.seed);
      await app.choose('Discard');
      await app.choose(DeveloperCopy.replace);
      _expectSeed(app);
      // The offset is the process's, not the database's.
      expect(app.container.read(devHostProvider)!.clock, DevClock.threeDays);
      await tester.pump(const Duration(minutes: 2));
      expect(app.log.entries, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }, variant: bothPlatforms);

  testWidgets('reset on the app\'s own kind of database, answering from '
      'another isolate', (tester) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    setWindowSize(tester, 400, 900);
    final dir = Directory.systemTemp.createTempSync('semesteros_dev_iso');
    final files = DbFiles(dir);
    final log = ErrorLog();
    final opened = <AppDatabase>[];
    Future<DatabaseOpenResult> open(DbFiles files, ErrorLog log) async {
      final result = await openDatabaseSafely(files, log);
      opened.add(result.db!);
      return result;
    }

    final initial = (await tester.runAsync(() async {
      final result = await open(files, log);
      await SeedSemester.load(result.db!);
      return result;
    }))!;
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.pumpWidget(
      AppHost(files: files, log: log, initial: initial, openDatabase: open),
    );
    Future<void> until(Finder finder) async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(finder, findsWidgets);
    }

    Future<void> tap(Finder finder) async {
      await until(finder);
      // Page transitions.
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(finder.first);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(finder.first);
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tap(find.byTooltip('Settings'));
    await tap(find.text(DeveloperCopy.title));
    await tap(find.text(DeveloperCopy.reset));
    await tap(find.text(DeveloperCopy.resetConfirm));
    await until(find.byType(OnboardingWelcomeScreen));
    expect(opened, hasLength(2));
    expect(log.entries, isEmpty);
    await tester.pumpWidget(const SizedBox());
    // The open one was opened by the app, in the test's zone: its close needs
    // both the isolate's answers and frames.
    var closed = false;
    unawaited(opened.last.close().then((_) => closed = true));
    for (var i = 0; i < 100 && !closed; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(closed, isTrue);
  });

  group('clock offset', () {
    /// Monday 12 October 2026 09:00 in Manila, the seed's now.
    final base = SeedSemester.now;

    testWidgets('each choice moves the running clock; Off returns', (
      tester,
    ) async {
      var real = base;
      await _at(() => real, () async {
        final app = _App(tester);
        await app.start();
        await app.openMenu();
        expect(find.text('Off. Ends when the app closes.'), findsOneWidget);
        DateTime appNow() => app.container.read(clockProvider).now().toUtc();

        Future<void> pick(String label) async {
          await app.row(DeveloperCopy.clock);
          await app.choose(label);
        }

        for (final (label, ahead) in [
          ('+1 day', const Duration(days: 1)),
          // From the real time, not from the offset already in force.
          ('+3 days', const Duration(days: 3)),
          // Sunday 18 October 20:00 Manila is 12:00 UTC.
          (_sunday, DateTime.utc(2026, 10, 18, 12).difference(base)),
        ]) {
          await pick(label);
          // The app was built again, on Today.
          expect(find.byType(DeveloperScreen), findsNothing);
          expect(appNow(), base.add(ahead), reason: label);
          await app.openMenu();
          expect(
            find.text('$label. Ends when the app closes.'),
            findsOneWidget,
          );
        }

        // It runs from there.
        real = base.add(const Duration(minutes: 5));
        expect(appNow(), DateTime.utc(2026, 10, 18, 12, 5));
        real = base;

        await pick('Off');
        expect(appNow(), isNot(DateTime.utc(2026, 10, 18, 12)));
        expect(app.container.read(clockProvider), const Clock());
        expect(app.log.entries, isEmpty);
      });
    }, variant: bothPlatforms);

    testWidgets('dismissing the list, and keeping a form, change nothing', (
      tester,
    ) async {
      await _at(() => base, () async {
        final app = _App(tester);
        await app.start();
        await _leaveUnsavedForm(app);
        await app.openMenu();
        await app.row(DeveloperCopy.clock);
        await tester.tapAt(const Offset(5, 5));
        await app.frames();
        expect(find.text('Off. Ends when the app closes.'), findsOneWidget);
        await app.row(DeveloperCopy.clock);
        await app.choose('+1 day');
        await app.choose('Keep editing');
        expect(find.byType(DeveloperScreen), findsOneWidget);
        expect(app.container.read(clockProvider), const Clock());
        await goToTab(tester, 'Tasks');
        expect(find.text('Half typed'), findsOneWidget);
      });
    }, variant: bothPlatforms);

    testWidgets('a new app has no offset', (tester) async {
      await _at(() => base, () async {
        final app = _App(tester);
        await app.start();
        await app.openMenu();
        await app.row(DeveloperCopy.clock);
        await app.choose('+3 days');
        final initial = DatabaseOpenResult.opened(app.db);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          AppHost(files: app.files, log: app.log, initial: initial),
        );
        await app.frames();
        expect(app.container.read(clockProvider), const Clock());
        expect(app.container.read(devHostProvider)!.clock, DevClock.off);
      });
    });

    testWidgets('reminders follow it: nothing fires at once or in the past', (
      tester,
    ) async {
      // The real time, because that is what "Off" reads.
      final real = DateTime.now().toUtc();
      final soon = real.add(const Duration(hours: 2));
      final later = real.add(const Duration(days: 3, hours: 2));
      await _at(() => real, () async {
        final app = _App(tester);
        await app.start(
          prepare: (db) async {
            await db.customStatement('DELETE FROM study_sessions');
            await db.customStatement(
              'UPDATE settings SET notifications_enabled = 1',
            );
            for (final (id, at) in [('soon', soon), ('later', later)]) {
              await db.customStatement(
                'INSERT INTO study_sessions (id, task_id, planned_start, '
                'planned_end, status, created_at, updated_at) VALUES '
                "('$id', '${SeedSemester.midterm}', ${at.millisecondsSinceEpoch}, "
                "${at.millisecondsSinceEpoch + 1800000}, 'planned', 1, 1)",
              );
            }
          },
        );
        List<String> pending() => [
          for (final r in app.reminders.list) r.sessionId,
        ];
        expect(pending(), ['soon', 'later']);
        await app.openMenu();
        await app.row(DeveloperCopy.clock);
        await app.choose('+1 day');
        expect(pending(), ['later']);
        expect(
          app.reminders.list.single.fireAt.isAfter(
            real.add(const Duration(days: 1)),
          ),
          isTrue,
        );
        await app.openMenu();
        await app.row(DeveloperCopy.clock);
        await app.choose('Off');
        expect(pending(), ['soon', 'later']);
        expect(app.log.entries, isEmpty);
      });
    }, variant: bothPlatforms);
  });

  group('force recovery screen', () {
    testWidgets('shows recovery on a healthy file and moves nothing', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      final before = app.bytes;
      await app.row(DeveloperCopy.recovery);
      expect(
        find.text(const DatabaseRuntimeCorruptFailure().userMessage),
        findsOneWidget,
      );
      expect(app.db.closed, isTrue);
      expect(app.movedAside, isEmpty);
      expect(app.bytes, before);
      expect(find.text('Restore from a backup'), findsNothing);
      await app.choose('Show details');
      expect(find.text('Error code SEM-DB-004'), findsOneWidget);
      expect(app.bytes, before);

      await app.choose('Start fresh');
      expect(app.movedAside.single.readAsBytesSync(), before);
      expect(find.byType(OnboardingWelcomeScreen), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Restore from a backup works there', (tester) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await tester.runAsync(() async => app.files.createBackup());
      await tester.runAsync(
        () => app.db.customStatement('DELETE FROM study_sessions'),
      );
      await app.openMenu();
      final before = app.bytes;
      await app.row(DeveloperCopy.recovery);
      await app.choose('Restore from a backup');
      expect(app.movedAside.single.readAsBytesSync(), before);
      expect(app.count('study_sessions'), 8);
      expect(find.byType(DeveloperScreen), findsNothing);
      expect(find.byType(OnboardingWelcomeScreen), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('an unsaved form is asked about first', (tester) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await _leaveUnsavedForm(app);
      await app.openMenu();
      await app.row(DeveloperCopy.recovery);
      await app.choose('Keep editing');
      expect(find.byType(DeveloperScreen), findsOneWidget);
      expect(app.db.closed, isFalse);
    });
  });

  group('dump', () {
    Future<void> prepare(AppDatabase db) async {
      await db.customStatement(
        "UPDATE subjects SET name = 'Ünï 数学 📚 \"q\"\n' WHERE id = "
        "'${SeedSemester.calculus}'",
      );
      await db.customStatement(
        'INSERT INTO attention_reasons (kind, subject_id) '
        "VALUES ('sessionMissed', 'x')",
      );
    }

    testWidgets('every table and row as stored, and import refuses it', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now, prepare: prepare);
      await app.openMenu();
      await app.row(DeveloperCopy.dump);
      expect(find.text(DeveloperCopy.dumped), findsOneWidget);
      final call = app.gateway.calls.single;
      expect(call.fileName, 'semesteros-backup-dump.json');
      expect(app.gateway.cleanups, 1);

      final dump = jsonDecode(utf8.decode(call.bytes)) as Map<String, dynamic>;
      expect(utf8.decode(call.bytes), contains('\n  "tables": {'));
      expect(dump['userVersion'], AppDatabase.currentSchemaVersion);
      final tables = dump['tables'] as Map<String, dynamic>;
      final names = [
        for (final r in app.sql(
          "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
        ))
          r['name'],
      ];
      expect(tables.keys.toList(), names);
      expect(names, containsAll(['attention_reasons', 'data_version']));
      for (final name in names) {
        expect(tables[name], app.sql('SELECT * FROM "$name"'), reason: '$name');
      }
      expect(tables['subjects'].toString(), contains('数学'));
      expect(
        (tables['tasks'] as List).where((r) => r['deleted_at'] != null),
        isNotEmpty,
      );
      expect(
        (tables['tasks'] as List).first,
        containsPair('completed_at', null),
      );
      expect(
        () => decodeBackup(call.bytes),
        throwsA(isA<BackupNotBackupFailure>()),
      );
      expect(
        app.value('SELECT last_successful_export_at FROM settings'),
        isNull,
      );
    }, variant: bothPlatforms);

    testWidgets('cancelled says nothing; a failure says its code', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      app.gateway.saves = false;
      await app.row(DeveloperCopy.dump);
      expect(find.byType(SnackBar), findsNothing);
      app.gateway.fails = true;
      await app.row(DeveloperCopy.dump);
      expect(
        find.textContaining(const BackupSaveFailure().code),
        findsOneWidget,
      );
      expect(app.gateway.calls, hasLength(2));
    }, variant: bothPlatforms);

    testWidgets('a double tap opens one dialog', (tester) async {
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      app.gateway.open = Completer<bool>();
      await app.row(DeveloperCopy.dump);
      await app.row(DeveloperCopy.dump);
      expect(app.gateway.calls, hasLength(1));
      app.gateway.open!.complete(false);
      await app.frames();
    });

    test('the leftover clean-up covers the dump copy', () async {
      final dir = Directory.systemTemp.createTempSync('semesteros_left');
      addTearDown(() => dir.deleteSync(recursive: true));
      // Android adds digits after the name.
      final copy = File('${dir.path}/${DeveloperCopy.dumpFileName}123456.tmp')
        ..writeAsStringSync('data');
      await PlatformBackupFileGateway(
        tempDirectory: () async => dir,
        ios: false,
      ).deleteLeftovers();
      expect(copy.existsSync(), isFalse);
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets('320 dp at text 3.0, ${brightness.name}: all reachable, '
        'nothing cut, rows are labelled buttons', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final app = _App(tester);
      await app.start(now: SeedSemester.now);
      await app.openMenu();
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 3;
      final semantics = tester.ensureSemantics();
      await app.frames();
      expect(tester.takeException(), isNull);
      for (final title in [
        DeveloperCopy.seed,
        DeveloperCopy.reset,
        DeveloperCopy.clock,
        DeveloperCopy.recovery,
        DeveloperCopy.dump,
      ]) {
        await app._scroll(find.text(title), DeveloperScreen);
        final node = tester.getSemantics(find.text(title));
        expect(node.label, contains(title));
        expect(node.flagsCollection.isButton, isTrue, reason: title);
        expectNoTruncation(tester);
      }
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    }, variant: bothPlatforms);
  }
}
