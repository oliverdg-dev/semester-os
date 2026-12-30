import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/backup/application/backup_providers.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/domain/backup_document.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';

import '../../support/backup_support.dart';
import '../../support/fake_backup_gateway.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart' show fullDump;
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart' hide rowOf;

/// "I have a backup" on the first setup page (UX_FLOWS §2), through [AppHost].

class _FailingRepository extends BackupRepository {
  _FailingRepository(super.db, {required super.clock});

  @override
  Future<void> restore(
    BackupDocument document, {
    bool finishSetup = false,
  }) async => throw const BackupRestoreFailure();
}

/// The version 1 fixture with its setup mark set to [mark].
Uint8List _file([int? mark]) => jsonBytes(
  changed((json) {
    json['exportedAt'] = DateTime.utc(2026, 10, 10, 12).millisecondsSinceEpoch;
    rowOf(json, 'tasks')['title'] = 'From the file';
    if (mark != null) json['settings'] = {'onboardingCompletedAt': mark};
  }),
);

/// A file with nothing in it, never set up.
Uint8List _emptyFile() => jsonBytes(
  changed((json) {
    for (final key in json.keys.toList()) {
      if (json[key] is List) json[key] = <Object>[];
    }
  }),
);

class _App {
  _App(this.tester);

  final WidgetTester tester;
  final gateway = FakeBackupGateway();
  final db = AppDatabase.memory();
  bool failRestore = false;

  Future<void> start({double width = 400, double height = 900}) async {
    setWindowSize(tester, width, height);
    addTearDown(db.close);
    await _pump();
  }

