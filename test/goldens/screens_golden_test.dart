@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/app/recovery_app.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/backup/application/backup_providers.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';
import 'package:semester_os/features/reminders/application/reminder_providers.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/tasks/presentation/quick_add_sheet.dart';

import '../support/backup_support.dart';
import '../support/fake_backup_gateway.dart';
import '../support/fake_reminder_scheduler.dart';
import '../support/fake_zones.dart';
import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/session_ui.dart';
import '../support/state_support.dart';
import '../support/study_times_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Light and dark goldens of the screens and states no other golden shows, on
/// both platforms where they differ. iOS uses the IBM Plex stand-in for SF.
/// Refresh with: flutter test --tags golden --update-goldens
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    final mode = brightness.name;

    void golden(
      String name,
      Future<void> Function(WidgetTester tester) body, {
      TargetPlatform platform = TargetPlatform.android,
    }) {
      testWidgets('$name, $mode', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await body(tester);
        final ios = platform == TargetPlatform.iOS ? '_ios' : '';
        await expectLater(
          find.byType(View),
          matchesGoldenFile('$name${ios}_compact_$mode.png'),
        );
      }, variant: TargetPlatformVariant.only(platform));
    }

    /// The seed semester on the Tasks tab.
    Future<void> tasks(
      WidgetTester tester, {
      double width = 360,
      double height = 800,
    }) async {
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, width: width, height: height, database: db);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await goToTab(tester, 'Tasks');
    }

    Future<void> quickAdd(WidgetTester tester, double width) async {
      await tasks(tester, width: width);
      await openQuickAdd(tester);
    }

    golden('quick_add', (tester) => quickAdd(tester, 360));
    golden(
      'quick_add',
      (tester) => quickAdd(tester, 390),
      platform: TargetPlatform.iOS,
    );

    golden('tasks_list', tasks);
    golden('subjects_list', (tester) async {
      await tasks(tester);
      await tapSegment(tester, 'Subjects');
    });

    Future<void> confirmDelete(WidgetTester tester) async {
      await tasks(tester);
      await rowAction(tester, name: 'Memory quiz', action: 'Delete');
    }

    golden('delete_confirmation', confirmDelete);
    golden('undo_snackbar', (tester) async {
      await confirmDelete(tester);
      await tapDialogButton(tester, 'Delete');
    });

    golden('error_state', (tester) async {
      final db = await testDatabase(tester);
      await pumpApp(
        tester,
        width: 360,
        height: 800,
        database: db,
        overrides: [flakyTasks(Flaky())],
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });

    // A UTC instant at noon and a fixed zone, so the date is the same on every
    // machine.
    Future<void> backup(
      WidgetTester tester, {
      required bool ios,
      FakeBackupGateway? gateway,
    }) async {
      final db = await testDatabase(tester);
      await tester.runAsync(
        () => db.customStatement(
          'UPDATE settings SET last_successful_export_at = '
          '${DateTime.utc(2026, 10, 9, 12).millisecondsSinceEpoch}',
        ),
      );
      await pumpApp(
        tester,
        width: ios ? 390 : 360,
        height: 800,
        database: db,
        overrides: [
          zoneConverterProvider.overrideWithValue(manila()),
          if (gateway != null) ...[
            backupFileGatewayProvider.overrideWithValue(gateway),
            backupDecoderProvider.overrideWithValue(
              (path) async => decodeBackup(File(path).readAsBytesSync()),
            ),
          ],
        ],
      );
      await tester.tap(
        ios
            ? find.bySemanticsLabel('Settings').first
            : find.byTooltip('Settings'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Backup'));
      await tester.pumpAndSettle();
    }

    golden('backup', (tester) => backup(tester, ios: false));
    golden(
      'backup',
      (tester) => backup(tester, ios: true),
      platform: TargetPlatform.iOS,
    );

    // Settings > Reminders: on and allowed, or on with the system saying no.
    Future<void> reminders(
      WidgetTester tester, {
      required bool ios,
      bool allowed = true,
    }) async {
      final db = await testDatabase(tester);
      await tester.runAsync(
        () =>
            db.customStatement('UPDATE settings SET notifications_enabled = 1'),
      );
      await pumpApp(
        tester,
        width: ios ? 390 : 360,
        height: 800,
        database: db,
        overrides: [
          reminderSchedulerProvider.overrideWithValue(
            FakeReminderScheduler(allowed: allowed),
          ),
        ],
      );
      await tester.tap(
        ios
            ? find.bySemanticsLabel('Settings').first
            : find.byTooltip('Settings'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reminders'));
      await tester.pumpAndSettle();
    }

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      final ios = platform == TargetPlatform.iOS;
      golden(
        'reminders',
        (tester) => reminders(tester, ios: ios),
        platform: platform,
      );
      golden(
        'reminders_off',
        (tester) => reminders(tester, ios: ios, allowed: false),
        platform: platform,
      );
    }

    Future<void> replaceQuestion(
      WidgetTester tester, {
      required bool ios,
    }) async {
      final gateway = FakeBackupGateway()
        ..picked = jsonBytes(
          changed(
            (json) => json['exportedAt'] = DateTime.utc(
              2026,
              10,
              9,
              12,
            ).millisecondsSinceEpoch,
          ),
        );
      await backup(tester, ios: ios, gateway: gateway);
      await tester.tap(find.text(BackupCopy.restore));
      // The button behind the question keeps spinning, so nothing settles.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    golden('backup_replace', (tester) => replaceQuestion(tester, ios: false));
    golden(
      'backup_replace',
      (tester) => replaceQuestion(tester, ios: true),
      platform: TargetPlatform.iOS,
    );

    golden('about', (tester) async {
      final db = await testDatabase(tester);
      await pumpApp(tester, width: 360, height: 800, database: db);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('About & diagnostics'));
      await tester.pumpAndSettle();
    });

    golden('study_time_form', (tester) async {
      final db = await testDatabase(tester);
      await pumpApp(tester, width: 360, height: 800, database: db);
      await openStudyTimes(tester);
      await tapVisible(tester, addChip('Monday'));
    });

    Future<void> recovery(WidgetTester tester) async {
      setWindowSize(tester, 360, 800);
      // RecoveryApp follows the system brightness by itself.
      await tester.pumpWidget(
        RecoveryApp(
          failure: const DatabaseCorruptFailure(),
          canRestore: true,
          backupTime: DateTime(2026, 10, 10, 8, 30),
          onRestore: () async {},
          onStartFresh: () async {},
        ),
      );
      await tester.pumpAndSettle();
    }

    golden('recovery', recovery);
    golden('recovery', recovery, platform: TargetPlatform.iOS);

    // Now is Tue 13 Oct 2026, 15:00, as in the Today goldens.
    Future<void> today(
      WidgetTester tester, {
      required String state,
      double width = 360,
      double height = 800,
    }) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      if (state == 'active') await runningSession(tester, h, task);
      if (state == 'paused') await pausedSession(tester, h, task);
      if (state == 'next') {
        await seed(tester, () async {
          await h.addSession(task, '2026-10-13', 18, 0);
          await h.addSession(task, '2026-10-14', 16, 0);
        });
      }
      await pumpToday(tester, h, width: width, height: height);
    }

    // The mini session bar over a page that does not show the session itself.
    for (final (name, state) in [
      ('session_bar_running', 'active'),
      ('session_bar_paused', 'paused'),
    ]) {
      golden(name, (tester) async {
        await today(tester, state: state);
        await tapAndSettle(
          tester,
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Tasks'),
          ),
        );
      });
    }

    // A landscape phone: the bar is one line.
    golden('session_bar_short', (tester) async {
      await today(tester, state: 'active', width: 844, height: 390);
      await tapAndSettle(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Tasks'),
        ),
      );
    });

    golden('session_edit_time', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      final id = (await seed(
        tester,
        () => h.addSession(task, '2026-10-13', 18, 0),
      )).id;
      await pumpToday(tester, h, width: 360, height: 800);
      await pushRoute(
        tester,
        Routes.sessionEdit(Routes.today),
        params: {'id': id},
      );
    });

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      final width = platform == TargetPlatform.iOS ? 390.0 : 360.0;
      for (final (name, action, title) in [
        ('complete_sheet', SessionCopy.complete, SessionCopy.completeTitle),
        ('skip_sheet', SessionCopy.skip, SessionCopy.skipTitle),
      ]) {
        golden(name, (tester) async {
          final h = todayHarness();
          final task = await seedEssay(tester, h);
          final id = await runningSession(tester, h, task, minutesAgo: 25);
          await pumpToday(tester, h, width: width, height: 800);
          await pushRoute(
            tester,
            Routes.sessionDetail(Routes.today),
            params: {'id': id},
          );
          await tapAndSettle(tester, find.text(action));
          expect(find.text(title), findsOneWidget);
        }, platform: platform);
      }
    }

    golden(
      'today_next',
      (tester) => today(tester, state: 'next', width: 390),
      platform: TargetPlatform.iOS,
    );
    golden('plan', (tester) async {
      await today(tester, state: 'next', width: 390);
      await tapAndSettle(
        tester,
        find.descendant(
          of: find.byType(CupertinoTabBar),
          matching: find.text('Plan'),
        ),
      );
    }, platform: TargetPlatform.iOS);
    golden('settings', (tester) async {
      final db = await testDatabase(tester);
      await pumpApp(tester, width: 390, height: 800, database: db);
      await tester.tap(find.bySemanticsLabel('Settings').first);
      await tester.pumpAndSettle();
    }, platform: TargetPlatform.iOS);
    golden('session_timer', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await runningSession(tester, h, task);
      await pumpToday(tester, h, width: 390, height: 800);
      await pushRoute(tester, Routes.timer(Routes.today));
    }, platform: TargetPlatform.iOS);
  }

  // Wider windows, only where the layout differs: the quick add sheet is
  // capped and centred.
  testWidgets('quick_add, expanded light', (tester) async {
    final db = await testDatabase(tester, seed: true);
    await pumpApp(tester, width: 1024, height: 768, database: db);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    // Not over Today, whose sessions read the device's time zone here.
    await goToTab(tester, 'Tasks');
    await openQuickAdd(tester);
    expect(find.byType(QuickAddForm), findsOneWidget);
    await expectLater(
      find.byType(SemesterOsApp),
      matchesGoldenFile('quick_add_expanded_light.png'),
    );
  });
}
