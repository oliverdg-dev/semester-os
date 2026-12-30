import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/dev/seed_semester.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/domain/undo_token.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/backup/application/backup_providers.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/domain/backup_document.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_screens.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/presentation/mini_session_bar.dart';
import 'package:semester_os/features/settings/presentation/settings_screen.dart';

import '../../support/backup_support.dart';
import '../../support/fake_backup_gateway.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart' hide rowOf;

/// "Restore from a backup" (UX_FLOWS §10), through [AppHost], which builds the
/// app again once the data is replaced.

/// The date does not break at this text size.
const _title =
    'Replace everything on this device with this backup from '
    'Sat\u00a010\u00a0Oct?';
const _discard = 'Discard changes?';
const _message = "2 tasks, 1 subject. This can't be undone.";

int _ms(int y, int mo, int d, [int h = 12]) =>
    DateTime.utc(y, mo, d, h).millisecondsSinceEpoch;

/// The version 1 fixture, dated, its first task renamed, then [change].
Uint8List _file([void Function(Map<String, dynamic> json)? change]) =>
    jsonBytes(
      changed((json) {
        json['exportedAt'] = _ms(2026, 10, 10);
        rowOf(json, 'tasks')['title'] = 'From the file';
        change?.call(json);
      }),
    );

/// The real repository, which can be made to wait before it writes.
class _SlowRepository extends BackupRepository {
  _SlowRepository(super.db, {required super.clock, required this.gate});

  final Future<void> Function() gate;

  @override
  Future<void> restore(
    BackupDocument document, {
    bool finishSetup = false,
  }) async {
    await gate();
    await super.restore(document, finishSetup: finishSetup);
  }

  @override
  Future<Uint8List> export({void Function(int exportedAt)? onRead}) async {
    final document = await read();
    onRead?.call(document.exportedAt!);
    return encodeBackup(document);
  }
}

class _App {
  _App(this.tester);

  final WidgetTester tester;
  final gateway = FakeBackupGateway()..picked = _file();
  final log = ErrorLog();
  final db = AppDatabase.memory();
  var now = DateTime.utc(2026, 10, 12, 1);
  Completer<void>? writing;
  int writes = 0;

  List<Override> get _overrides => [
    clockProvider.overrideWithValue(Clock(() => now)),
    zoneConverterProvider.overrideWithValue(manila()),
    backupFileGatewayProvider.overrideWithValue(gateway),
    // An isolate never answers in a widget test.
    backupDecoderProvider.overrideWithValue(
      (path) async => decodeBackup(File(path).readAsBytesSync()),
    ),
    backupRepositoryProvider.overrideWith(
      (ref) => _SlowRepository(
        ref.watch(appDatabaseProvider),
        clock: ref.watch(clockProvider),
        gate: () {
          writes++;
          return writing?.future ?? Future.value();
        },
      ),
    ),
  ];

  Future<void> start({
    double width = 400,
    double height = 900,
    bool seed = true,
    DbFiles? files,
    Future<DatabaseOpenResult> Function(DbFiles, ErrorLog)? reopen,
  }) async {
    setWindowSize(tester, width, height);
    addTearDown(db.close);
    if (seed) await tester.runAsync(() => SeedSemester.load(db));
    await tester.pumpWidget(
      AppHost(
        files: files ?? DbFiles(Directory.systemTemp),
        openDatabase: reopen ?? openDatabaseSafely,
        log: log,
        initial: DatabaseOpenResult.opened(db),
        overrides: _overrides,
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await frames();
  }

  /// Frames enough for database answers, also while something spins or ticks.
  Future<void> frames() async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(SemesterOsApp)));

  Future<void> openBackup() async {
    await tester.tap(
      isIos
          ? find.bySemanticsLabel('Settings').first
          : find.byTooltip('Settings').first,
    );
    await frames();
    final row = find.text(BackupCopy.title);
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump();
    await tester.tap(row);
    await frames();
  }

