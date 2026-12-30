import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/error_state.dart';
import 'package:semester_os/features/backup/application/backup_providers.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/domain/backup_document.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';
import 'package:semester_os/features/settings/presentation/settings_screen.dart';

import '../../support/fake_backup_gateway.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Settings > Backup and "Back up now" (UX_FLOWS §10).

/// Monday 12 October 2026, 01:00 UTC.
final _start = DateTime.utc(2026, 10, 12, 1);
int _ms(int y, int mo, int d, [int h = 12, int mi = 0]) =>
    DateTime.utc(y, mo, d, h, mi).millisecondsSinceEpoch;

const _saveError = "Couldn't save the file. (SEM-BACKUP-021)";
const _exportError = "Backup couldn't be created. (SEM-BACKUP-020)";

class _App {
  _App(this.tester);

  final WidgetTester tester;
  final gateway = FakeBackupGateway();
  var now = _start;
  ZoneConverter zone = manila();
  BackupEncoderScript encoder = BackupEncoderScript();
  Stream<int?> Function(Ref ref)? lastBackup;
  late final AppDatabase db;
  late final ErrorLog log;

  Future<void> start({
    double width = 390,
    double height = 844,
    AppDatabase? database,
    bool settle = true,
  }) async {
    db = database ?? AppDatabase.memory();
    log = await pumpApp(
      tester,
      width: width,
      height: height,
      database: db,
      clock: Clock(() => now),
      settle: settle,
      overrides: overrides,
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  List<Override> get overrides => [
    backupFileGatewayProvider.overrideWithValue(gateway),
    backupEncoderProvider.overrideWithValue(encoder.encode),
    if (lastBackup case final read?) lastBackupProvider.overrideWith(read),
    // Read through, so a test can move the device to another zone.
    zoneConverterProvider.overrideWithValue(
      OffsetZoneConverter((utcMs) => zone.offsetAt(utcMs)),
    ),
  ];

  /// Frames enough for database answers, also while the spinner runs.
  Future<void> frames() async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openSettings() async {
    final button = isIos
        ? find.bySemanticsLabel('Settings')
        : find.byTooltip('Settings');
    await tester.tap(button.first);
    await frames();
  }

  Future<void> openBackup() async {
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

  Future<void> open() async {
    await openSettings();
    await openBackup();
  }

  Future<void> back() async {
    await tester.tap(
      find.byType(isIos ? CupertinoNavigationBarBackButton : BackButton),
    );
    await frames();
  }

  Future<void> tapBackUp() async {
    await tester.tap(find.text(BackupCopy.backUpNow));
    await frames();
  }

  bool get enabled => tester
      .widgetList<AppButton>(find.byType(AppButton))
      .every((b) => b.onPressed != null);

  Future<int?> stored() => tester.runAsync<int?>(
    () async =>
        (await db.select(db.settings).getSingle()).lastSuccessfulExportAt,
  );

  // With `updates:`, or a stream already watching the row would not see it.
  Future<void> store(int at) => tester.runAsync(
    () => db.customUpdate(
      'UPDATE settings SET last_successful_export_at = $at',
      updates: {db.settings},
    ),
  );
}

/// The encoder, run in place (an isolate never answers in a widget test).
class BackupEncoderScript {
  Completer<void>? hold;
  bool fails = false;

  Future<Uint8List> encode(BackupDocument document) async {
    await hold?.future;
    if (fails) throw const BackupExportFailure();
    return encodeBackup(document);
  }
}

String _date(String text) => 'Last backup: $text';

/// Closes the notice.
Future<void> _ok(WidgetTester tester, _App app) async {
  await tester.ensureVisible(find.text('OK'));
  await tester.pump();
  await tester.tap(find.text('OK'));
  await app.frames();
}

void main() {
  testWidgets('an empty install: never, then a saved backup with its date', (
    tester,
  ) async {
    final app = _App(tester);
    await app.start();
    await app.open();
    expect(find.text(BackupCopy.never), findsOneWidget);
    expect(find.text(BackupCopy.restore), findsOneWidget);
    expect(find.byType(AppButton), findsNWidgets(2));

    await app.tapBackUp();
    final call = app.gateway.calls.single;
    // 01:00 UTC is 09:00 in Manila.
    expect(call.fileName, 'semesteros-backup-2026-10-12-0900.json');
    final file = decodeBackup(call.bytes);
    expect(file.tasks, isEmpty);
    expect(file.exportedAt, _start.millisecondsSinceEpoch);
    expect(find.text(BackupCopy.saved), findsOneWidget);
    expect(find.text(_date('Mon 12 Oct')), findsOneWidget);
    expect(await app.stored(), _start.millisecondsSinceEpoch);
    expect(app.enabled, isTrue);
  }, variant: bothPlatforms);

  testWidgets('cancel changes nothing and says nothing', (tester) async {
    final app = _App(tester)..gateway.saves = false;
    await app.start();
    await app.store(_ms(2026, 10, 1));
    await app.open();
    await app.tapBackUp();
    expect(app.gateway.calls, hasLength(1));
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text(_date('Thu 1 Oct')), findsOneWidget);
    expect(await app.stored(), _ms(2026, 10, 1));
    expect(app.log.entries, isEmpty);
    expect(app.enabled, isTrue);
  }, variant: bothPlatforms);

  testWidgets('a failed save says SEM-BACKUP-021 and can be tried again', (
    tester,
  ) async {
    final app = _App(tester)..gateway.fails = true;
    await app.start();
    await app.open();
    await app.tapBackUp();
    expect(find.text(_saveError), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text(BackupCopy.never), findsOneWidget);
    expect(await app.stored(), isNull);
    expect(app.log.entries.single.code, 'SEM-BACKUP-021');
    await _ok(tester, app);

    app.gateway.fails = false;
    await app.tapBackUp();
    expect(find.text(BackupCopy.saved), findsOneWidget);
    expect(await app.stored(), isNotNull);
  }, variant: bothPlatforms);

  testWidgets('a failed export says SEM-BACKUP-020 and opens no dialog', (
    tester,
  ) async {
    final app = _App(tester)..encoder.fails = true;
    await app.start();
    await app.open();
    await app.tapBackUp();
    expect(find.text(_exportError), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(app.gateway.calls, isEmpty);
    expect(await app.stored(), isNull);
    expect(app.log.entries.single.code, 'SEM-BACKUP-020');
    expect(app.enabled, isTrue);
  }, variant: bothPlatforms);

  testWidgets('saved but the date not written: says the backup exists', (
    tester,
  ) async {
    final app = _App(tester);
    await app.start();
    await tester.runAsync(
      () => app.db.customStatement(
        'CREATE TRIGGER no_mark BEFORE UPDATE OF last_successful_export_at '
        "ON settings BEGIN SELECT RAISE(ABORT, 'full'); END",
      ),
    );
    await app.open();
    await app.tapBackUp();
    expect(app.gateway.calls, hasLength(1));
    expect(find.text(BackupCopy.savedDateNotStored), findsOneWidget);
    expect(find.textContaining('Nothing was changed'), findsNothing);
    expect(find.text(BackupCopy.never), findsOneWidget);
    expect(app.log.entries.single.code, 'SEM-DB-003');
    expect(app.enabled, isTrue);
  }, variant: bothPlatforms);

  testWidgets('a double tap opens one dialog', (tester) async {
    final app = _App(tester)..gateway.open = Completer<bool>();
    await app.start();
    await app.open();
    // Both taps before the button can rebuild as disabled.
    await tester.tap(find.text(BackupCopy.backUpNow));
    await tester.tap(find.text(BackupCopy.backUpNow));
    await app.frames();
    expect(app.gateway.calls, hasLength(1));
    expect(app.enabled, isFalse);
    app.gateway.open!.complete(true);
    await app.frames();
    expect(find.widgetWithText(SnackBar, BackupCopy.saved), findsOneWidget);
    expect(find.text('OK'), findsNothing);
    expect(app.enabled, isTrue);
  }, variant: bothPlatforms);

  for (final (name, finish, words) in [
    ('a success', (Completer<bool> c) => c.complete(true), BackupCopy.saved),
    (
      'a failure',
      (Completer<bool> c) => c.completeError(const BackupSaveFailure()),
      _saveError,
    ),
  ]) {
    testWidgets('$name after the page is left is kept and told', (
      tester,
    ) async {
      final app = _App(tester);
      final open = app.gateway.open = Completer<bool>();
      await app.start();
      await app.open();
      await app.tapBackUp();
      await app.back();
      expect(find.byType(BackupScreen), findsNothing);
      finish(open);
      await app.frames();
      expect(tester.takeException(), isNull);
      expect(find.text(words), findsOneWidget);
      // On a page they have left, never a dialog over what they do now.
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('OK'), findsNothing);
      expect(await app.stored(), words == _saveError ? isNull : isNotNull);
    }, variant: bothPlatforms);
  }

  testWidgets('a failure that ends on a hidden tab is a snackbar there', (
    tester,
  ) async {
    final app = _App(tester);
    final open = app.gateway.open = Completer<bool>();
    await app.start();
    await app.open();
    await app.tapBackUp();
    await goToTab(tester, 'Plan');
    open.completeError(const BackupSaveFailure());
    await app.frames();
    expect(find.widgetWithText(SnackBar, _saveError), findsOneWidget);
    expect(find.text('OK'), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('keyboard focus is back on the button after the notice', (
    tester,
  ) async {
    final app = _App(tester)..gateway.open = Completer<bool>();
    await app.start(width: 1280, height: 800);
    await app.open();
    final button = find.widgetWithText(AppButton, BackupCopy.backUpNow);
    bool focused() {
      final at = FocusManager.instance.primaryFocus?.context as Element?;
      var inside = false;
      at?.visitAncestorElements((e) {
        inside = e.widget == tester.widget(button);
        return !inside;
      });
      return inside;
    }

    for (var i = 0; i < 12 && !focused(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focused(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await app.frames();
    app.gateway.open!.completeError(const BackupSaveFailure());
    await app.frames();
    expect(find.text(_saveError), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await app.frames();
    // iOS notices have no Escape of their own.
    if (find.text('OK').evaluate().isNotEmpty) await _ok(tester, app);
    expect(find.text(_saveError), findsNothing);
    expect(focused(), isTrue);
  }, variant: bothPlatforms);

  testWidgets('a dialog that never answers: leave, come back, try again', (
    tester,
  ) async {
    final app = _App(tester)..gateway.open = Completer<bool>();
    await app.start();
    await app.open();
    await app.tapBackUp();
    expect(app.enabled, isFalse);
    await app.back();
    await app.openBackup();
    expect(app.enabled, isTrue);
    app.gateway.open = null;
    await app.tapBackUp();
    expect(app.gateway.calls, hasLength(2));
    expect(find.text(BackupCopy.saved), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('leaving before the dialog is up opens none', (tester) async {
    final app = _App(tester);
    final hold = app.encoder.hold = Completer<void>();
    await app.start();
    await app.open();
    await app.tapBackUp();
    await app.back();
    hold.complete();
    await app.frames();
    expect(app.gateway.calls, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  // The page stays mounted while it slides away, and in a hidden tab.
  testWidgets('no dialog once Back is pressed, page still sliding out', (
    tester,
  ) async {
    final app = _App(tester);
    final hold = app.encoder.hold = Completer<void>();
    await app.start();
    await app.open();
    await app.tapBackUp();
    await tester.tap(
      find.byType(isIos ? CupertinoNavigationBarBackButton : BackButton),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byType(BackupScreen), findsOneWidget);
    hold.complete();
    await tester.pump();
    await app.frames();
    expect(app.gateway.calls, isEmpty);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets('no dialog from a hidden tab; back there, try again', (
    tester,
  ) async {
    final app = _App(tester);
    final hold = app.encoder.hold = Completer<void>();
    await app.start();
    await app.open();
    await app.tapBackUp();
    await goToTab(tester, 'Plan');
    hold.complete();
    await app.frames();
    expect(app.gateway.calls, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    await goToTab(tester, 'Today');
    expect(app.enabled, isTrue);
    await app.tapBackUp();
    expect(app.gateway.calls, hasLength(1));
  }, variant: bothPlatforms);

  testWidgets('leftovers are cleared first, and leaving then opens none', (
    tester,
  ) async {
    final app = _App(tester);
    final cleaning = app.gateway.cleaning = Completer<void>();
    await app.start();
    await app.open();
    await app.tapBackUp();
    expect(app.gateway.cleanups, 1);
    expect(app.gateway.calls, isEmpty);
    await app.back();
    cleaning.complete();
    await app.frames();
    expect(app.gateway.calls, isEmpty);
  }, variant: bothPlatforms);

  testWidgets('no "Never backed up" before the date is read', (tester) async {
    final never = StreamController<int?>();
    final app = _App(tester)..lastBackup = (ref) => never.stream;
    await app.start();
    await app.open();
    expect(find.text(BackupCopy.never), findsNothing);
    expect(find.byType(ErrorState), findsNothing);
    expect(app.enabled, isTrue);
  }, variant: bothPlatforms);

  testWidgets('a date that cannot be read shows the error and a retry', (
    tester,
  ) async {
    var broken = true;
    final app = _App(tester)
      ..lastBackup = (ref) =>
          broken ? Stream.error(StateError('x')) : Stream.value(null);
    await app.start();
    await app.open();
    await tester.pump(const Duration(seconds: 5));
    await app.frames();
    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.text(BackupCopy.never), findsNothing);
    broken = false;
    await tester.tap(
      find.descendant(
        of: find.byType(ErrorState),
        matching: find.text('Retry'),
      ),
    );
    await app.frames();
    expect(find.byType(ErrorState), findsNothing);
    expect(find.text(BackupCopy.never), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('rotation, a wide window and the background lose nothing', (
    tester,
  ) async {
    final app = _App(tester);
    final open = app.gateway.open = Completer<bool>();
    await app.start();
    await app.open();
    await app.tapBackUp();
    for (final size in [(844.0, 390.0), (1280.0, 800.0), (390.0, 844.0)]) {
      setWindowSize(tester, size.$1, size.$2);
      await app.frames();
      expect(app.enabled, isFalse, reason: 'still the same page at $size');
    }
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await app.frames();
    open.complete(true);
    await app.frames();
    expect(app.gateway.calls, hasLength(1));
    expect(find.text(BackupCopy.saved), findsOneWidget);
    expect(await app.stored(), isNotNull);
    expect(tester.takeException(), isNull);
  }, variant: bothPlatforms);

  testWidgets(
    'the date is when the data was read, not when the dialog closed',
    (tester) async {
      final app = _App(tester);
      final open = app.gateway.open = Completer<bool>();
      await app.start();
      await app.open();
      await app.tapBackUp();
      app.now = _start.add(const Duration(days: 2));
      open.complete(true);
      await app.frames();
      expect(await app.stored(), _start.millisecondsSinceEpoch);
    },
  );

  testWidgets('a running session keeps running on the device', (tester) async {
    final h = PlanHarness(now: '2026-10-12 09:00');
    await tester.runAsync(() async {
      final task = await h.addTask('Essay');
      final session = await h.addSession(task.id, '2026-10-12', 9, 0);
      await h.sessions.start(session.id);
    });
    final app = _App(tester)..now = h.now.add(const Duration(minutes: 5));
    await app.start(database: h.db, settle: false);
    await app.open();
    await app.tapBackUp();
    final file = decodeBackup(app.gateway.calls.single.bytes);
    expect(file.sessions.single.status, SessionStatus.paused);
    expect(file.sessions.single.accumulatedSeconds, 300);
    final live = await tester.runAsync(() => h.sessions.live());
    expect(live!.status, SessionStatus.active);
  }, variant: bothPlatforms);

  for (final (name, at, words) in [
    ('today', _ms(2026, 10, 12, 0), 'Mon 12 Oct'),
    ('another year', _ms(2025, 10, 16), 'Thu 16 Oct 2025'),
    ('ahead, the clock set back', _ms(2026, 11, 3), 'Tue 3 Nov'),
    ('years ahead', _ms(2031, 1, 2), 'Thu 2 Jan 2031'),
  ]) {
    testWidgets('a last backup $name', (tester) async {
      final app = _App(tester);
      await app.start();
      await app.store(at);
      await app.open();
      expect(find.text(_date(words)), findsOneWidget);
      // A newer backup replaces it, an earlier instant or not.
      await app.tapBackUp();
      expect(find.text(_date('Mon 12 Oct')), findsOneWidget);
    });
  }

  testWidgets('the date follows the zone the device is in, across DST', (
    tester,
  ) async {
    final app = _App(tester);
    await app.start();
    // 00:30 on 1 Nov in New York, still daylight time: one hour off is 31 Oct.
    await app.store(_ms(2026, 11, 1, 4, 30));
    app.zone = newYork();
    await app.open();
    expect(find.text(_date('Sun 1 Nov')), findsOneWidget);
    app.zone = fixedOffset(const Duration(hours: -5));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await app.frames();
    expect(find.text(_date('Sat 31 Oct')), findsOneWidget);
  });

  for (final width in [320.0, 1280.0]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      testWidgets('fits and reads at $width, text $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        for (final brightness in Brightness.values) {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          if (brightness == Brightness.values.first) {
            final app = _App(tester);
            await app.start(width: width, height: 640);
            await app.store(_ms(2025, 10, 16));
            await app.open();
          }
          await tester.pumpAndSettle();
          final semantics = tester.ensureSemantics();
          final list = find.descendant(
            of: find.byType(BackupScreen),
            matching: find.byType(Scrollable),
          );
          tester.state<ScrollableState>(list).position.jumpTo(0);
          await tester.pumpAndSettle();
          expect(
            find.bySemanticsLabel(_date('Thu 16 Oct 2025')),
            findsOneWidget,
          );
          for (final label in [BackupCopy.restore, BackupCopy.backUpNow]) {
            await tester.scrollUntilVisible(
              find.text(label),
              label == BackupCopy.restore ? 100 : -100,
              scrollable: list,
            );
            await tester.pumpAndSettle();
            expect(find.text(label).hitTestable(), findsOneWidget);
          }
          expect(
            tester.getSemantics(find.text(BackupCopy.backUpNow)),
            isSemantics(
              label: BackupCopy.backUpNow,
              isButton: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
          await expectLater(
            tester,
            meetsGuideline(
              isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
            ),
          );
          expect(tester.takeException(), isNull);
          semantics.dispose();
        }
      }, variant: bothPlatforms);
    }
  }

  for (final (width, height) in [
    (320.0, 640.0),
    (568.0, 320.0),
    (667.0, 375.0),
  ]) {
    for (final (name, words) in [
      ('a failed save', _saveError),
      ('a date not stored', BackupCopy.savedDateNotStored),
    ]) {
      testWidgets('$name is read and closed at $width x $height, text 3', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = 3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final app = _App(tester);
        await app.start(width: width, height: 900);
        if (words == _saveError) {
          app.gateway.fails = true;
        } else {
          await tester.runAsync(
            () => app.db.customStatement(
              'CREATE TRIGGER no_mark BEFORE UPDATE OF '
              'last_successful_export_at ON settings '
              "BEGIN SELECT RAISE(ABORT, 'full'); END",
            ),
          );
        }
        await app.open();
        setWindowSize(tester, width, height);
        await app.frames();
        await tester.scrollUntilVisible(
          find.text(BackupCopy.backUpNow),
          60,
          scrollable: find.descendant(
            of: find.byType(BackupScreen),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pump();
        await app.tapBackUp();
        expect(find.text(words), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _ok(tester, app);
        expect(find.text(words), findsNothing);
        expect(app.enabled, isTrue);
      }, variant: bothPlatforms);
    }
  }

  testWidgets('the keyboard reaches and presses "Back up now"', (tester) async {
    final app = _App(tester);
    await app.start(width: 1280, height: 800);
    await app.open();
    final button = find.byType(AppButton);
    bool focused() {
      final context = FocusManager.instance.primaryFocus?.context;
      return context != null &&
          find
              .descendant(
                of: button,
                matching: find.byElementPredicate((e) => e == context),
              )
              .evaluate()
              .isNotEmpty;
    }

    for (var i = 0; i < 20 && !focused(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focused(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await app.frames();
    expect(app.gateway.calls, hasLength(1));
  }, variant: bothPlatforms);
}