  Future<void> _pump() async {
    await tester.pumpWidget(
      AppHost(
        key: UniqueKey(),
        files: DbFiles(Directory.systemTemp),
        openDatabase: openDatabaseSafely,
        log: ErrorLog(),
        initial: DatabaseOpenResult.opened(db),
        overrides: [
          clockProvider.overrideWithValue(
            Clock.fixed(DateTime.utc(2026, 10, 12, 1)),
          ),
          zoneConverterProvider.overrideWithValue(manila()),
          backupFileGatewayProvider.overrideWithValue(gateway),
          backupDecoderProvider.overrideWithValue(
            (path) async => decodeBackup(File(path).readAsBytesSync()),
          ),
          if (failRestore)
            backupRepositoryProvider.overrideWith(
              (ref) => _FailingRepository(
                ref.watch(appDatabaseProvider),
                clock: ref.watch(clockProvider),
              ),
            ),
        ],
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await frames();
  }

  /// The app closed and opened again on the same database.
  Future<void> restart() async {
    await tester.pumpWidget(const SizedBox());
    await _pump();
  }

  Future<void> frames() async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(String label) async {
    final found = find.text(label);
    await tester.ensureVisible(found);
    await tester.pump();
    await tester.tap(found);
    await frames();
  }

  Future<int?> mark() async => (await tester.runAsync(
    () => db
        .customSelect('SELECT onboarding_completed_at AS m FROM settings')
        .getSingle(),
  ))!.read<int?>('m');

  Future<Object> dump() async => '${await tester.runAsync(() => fullDump(db))}';
}

final _welcome = find.text(OnboardingCopy.welcomeHeadline);
final _today = find.text('Today');

void main() {
  for (final (name, stored, kept) in [
    ('no mark', null, false),
    ('started', 0, false),
    ('skipped', -5000, true),
    ('finished', 7000, true),
  ]) {
    testWidgets('a backup with $name lands on Today with setup finished, also '
        'after a restart', (tester) async {
      final app = _App(tester)..gateway.picked = _file(stored);
      await app.start();
      await app.tap(OnboardingCopy.haveBackup);
      expect(find.textContaining('Replace everything'), findsOneWidget);
      await app.tap(BackupCopy.replace);

      expect(_welcome, findsNothing);
      expect(_today, findsWidgets);
      expect(find.text(BackupCopy.restored), findsOneWidget);
      final mark = await app.mark();
      if (kept) {
        expect(mark, stored);
      } else {
        expect(mark, greaterThan(0));
      }
      await app.restart();
      expect(_welcome, findsNothing);
      expect(_today, findsWidgets);
    }, variant: bothPlatforms);
  }

  testWidgets('an old semester restored from setup brings no backup reminder, '
      'also after a restart', (tester) async {
    final app = _App(tester)
      ..gateway.picked = jsonBytes(
        changed((json) {
          for (var i = 0; i < (json['tasks'] as List).length; i++) {
            rowOf(json, 'tasks', i)['createdAt'] = DateTime.utc(2025)
                .millisecondsSinceEpoch;
          }
        }),
      );
    await app.start();
    await app.tap(OnboardingCopy.haveBackup);
    await app.tap(BackupCopy.replace);
    expect(_today, findsWidgets);
    expect(find.text(BackupCopy.nudgeTitle), findsNothing);
    final row = await tester.runAsync(
      () => app.db
          .customSelect(
            'SELECT backup_nudge_dismissed_at AS d, '
            'last_successful_export_at AS e FROM settings',
          )
          .getSingle(),
    );
    expect(row!.data, {
      'd': DateTime.utc(2026, 10, 12, 1).millisecondsSinceEpoch,
      'e': null,
    });
    await app.restart();
    expect(_today, findsWidgets);
    expect(find.text(BackupCopy.nudgeTitle), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('an empty backup that was never set up does not loop back', (
    tester,
  ) async {
    final app = _App(tester)..gateway.picked = _emptyFile();
    await app.start();
    await app.tap(OnboardingCopy.haveBackup);
    await app.tap(BackupCopy.replace);
    expect(_welcome, findsNothing);
    await app.restart();
    expect(_welcome, findsNothing);
    expect(_today, findsWidgets);
  }, variant: bothPlatforms);

  for (final (name, arrange, message)
      in <(String, void Function(_App), String?)>[
        ('a cancelled picker', (a) {}, null),
        (
          'an invalid file',
          (a) => a.gateway.picked = textBytes('not a backup'),
          'SEM-BACKUP-',
        ),
        (
          'a too large file',
          (a) => a.gateway.openFails = const BackupTooLargeFailure(),
          'SEM-BACKUP-001',
        ),
        (
          'a failed import',
          (a) {
            a.failRestore = true;
            a.gateway.picked = _file();
          },
          'SEM-BACKUP-',
        ),
      ]) {
    testWidgets('$name stays on the first page with nothing written', (
      tester,
    ) async {
      final app = _App(tester);
      arrange(app);
      await app.start();
      final before = await app.dump();
      await app.tap(OnboardingCopy.haveBackup);
      if (app.failRestore) await app.tap(BackupCopy.replace);
      expect(app.gateway.picks, 1);
      if (message == null) {
        expect(find.byType(Dialog), findsNothing);
      } else {
        expect(find.textContaining(message), findsOneWidget);
        await app.tap('OK');
      }
      expect(_welcome, findsOneWidget);
      expect(await app.mark(), isNull);
      expect(await app.dump(), before);
      // And it can be tried again.
      await app.tap(OnboardingCopy.haveBackup);
      expect(app.gateway.picks, 2);
    }, variant: bothPlatforms);
  }

  testWidgets('Cancel and Escape on the replace question write nothing', (
    tester,
  ) async {
    final app = _App(tester)..gateway.picked = _file();
    await app.start();
    final before = await app.dump();
    await app.tap(OnboardingCopy.haveBackup);
    await app.tap('Cancel');
    await app.tap(OnboardingCopy.haveBackup);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await app.frames();
    expect(find.textContaining('Replace everything'), findsNothing);
    expect(_welcome, findsOneWidget);
    expect(await app.dump(), before);
  }, variant: bothPlatforms);

  testWidgets('a picker that never answers leaves setup usable, and its late '
      'answer is dropped', (tester) async {
    final picking = Completer<void>();
    final app = _App(tester)
      ..gateway.picked = _file()
      ..gateway.picking = picking;
    await app.start();
    // Two taps in one frame: the button is not disabled yet.
    await tester.tap(find.text(OnboardingCopy.haveBackup));
    await tester.tap(find.text(OnboardingCopy.haveBackup));
    await app.frames();
    expect(app.gateway.picks, 1, reason: 'one picker at a time');
    await app.tap(OnboardingCopy.getStarted);
    picking.complete();
    await app.frames();
    expect(find.textContaining('Replace everything'), findsNothing);
    expect(find.text(OnboardingCopy.studyTimesHeadline), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets(
    '320 wide at text 2.0: the button and the question are in reach',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = _App(tester)..gateway.picked = _file();
      await app.start(width: 320, height: 568);
      await app.tap(OnboardingCopy.haveBackup);
      await app.tap(BackupCopy.replace);
      expect(tester.takeException(), isNull);
      expect(_welcome, findsNothing);
    },
    variant: bothPlatforms,
  );

  testWidgets('no bar title: the headline is the heading and names the route, '
      'below the status bar, and every button is labelled', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.padding = const FakeViewPadding(top: 59);
    tester.view.viewPadding = const FakeViewPadding(top: 59);
    addTearDown(tester.view.reset);
    final app = _App(tester);
    await app.start();
    expect(find.text('Welcome'), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    final flags = tester.getSemantics(_welcome).flagsCollection;
    expect(flags.isHeader, isTrue);
    expect(flags.namesRoute, isTrue);
    expect(tester.getTopLeft(_welcome).dy, greaterThanOrEqualTo(59));
    for (final label in [
      OnboardingCopy.getStarted,
      OnboardingCopy.skip,
      OnboardingCopy.haveBackup,
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    expect(
      find.widgetWithText(AppButton, OnboardingCopy.haveBackup),
      findsOneWidget,
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(
      find.textContaining('SemesterOS sends your data nowhere.'),
      findsOneWidget,
    );
    semantics.dispose();
  }, variant: bothPlatforms);

  testWidgets('outside the first page an import keeps the file\'s mark', (
    tester,
  ) async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    await tester.runAsync(
      () => BackupRepository(
        db,
        clock: const Clock(),
      ).restore(decodeBackup(_file(0))),
    );
    final row = await tester.runAsync(
      () => db
          .customSelect('SELECT onboarding_completed_at AS m FROM settings')
          .getSingle(),
    );
    expect(row!.read<int?>('m'), 0);
  });
}