  Future<void> tapRestore() async {
    final button = find.text(BackupCopy.restore);
    await tester.scrollUntilVisible(
      button,
      100,
      scrollable: find.descendant(
        of: find.byType(BackupScreen),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump();
    await tester.tap(button);
    await frames();
  }

  Future<void> choose(String label) async {
    final action = find.text(label);
    await tester.ensureVisible(action);
    await tester.pump();
    await tester.tap(action);
    await frames();
  }

  Future<Map<String, List<Map<String, Object?>>>> dump() async =>
      (await tester.runAsync(() => fullDump(db)))!;

  Future<List<String>> taskTitles() async => [
    for (final r in (await dump())['tasks']!) r['title'] as String,
  ];

  bool get idle => tester
      .widgetList<AppButton>(find.byType(AppButton))
      .every((b) => !b.busy && b.onPressed != null);

  Future<void> expectAsking() async {
    // With no-break spaces up to text 1.3, without them above.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.data?.replaceAll('\u00a0', ' ') ==
                _title.replaceAll('\u00a0', ' '),
      ),
      findsOneWidget,
    );
    expect(find.text(_message), findsOneWidget);
    for (final label in [
      BackupCopy.backUpFirst,
      BackupCopy.replace,
      'Cancel',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  }
}

void main() {
  testWidgets('replace: everything is the file\'s, on Today, and it says so', (
    tester,
  ) async {
    final app = _App(tester);
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    expect(find.text(_discard), findsNothing);
    await app.expectAsking();
    expect(await app.taskTitles(), isNot(contains('From the file')));

    await app.choose(BackupCopy.replace);
    expect(find.byType(BackupScreen), findsNothing);
    expect(find.text(BackupCopy.restored), findsOneWidget);
    expect(find.text(BackupCopy.restoring), findsNothing);
    expect(await app.taskTitles(), ['From the file', 'Renew library card']);
    await goToTab(tester, 'Tasks');
    expect(find.text('From the file'), findsOneWidget);
    expect(find.text('Midterm exam'), findsNothing);
    expect(app.log.entries, isEmpty);
    // Said once: a later rebuild of the app does not repeat it.
    await tester.pump(const Duration(seconds: 6));
    await app.frames();
    expect(find.text(BackupCopy.restored), findsNothing);

    // And again, in the app that was built by the first import.
    app.gateway.picked = _file((j) => rowOf(j, 'tasks')['title'] = 'Second');
    await goToTab(tester, 'Today');
    await app.openBackup();
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(await app.taskTitles(), ['Second', 'Renew library card']);
    expect(find.text(BackupCopy.restored), findsOneWidget);
  }, variant: bothPlatforms);

  for (final (name, saved, later) in [
    ('never backed up', false, false),
    ('backed up 40 days ago', true, false),
    ('"Later" tapped 40 days ago', false, true),
  ]) {
    testWidgets('right after a restore there is no backup reminder, $name; '
        'the Backup page says the same as before', (tester) async {
      final app = _App(tester);
      await app.start();
      final repository = app.container.read(backupRepositoryProvider);
      final now = app.now;
      await tester.runAsync(() async {
        if (saved) {
          await repository.markExported(
            now.subtract(const Duration(days: 40)).millisecondsSinceEpoch,
          );
        }
        if (later) {
          app.now = now.subtract(const Duration(days: 40));
          await repository.dismissNudge();
          app.now = now;
        }
      });
      final line = find.textContaining(
        saved ? 'Last backup:' : BackupCopy.never,
      );
      String shown() => tester.widget<Text>(line).data!;
      await app.openBackup();
      final before = shown();
      await app.tapRestore();
      await app.choose(BackupCopy.replace);
      expect(find.text(BackupCopy.restored), findsOneWidget);
      expect(find.text(BackupCopy.nudgeTitle), findsNothing);
      await app.openBackup();
      expect(shown(), before);
    }, variant: bothPlatforms);
  }

  for (final (name, dismiss) in <(String, Future<void> Function(_App))>[
    ('Cancel', (app) => app.choose('Cancel')),
    ('Escape', (app) => app.tester.sendKeyEvent(LogicalKeyboardKey.escape)),
    ('Enter', (app) => app.tester.sendKeyEvent(LogicalKeyboardKey.enter)),
    ('a tap outside', (app) => app.tester.tapAt(const Offset(5, 5))),
    ('Back', (app) => app.tester.binding.handlePopRoute()),
  ]) {
    testWidgets('$name replaces nothing', (tester) async {
      final app = _App(tester);
      await app.start();
      await app.openBackup();
      final before = await app.dump();
      await app.tapRestore();
      await app.expectAsking();
      await dismiss(app);
      await app.frames();
      expect(find.text(_title), findsNothing);
      expect(find.byType(BackupScreen), findsOneWidget);
      expect(await app.dump(), before);
      expect(app.writes, 0);
      expect(app.idle, isTrue);
    }, variant: bothPlatforms);
  }

  testWidgets('the keyboard can choose Replace, and only by moving to it', (
    tester,
  ) async {
    final app = _App(tester);
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    for (var i = 0; i < 6 && !_focused(tester, BackupCopy.replace); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_focused(tester, BackupCopy.replace), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await app.frames();
    expect(await app.taskTitles(), contains('From the file'));
  }, variant: bothPlatforms);

  testWidgets('keyboard focus is back on the button after Cancel', (
    tester,
  ) async {
    final app = _App(tester);
    await app.start();
    await app.openBackup();
    for (var i = 0; i < 12 && !_focused(tester, BackupCopy.restore); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_focused(tester, BackupCopy.restore), isTrue);
    // A real picker answers later, not within the same frame.
    app.gateway.picking = Completer<void>();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await app.frames();
    app.gateway.picking!.complete();
    await app.frames();
    await app.expectAsking();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await app.frames();
    expect(find.text(_title), findsNothing);
    expect(_focused(tester, BackupCopy.restore), isTrue);
  }, variant: bothPlatforms);

  testWidgets('a screen reader hears the question and three buttons', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final app = _App(tester);
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    expect(find.bySemanticsLabel(_title), findsOneWidget);
    expect(find.bySemanticsLabel(_message), findsOneWidget);
    for (final label in [
      BackupCopy.backUpFirst,
      BackupCopy.replace,
      'Cancel',
    ]) {
      expect(
        tester.getSemantics(find.text(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
        reason: label,
      );
    }
    semantics.dispose();
  }, variant: bothPlatforms);

  for (final (name, change, title, message)
      in <(String, void Function(Map<String, dynamic>), String, String)>[
        (
          'no date',
          (j) => j.remove('exportedAt'),
          'Replace everything on this device with this backup?',
          _message,
        ),
        (
          'another year',
          (j) => j['exportedAt'] = _ms(2025, 10, 16),
          'Replace everything on this device with this backup from '
              'Thu\u00a016\u00a0Oct 2025?',
          _message,
        ),
        (
          // 20:00 UTC on the 9th is the 10th in Manila.
          'the device\'s zone',
          (j) => j['exportedAt'] = _ms(2026, 10, 9, 20),
          _title,
          _message,
        ),
        (
          'nothing in it',
          (j) {
            for (final key in [
              'subjects',
              'tasks',
              'milestones',
              'studySessions',
            ]) {
              j[key] = <Object>[];
            }
          },
          _title,
          "0 tasks, 0 subjects. This can't be undone.",
        ),
        (
          'one task, two subjects',
          (j) {
            (j['tasks'] as List).removeLast();
            (j['subjects'] as List).add({...rowOf(j, 'subjects'), 'id': 's2'});
          },
          _title,
          "1 task, 2 subjects. This can't be undone.",
        ),
      ]) {
    testWidgets('the question, $name', (tester) async {
      final app = _App(tester)..gateway.picked = _file(change);
      await app.start();
      await app.openBackup();
      await app.tapRestore();
      expect(find.text(title), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      await app.choose('Cancel');
    }, variant: bothPlatforms);
  }

  testWidgets('back up first: after a save, a cancel or a failure the question '
      'is back and nothing was replaced', (tester) async {
    final app = _App(tester);
    await app.start();
    await app.openBackup();
    final tasks = await app.taskTitles();
    await app.tapRestore();

    await app.choose(BackupCopy.backUpFirst);
    await app.expectAsking();
    expect(find.text(BackupCopy.saved), findsOneWidget);
    // The device's own data, not the picked file's.
    final saved = decodeBackup(app.gateway.calls.single.bytes);
    expect(saved.tasks.map((t) => t.title), contains('Midterm exam'));

    app.gateway.saves = false;
    await app.choose(BackupCopy.backUpFirst);
    await app.expectAsking();
    expect(find.text(BackupCopy.saved), findsNothing);

    app.gateway.fails = true;
    await app.choose(BackupCopy.backUpFirst);
    await app.expectAsking();
    expect(
      find.text("Couldn't save the file. (SEM-BACKUP-021)"),
      findsOneWidget,
    );
    expect(await app.taskTitles(), tasks);
    expect(app.writes, 0);

    await app.choose(BackupCopy.replace);
    expect(await app.taskTitles(), contains('From the file'));
    // The last export is this device's fact and survived.
    expect(
      (await app.dump())['settings']!.single['last_successful_export_at'],
      app.now.millisecondsSinceEpoch,
    );
  }, variant: bothPlatforms);

  testWidgets('leaving while "Back up current data first" saves replaces '
      'nothing and asks nothing', (tester) async {
    final app = _App(tester);
    await app.start();
    await app.openBackup();
    final before = await app.taskTitles();
    await app.tapRestore();
    app.gateway.open = Completer<bool>();
    await app.choose(BackupCopy.backUpFirst);
    await tester.binding.handlePopRoute();
    await app.frames();
    app.gateway.open!.complete(true);
    await app.frames();
    expect(find.text(_title), findsNothing);
    expect(await app.taskTitles(), before);
    expect(app.writes, 0);
  }, variant: bothPlatforms);

  testWidgets('cancelling the picker changes nothing and says nothing', (
    tester,
  ) async {
    final app = _App(tester)..gateway.picked = null;
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(app.idle, isTrue);
  }, variant: bothPlatforms);

  testWidgets('a double tap opens one picker', (tester) async {
    final app = _App(tester)..gateway.picking = Completer<void>();
    await app.start();
    await app.openBackup();
    await tester.tap(find.text(BackupCopy.restore));
    await tester.tap(find.text(BackupCopy.restore));
    await app.frames();
    expect(app.gateway.picks, 1);
    // The other button waits too.
    await tester.tap(find.text(BackupCopy.backUpNow));
    await app.frames();
    expect(app.gateway.calls, isEmpty);
    app.gateway.picking!.complete();
    await app.frames();
    await app.expectAsking();
  }, variant: bothPlatforms);

  testWidgets('leaving the page while the picker is open: nothing follows', (
    tester,
  ) async {
    final app = _App(tester)..gateway.picking = Completer<void>();
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    await tester.binding.handlePopRoute();
    await app.frames();
    app.gateway.picking!.complete();
    await app.frames();
    expect(find.text(_title), findsNothing);
    expect(app.writes, 0);
  }, variant: bothPlatforms);

  testWidgets('another tab shown when the picker answers: nothing is asked', (
    tester,
  ) async {
    final app = _App(tester)..gateway.picking = Completer<void>();
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    await goToTab(tester, 'Plan');
    app.gateway.picking!.complete();
    await app.frames();
    expect(find.text(_title), findsNothing);
    expect(app.writes, 0);
  }, variant: bothPlatforms);

  for (final (name, set, text, code)
      in <(String, void Function(FakeBackupGateway), String, String)>[
        (
          'a failed pick',
          (g) => g.openFails = const BackupOpenFailure(),
          "Couldn't open that file.",
          'SEM-BACKUP-015',
        ),
        (
          'a file too large',
          (g) => g.openFails = const BackupTooLargeFailure(),
          'This file is too large to be a SemesterOS backup.',
          'SEM-BACKUP-001',
        ),
        (
          'a picture',
          (g) => g.picked = textBytes('\u0089PNG'),
          "This file isn't a SemesterOS backup.",
          'SEM-BACKUP-002',
        ),
        (
          'a newer format',
          (g) => g.picked = textBytes('{"schemaVersion":2}'),
          'This backup is from a newer SemesterOS (format 2). Update the app, '
              'then try again.',
          'SEM-BACKUP-004',
        ),
        (
          'an unknown value',
          (g) => g.picked = _file((j) => rowOf(j, 'tasks')['type'] = 'My CV'),
          'This backup has an unknown value.',
          'SEM-BACKUP-013',
        ),
      ]) {
    testWidgets('$name: $code, nothing asked, nothing changed', (tester) async {
      final app = _App(tester);
      set(app.gateway);
      await app.start();
      await app.openBackup();
      final before = await app.dump();
      await app.tapRestore();
      expect(find.text('$text ($code)'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(BackupCopy.replace), findsNothing);
      expect(await app.dump(), before);
      expect(app.log.entries.single.code, code);
      expect('${app.log.entries.single}', isNot(contains('My CV')));
      await app.choose('OK');
      expect(find.text('$text ($code)'), findsNothing);
      expect(app.idle, isTrue);
    }, variant: bothPlatforms);
  }

  testWidgets('a failed write: SEM-BACKUP-014, the data as before, and it can '
      'be tried again', (tester) async {
    final app = _App(tester);
    await app.start();
    await tester.runAsync(
      () => app.db.customStatement(
        'CREATE TRIGGER boom BEFORE INSERT ON study_sessions '
        "BEGIN SELECT RAISE(ABORT, 'full'); END",
      ),
    );
    await app.openBackup();
    final before = await app.dump();
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(
      find.text(
        "Couldn't restore. Your current data is unchanged. (SEM-BACKUP-014)",
      ),
      findsOneWidget,
    );
    expect(find.text(BackupCopy.restoring), findsNothing);
    expect(find.byType(BackupScreen), findsOneWidget);
    expect(await app.dump(), before);
    expect(app.log.entries.single.code, 'SEM-BACKUP-014');
    expect(app.idle, isTrue);
    await app.choose('OK');

    await tester.runAsync(() => app.db.customStatement('DROP TRIGGER boom'));
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(await app.taskTitles(), contains('From the file'));
  }, variant: bothPlatforms);

  testWidgets('while it writes, nothing else can be touched', (tester) async {
    final app = _App(tester)..writing = Completer<void>();
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(find.text(BackupCopy.restoring), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tapAt(const Offset(5, 5));
    await app.frames();
    expect(find.text(BackupCopy.restoring), findsOneWidget);
    expect(find.byType(BackupScreen), findsOneWidget);
    app.writing!.complete();
    await app.frames();
    expect(find.text(BackupCopy.restoring), findsNothing);
    expect(find.text(BackupCopy.restored), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('an unsaved form, a running session and an outdated banner of '
      'the old data are gone', (tester) async {
    final app = _App(tester)
      ..gateway.picked = _file((j) {
        rowOf(j, 'studySessions')['status'] = 'paused';
        j['settings'] = {'themeMode': 'dark'};
      });
    await app.start();
    final h = PlanHarness(database: app.db);
    await tester.runAsync(
      () => h.addSession(
        SeedSemester.midterm,
        '2026-10-12',
        9,
        0,
        status: SessionStatus.active,
        startedAt: app.now,
        segmentStartedAt: app.now,
      ),
    );
    await app.frames();
    await goToTab(tester, 'Tasks');
    await app.frames();
    await tester.tap(find.text('Midterm exam').first);
    await app.frames();
    await tester.enterText(find.byType(EditableText).first, 'Half typed');
    await tester.pump();
    app.container
        .read(planAttentionProvider.notifier)
        .raise(AttentionKind.taskDeleted);
    final undo = app.container.read(undoRegistryProvider);
    final token = UndoToken('old', () async => fail('restored old data'));
    undo.register(token);

    await goToTab(tester, 'Today');
    await app.openBackup();
    undo.register(token);
    await app.tapRestore();
    await app.choose('Discard');
    await app.choose(BackupCopy.replace);

    expect(token.isActive, isFalse);
    expect(find.text('Undo'), findsNothing);
    await goToTab(tester, 'Tasks');
    await app.frames();
    expect(find.text('Half typed'), findsNothing);
    // In the list and in the session bar.
    expect(find.text('From the file'), findsNWidgets(2));
    expect(find.text('Midterm exam'), findsNothing);
    expect(find.byType(MiniSessionBar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MiniSessionBar),
        matching: find.text('From the file'),
      ),
      findsOneWidget,
    );
    expect(
      app.container.read(planAttentionProvider).reasons.map((r) => r.kind),
      isNot(contains(AttentionKind.taskDeleted)),
    );
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    expect((await app.dump())['study_sessions']!.single['id'], 'x1');
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets('a session the file holds that has passed raises the banner, '
      'once', (tester) async {
    final app = _App(tester)
      ..gateway.picked = _file((j) {
        rowOf(j, 'studySessions')
          ..['plannedStart'] = _ms(2026, 10, 11, 1)
          ..['plannedEnd'] = _ms(2026, 10, 11, 2);
      });
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(app.container.read(planAttentionProvider).reasons, [
      const AttentionReason(AttentionKind.sessionMissed, 'x1'),
    ]);
  });

  testWidgets('and none when the file says it was answered', (tester) async {
    final app = _App(tester)
      ..gateway.picked = _file((j) {
        j['planAnsweredAt'] = _ms(2026, 10, 11, 3);
        rowOf(j, 'studySessions')
          ..['plannedStart'] = _ms(2026, 10, 11, 1)
          ..['plannedEnd'] = _ms(2026, 10, 11, 2);
      });
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(app.container.read(planAttentionProvider).reasons, isEmpty);
  });

  testWidgets('a file from an unfinished first run opens it again', (
    tester,
  ) async {
    final app = _App(tester)
      ..gateway.picked = _file(
        (j) => j['settings'] = {'onboardingCompletedAt': 0},
      );
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(find.byType(OnboardingStudyTimesScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets('on an empty install that skipped setup', (tester) async {
    final app = _App(tester);
    await app.start(seed: false);
    await tester.tap(find.text('Skip for now'));
    await app.frames();
    await app.openBackup();
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(await app.taskTitles(), ['From the file', 'Renew library card']);
    expect(find.text(BackupCopy.restored), findsOneWidget);
  }, variant: bothPlatforms);

  /// Unsaved text in a task's form on the Tasks tab (in the pane, when wide).
  Future<void> editTask(_App app) async {
    await goToTab(app.tester, 'Tasks');
    await app.frames();
    await app.tester.tap(find.text('Midterm exam').first);
    await app.frames();
    await app.tester.enterText(find.byType(EditableText).first, 'Half typed');
    await app.tester.pump();
  }

  for (final (width, height) in [(400.0, 900.0), (1280.0, 800.0)]) {
    testWidgets('edits on another tab are asked about first, at $width', (
      tester,
    ) async {
      final app = _App(tester);
      await app.start(width: width, height: height);
      await editTask(app);
      await goToTab(tester, 'Today');
      await app.openBackup();
      final before = await app.dump();
      await app.tapRestore();
      expect(find.text(_discard), findsOneWidget);
      expect(find.text(_title), findsNothing);

      await app.choose('Keep editing');
      expect(find.text(_title), findsNothing);
      expect(find.byType(BackupScreen), findsOneWidget);
      expect(app.writes, 0);
      expect(await app.dump(), before);
      expect(app.idle, isTrue);
      await goToTab(tester, 'Tasks');
      await app.frames();
      expect(find.text('Half typed'), findsOneWidget);

      // Discard, then not replacing: nothing is lost yet.
      await goToTab(tester, 'Today');
      await app.frames();
      await app.tapRestore();
      await app.choose('Discard');
      await app.expectAsking();
      await app.choose('Cancel');
      await goToTab(tester, 'Tasks');
      await app.frames();
      expect(find.text('Half typed'), findsOneWidget);
      expect(app.writes, 0);
    }, variant: bothPlatforms);
  }

  testWidgets('edits under Settings on the same tab are asked about', (
    tester,
  ) async {
    final app = _App(tester);
    await app.start(width: 1280, height: 800);
    await editTask(app);
    await app.openBackup();
    await app.tapRestore();
    expect(find.text(_discard), findsOneWidget);
    await app.choose('Keep editing');
    expect(app.writes, 0);
    await tester.binding.handlePopRoute();
    await app.frames();
    await tester.binding.handlePopRoute();
    await app.frames();
    expect(find.text('Half typed'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('two forms with edits are one question, and none after "Back up '
      'current data first"', (tester) async {
    final app = _App(tester);
    await app.start();
    await goToTab(tester, 'Plan');
    await app.frames();
    await openPlanningDefaults(tester);
    await typeInto(tester, 0, '200');
    await editTask(app);
    await goToTab(tester, 'Today');
    await app.openBackup();
    await app.tapRestore();
    expect(find.text(_discard), findsOneWidget);
    await app.choose('Discard');
    expect(find.text(_discard), findsNothing);
    await app.expectAsking();
    await app.choose(BackupCopy.backUpFirst);
    expect(find.text(_discard), findsNothing);
    await app.expectAsking();
    await app.choose(BackupCopy.replace);
    expect(await app.taskTitles(), contains('From the file'));
    await goToTab(tester, 'Tasks');
    await app.frames();
    expect(find.text('Half typed'), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('the tab is left with the question open: Replace does nothing', (
    tester,
  ) async {
    final app = _App(tester);
    await app.start();
    await app.openBackup();
    final before = await app.dump();
    await app.tapRestore();
    await app.expectAsking();
    // As a link or a notification would, under the question.
    GoRouter.of(tester.element(find.byType(BackupScreen))).go(Routes.plan);
    await app.frames();
    await app.expectAsking();
    await app.choose(BackupCopy.replace);
    expect(app.writes, 0);
    expect(await app.dump(), before);
  }, variant: bothPlatforms);

  testWidgets('"Backup saved" is gone before the data is replaced', (
    tester,
  ) async {
    final app = _App(tester)..writing = Completer<void>();
    await app.start();
    await app.openBackup();
    await tester.tap(find.text(BackupCopy.backUpNow));
    await app.frames();
    expect(find.text(BackupCopy.saved), findsOneWidget);
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(find.text(BackupCopy.restoring), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    app.writing!.complete();
    await app.frames();
  }, variant: bothPlatforms);

  testWidgets('"Backup restored" is not said again when the app is built '
      'again', (tester) async {
    final app = _App(tester);
    await app.start();
    await app.openBackup();
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(find.text(BackupCopy.restored), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await app.frames();
    await tester.runAsync(
      () => app.db.customUpdate(
        "UPDATE settings SET theme_mode = 'dark'",
        updates: {app.db.settings},
      ),
    );
    await app.frames();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    expect(find.text(BackupCopy.restored), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('"Backup restored" is not said again after a recovery', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('restored_recovery');
    addTearDown(() => dir.deleteSync(recursive: true));
    final fresh = AppDatabase.memory();
    addTearDown(fresh.close);
    final app = _App(tester);
    await app.start(
      files: DbFiles(dir),
      reopen: (_, _) async => DatabaseOpenResult.opened(fresh),
    );
    await app.openBackup();
    await app.tapRestore();
    await app.choose(BackupCopy.replace);
    expect(find.text(BackupCopy.restored), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await app.frames();

    app.log.record(const DatabaseRuntimeCorruptFailure());
    await app.frames();
    await tester.tap(find.text('Start fresh'));
    await app.frames();
    expect(find.byType(SemesterOsApp), findsOneWidget);
    expect(find.text(BackupCopy.restored), findsNothing);
  }, variant: bothPlatforms);

  for (final (width, height) in [
    (320.0, 640.0),
    (568.0, 320.0),
    (1280.0, 800.0),
  ]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      testWidgets('the question fits $width x $height at text $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final app = _App(tester);
        for (final brightness in Brightness.values) {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          if (brightness == Brightness.values.first) {
            // Set up at a size the list and Settings are easy on.
            await app.start(width: width, height: 900);
            await app.openBackup();
            setWindowSize(tester, width, height);
            await app.frames();
          }
          await app.tapRestore();
          await app.expectAsking();
          for (final label in [
            BackupCopy.backUpFirst,
            BackupCopy.replace,
            'Cancel',
          ]) {
            await tester.ensureVisible(find.text(label));
            await tester.pump();
            // Its first line: on a short window an iOS action can be taller
            // than the part of the alert that scrolls.
            expect(
              find.text(label).hitTestable(at: const Alignment(0, -0.8)),
              findsOneWidget,
              reason: label,
            );
          }
          expect(tester.takeException(), isNull);
          await app.choose('Cancel');
        }
        // And the progress of the write.
        app.writing = Completer<void>();
        await app.tapRestore();
        await app.choose(BackupCopy.replace);
        expect(find.text(BackupCopy.restoring), findsOneWidget);
        expect(tester.takeException(), isNull);
        app.writing!.complete();
        await app.frames();
        // "Backup restored" fits too, above the add button at 320 dp high.
        expect(tester.takeException(), isNull);
        expect(find.text(BackupCopy.restored), findsOneWidget);
        expect(await app.taskTitles(), contains('From the file'));
      }, variant: bothPlatforms);
    }
  }
}

/// Whether the keyboard is on the control that shows [label].
bool _focused(WidgetTester tester, String label) {
  final node = FocusManager.instance.primaryFocus;
  var found = false;
  void visit(Element e) {
    final w = e.widget;
    if (w is Text && w.data == label) found = true;
    e.visitChildren(visit);
  }

  final context = node?.context;
  if (node is FocusScopeNode || context == null) return false;
  if (node!.skipTraversal) return false;
  visit(context as Element);
  return found;
}
