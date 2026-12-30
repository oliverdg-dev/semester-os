import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/attention_banner.dart';
import 'package:semester_os/core/widgets/error_state.dart';
import 'package:semester_os/features/backup/application/backup_providers.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/domain/backup_nudge.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';
import 'package:semester_os/features/dashboard/presentation/widgets/next_action_block.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/a11y_ui.dart';
import '../../support/fake_backup_gateway.dart';
import '../../support/plan_harness.dart';
import '../../support/pump_app.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart' hide rowOf;

/// The backup reminder on Today (E11, UX_FLOWS §3 and §10). "Now" is Tue 13
/// Oct 2026, 15:00 in Manila.
const _title = 'Back up your semester';
const _message = 'Keep a copy in case you lose this device.';
const _backUp = 'Back up now';
const _later = 'Later';
const _overdue = '1 task is overdue';
const _planBanner = 'Not planned yet';

Finder get _nudge => find.text(_title);

/// "Later" succeeds and nothing about the banner changes.
class _Unchanged extends BackupRepository {
  _Unchanged(super.db, {required super.clock, required this.onLater});

  final void Function() onLater;

  @override
  Future<void> dismissNudge() async => onLater();
}

/// Today with one task, never backed up.
Future<(PlanHarness, String, FakeBackupGateway)> _open(
  WidgetTester tester, {
  String now = '2026-10-13 07:00',
  double width = 400,
  double height = 900,
  Future<void> Function(PlanHarness h, String task)? prepare,
}) async {
  final h = todayHarness(now: now);
  final gateway = FakeBackupGateway();
  final task = await seedEssay(tester, h);
  if (prepare != null) await seed(tester, () => prepare(h, task));
  await pumpToday(
    tester,
    h,
    width: width,
    height: height,
    backedUp: false,
    overrides: [
      backupFileGatewayProvider.overrideWithValue(gateway),
      // An isolate never answers in a widget test.
      backupEncoderProvider.overrideWithValue((d) async => encodeBackup(d)),
    ],
  );
  await settleUi(tester);
  return (h, task, gateway);
}

/// "Later" tapped [days] before now.
Future<void> _laterAt(PlanHarness h, int days) => BackupRepository(
  h.db,
  clock: Clock.fixed(h.now.subtract(Duration(days: days))),
).dismissNudge();

Future<void> _savedAt(PlanHarness h, int days) => BackupRepository(
  h.db,
  clock: h.clock,
).markExported(h.now.subtract(Duration(days: days)).millisecondsSinceEpoch);

/// The tasks were created a week ago.
Future<void> age(PlanHarness h) => h.db.customUpdate(
  'UPDATE tasks SET created_at = created_at - ?',
  variables: [Variable(const Duration(days: 7).inMilliseconds)],
  updates: {h.db.tasks},
);

Future<Map<String, Object?>> _settings(
  WidgetTester tester,
  PlanHarness h,
) async => (await tester.runAsync(
  () => h.db.customSelect('SELECT * FROM settings').getSingle(),
))!.data;

void main() {
  testWidgets('never backed up: the words, both actions, one banner, calmer '
      'than the attention one', (tester) async {
    await _open(tester);
    expect(_nudge, findsOneWidget);
    expect(find.text(_message), findsOneWidget);
    expect(appButton(AppButtonKind.secondary, _backUp), findsOneWidget);
    expect(appButton(AppButtonKind.text, _later), findsOneWidget);
    expect(find.byType(AttentionBanner), findsOneWidget);
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(AttentionBanner),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final colors = tester.element(_nudge).semantic;
    expect((box.decoration as BoxDecoration).color, colors.infoContainer);
    expect(colors.infoContainer, isNot(colors.attentionContainer));
    // Below the next action, above the deadlines.
    expect(
      tester.getTopLeft(_nudge).dy,
      greaterThan(tester.getBottomLeft(find.byType(NextActionBlock)).dy),
    );
    expect(
      tester.getTopLeft(_nudge).dy,
      lessThan(tester.getTopLeft(find.text('Next deadlines')).dy),
    );
  }, variant: bothPlatforms);

  for (final (name, days, shown) in [
    ('0', 0, false),
    ('29', 29, false),
    ('30', 30, true),
    ('31', 31, true),
  ]) {
    testWidgets('a backup $name days old: ${shown ? 'shown' : 'hidden'}', (
      tester,
    ) async {
      await _open(tester, prepare: (h, _) => _savedAt(h, days));
      expect(_nudge, shown ? findsOneWidget : findsNothing);
    });
  }

  for (final (days, shown) in [(10, false), (29, false), (30, true)]) {
    testWidgets('"Later" $days days ago: ${shown ? 'shown' : 'hidden'}', (
      tester,
    ) async {
      await _open(tester, prepare: (h, _) => _laterAt(h, days));
      expect(_nudge, shown ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('no task: hidden; the first task brings it, deleting the last '
      'takes it away', (tester) async {
    final h = todayHarness();
    await pumpToday(tester, h, backedUp: false);
    await settleUi(tester);
    expect(find.text('Add your first deadline'), findsOneWidget);
    expect(_nudge, findsNothing);

    final task = await seed(tester, () => h.addTask('First'));
    appContainer(tester).read(planAttentionProvider.notifier).clear();
    await settleUi(tester);
    expect(_nudge, findsNothing, reason: 'not in the first week');

    await seed(tester, () => age(h));
    await settleUi(tester);
    expect(_nudge, findsOneWidget);

    await seed(tester, () => h.tasks.delete(task.id));
    appContainer(tester).read(planAttentionProvider.notifier).clear();
    await settleUi(tester);
    expect(_nudge, findsNothing);
  }, variant: bothPlatforms);

  testWidgets('a completed task still counts', (tester) async {
    await _open(tester, prepare: (h, task) => h.tasks.complete(task));
    expect(_nudge, findsOneWidget);
  });

  testWidgets('it turns up at local midnight with Today left open', (
    tester,
  ) async {
    // 23:59:00 in Manila, the backup 29 days old.
    final (h, _, _) = await _open(
      tester,
      now: '2026-10-13 15:59',
      prepare: (h, _) => _savedAt(h, 29),
    );
    expect(_nudge, findsNothing);
    await elapse(
      tester,
      h,
      const Duration(seconds: 59),
      step: const Duration(seconds: 59),
    );
    await settleUi(tester);
    expect(_nudge, findsNothing);
    await elapse(tester, h, const Duration(seconds: 2));
    await elapse(tester, h, Duration.zero);
    await settleUi(tester);
    expect(_nudge, findsOneWidget);
  });

  testWidgets('it turns up on resume after days away', (tester) async {
    final (h, _, _) = await _open(tester, prepare: (h, _) => _savedAt(h, 28));
    expect(_nudge, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    h.advance(const Duration(days: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settleUi(tester);
    appContainer(tester).read(planAttentionProvider.notifier).clear();
    await settleUi(tester);
    expect(_nudge, findsOneWidget);
  });

  testWidgets('"Later" puts it away for 30 days, on this device only; a '
      'double tap writes once', (tester) async {
    final (h, _, _) = await _open(tester);
    final before = await _settings(tester, h);
    final version = await tester.runAsync(
      () => h.db.customSelect('SELECT value FROM data_version').getSingle(),
    );
    await tester.runAsync(
      () => h.db.customStatement('CREATE TABLE writes (n INTEGER); '),
    );
    await tester.runAsync(
      () => h.db.customStatement(
        'CREATE TRIGGER count_later AFTER UPDATE ON settings '
        'BEGIN INSERT INTO writes VALUES (1); END',
      ),
    );
    await tester.tap(find.text(_later));
    await tester.tap(find.text(_later));
    await settleUi(tester);
    expect(_nudge, findsNothing);

    final after = await _settings(tester, h);
    expect(after, {
      ...before,
      'backup_nudge_dismissed_at': h.now.millisecondsSinceEpoch,
    });
    final written = await tester.runAsync(
      () => h.db.customSelect('SELECT COUNT(*) n FROM writes').getSingle(),
    );
    expect(written!.data['n'], 1);
    final then = await tester.runAsync(
      () => h.db.customSelect('SELECT value FROM data_version').getSingle(),
    );
    expect(then!.data, version!.data);
  }, variant: bothPlatforms);

  testWidgets('a failed "Later" says so with its code and keeps the banner', (
    tester,
  ) async {
    final (h, _, _) = await _open(tester);
    await tester.runAsync(
      () => h.db.customStatement(
        'CREATE TRIGGER no_later BEFORE UPDATE ON settings '
        "BEGIN SELECT RAISE(ABORT, 'full'); END",
      ),
    );
    await tester.tap(find.text(_later));
    await settleUi(tester);
    expect(find.textContaining('(SEM-DB-'), findsOneWidget);
    expect(_nudge, findsOneWidget);
    // And it works once the disk does.
    await tester.runAsync(() => h.db.customStatement('DROP TRIGGER no_later'));
    await tester.tap(find.text(_later));
    await settleUi(tester);
    expect(_nudge, findsNothing);
  }, variant: bothPlatforms);

  testWidgets('"Back up now" opens Backup once, even tapped twice; a saved '
      'backup ends the reminder', (tester) async {
    final (_, _, gateway) = await _open(tester);
    await tester.tap(find.text(_backUp));
    await tester.tap(find.text(_backUp), warnIfMissed: false);
    await tester.pump();
    await tester.tap(find.text(_backUp), warnIfMissed: false);
    await settleUi(tester);
    expect(find.byType(BackupScreen), findsOneWidget);
    await tester.tap(appButton(AppButtonKind.filled, _backUp));
    await settleUi(tester);
    expect(find.text(BackupCopy.saved), findsOneWidget);
    expect(gateway.calls, hasLength(1));

    await tester.pageBack();
    await settleUi(tester);
    // One Back is enough: only one Backup page was opened.
    expect(find.byType(BackupScreen), findsNothing);
    expect(find.text('Today'), findsWidgets);
    expect(_nudge, findsNothing);
  }, variant: bothPlatforms);

  for (final (name, fails) in [('cancelled', false), ('failed', true)]) {
    testWidgets('a $name save leaves the reminder', (tester) async {
      final (_, _, gateway) = await _open(tester);
      gateway
        ..saves = false
        ..fails = fails;
      await tester.tap(find.text(_backUp));
      await settleUi(tester);
      await tester.tap(appButton(AppButtonKind.filled, _backUp));
      await settleUi(tester);
      expect(
        find.textContaining('SEM-BACKUP-021'),
        fails ? findsOneWidget : findsNothing,
      );
      if (fails) {
        await tester.tap(find.text('OK'));
        await settleUi(tester);
      }
      await tester.pageBack();
      await settleUi(tester);
      expect(_nudge, findsOneWidget);
    }, variant: bothPlatforms);
  }

  testWidgets('a restore under an open Today puts the reminder away for 30 '
      'days, though the restored tasks are old', (tester) async {
    final h = todayHarness();
    // Older than the grace week, and due far off: no overdue banner later.
    final source = todayHarness(now: '2026-10-01 07:00');
    await tester.runAsync(() async {
      await source.addDailyWindow(16 * 60, 21 * 60);
      await source.addTask('Thesis', date: '2027-06-01');
    });
    final document = await tester.runAsync(
      () => BackupRepository(source.db, clock: source.clock).read(),
    );
    await seedEssay(tester, h);
    await pumpToday(tester, h, backedUp: false);
    await settleUi(tester);
    expect(_nudge, findsOneWidget);

    await seed(
      tester,
      () => BackupRepository(h.db, clock: h.clock).restore(document!),
    );
    Future<void> settle() async {
      await settleUi(tester);
      appContainer(tester).read(planAttentionProvider.notifier).clear();
      await settleUi(tester);
    }

    await settle();
    expect(find.textContaining('Thesis'), findsWidgets);
    expect(_nudge, findsNothing);

    Future<void> later(int days) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      h.advance(Duration(days: days));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle();
    }

    await later(29);
    expect(_nudge, findsNothing);
    await later(1);
    expect(_nudge, findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('the plan banner outranks it; it shows once that is gone', (
    tester,
  ) async {
    await _open(tester);
    final attention = appContainer(tester).read(planAttentionProvider.notifier);
    attention.raise(AttentionKind.sessionSkipped, 'x');
    await settleUi(tester);
    expect(find.text(_planBanner), findsOneWidget);
    expect(_nudge, findsNothing);
    expect(find.byType(AttentionBanner), findsOneWidget);
    attention.clear();
    await settleUi(tester);
    expect(find.text(_planBanner), findsNothing);
    expect(_nudge, findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('the overdue banner outranks it; it shows once that is gone', (
    tester,
  ) async {
    final (h, task, _) = await _open(
      tester,
      prepare: (h, _) async {
        await h.addTask('Late', date: '2026-10-12');
      },
    );
    expect(find.text(_overdue), findsOneWidget);
    expect(_nudge, findsNothing);
    expect(find.byType(AttentionBanner), findsOneWidget);
    await seed(tester, () async {
      final late = (await h.tasks.watchAll().first).firstWhere(
        (i) => i.task.id != task,
      );
      await h.tasks.complete(late.task.id);
    });
    appContainer(tester).read(planAttentionProvider.notifier).clear();
    await settleUi(tester);
    expect(find.text(_overdue), findsNothing);
    expect(_nudge, findsOneWidget);
  });

  testWidgets('it stays while a session runs, like the other banners', (
    tester,
  ) async {
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    await runningSession(tester, h, task);
    await pumpToday(tester, h, backedUp: false);
    await settleUi(tester);
    expect(_nudge, findsOneWidget);
  });

  testWidgets('not during onboarding', (tester) async {
    final db = await testDatabase(tester, seed: true);
    await tester.runAsync(
      () =>
          db.customStatement('UPDATE settings SET onboarding_completed_at = 0'),
    );
    await pumpApp(tester, database: db, onboarding: true);
    expect(_nudge, findsNothing);
    expect(find.text('Today'), findsNothing);
  });

  testWidgets('a screen reader hears it once, after the next action, with '
      'named buttons', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    final announced = [for (final a in tester.takeAnnouncements()) a.message];
    expect(announced, [if (isIos) _title]);
    expect(tester.getSemantics(_nudge).flagsCollection.isLiveRegion, !isIos);
    // A rebuild, another tab and back, and a wider window say nothing more.
    await goToTab(tester, 'Tasks');
    await goToTab(tester, 'Today');
    setWindowSize(tester, 1024);
    await settleUi(tester);
    expect(tester.takeAnnouncements(), isEmpty);
    expect(tester.getSemantics(_nudge).flagsCollection.isLiveRegion, isFalse);

    final spoken = spokenNodes(tester);
    int at(String words) => spoken.indexWhere((s) => s.contains(words));
    expect(spoken.where((s) => s.contains(_title)), hasLength(1));
    expect(at('Next deadline'), lessThan(at(_title)));
    // Title then message, read together.
    expect(spoken[at(_title)], '$_title\n$_message');
    expect(at(_title), lessThan(at(_backUp)));
    expect(at(_backUp), lessThan(at(_later)));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(
      tester,
      meetsGuideline(isIos ? iOSTapTargetGuideline : androidTapTargetGuideline),
    );
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('the keyboard reaches both actions, shows where it is, and '
      'Enter on "Later" works', (tester) async {
    await _open(tester);
    Future<bool> tabTo(String label) async {
      for (var i = 0; i < 30; i++) {
        await tab(tester);
        final node = FocusManager.instance.primaryFocus!;
        if (describeFocus(node).contains(label)) return true;
      }
      return false;
    }

    expect(await tabTo(_backUp), isTrue);
    await tab(tester);
    expect(
      describeFocus(FocusManager.instance.primaryFocus!),
      contains(_later),
    );
    final (stops, problems) = await keyboardWalk(tester);
    expect(problems, isEmpty);
    expect(stops, greaterThan(2));
    expect(await tabTo(_later), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settleUi(tester);
    expect(_nudge, findsNothing);
  }, variant: bothPlatforms);

  for (final brightness in Brightness.values) {
    testWidgets('fits 320 dp at text 1.0 to 3.0, ${brightness.name}', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(tester, width: 320, height: 1600);
      for (final scale in [1.0, 1.3, 2.0, 3.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await settleUi(tester);
        expect(tester.takeException(), isNull, reason: '$scale');
        for (final words in [_title, _message, _backUp, _later]) {
          final rect = tester.getRect(find.text(words));
          expect(rect.left, greaterThanOrEqualTo(0), reason: '$words $scale');
          expect(rect.right, lessThanOrEqualTo(320), reason: '$words $scale');
          await tester.ensureVisible(find.text(words));
          await tester.pump();
        }
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
    }, variant: bothPlatforms);
  }

  // The whole app, so it can be started again on the same database.
  testWidgets('it comes once the last task is completed, though the reason '
      'behind the plan banner stays: at once, after a restart and 60 days on', (
    tester,
  ) async {
    final h = todayHarness();
    final db = h.db;
    await seedEssay(tester, h);
    await tester.runAsync(() async {
      await db.customStatement(
        'UPDATE settings SET onboarding_completed_at = 1',
      );
      await age(h);
    });
    var now = h.now;
    setWindowSize(tester, 400);
    await tester.pumpWidget(
      AppHost(
        files: DbFiles(Directory.systemTemp),
        openDatabase: openDatabaseSafely,
        log: ErrorLog(),
        initial: DatabaseOpenResult.opened(db),
        overrides: [
          clockProvider.overrideWithValue(Clock(() => now)),
          zoneConverterProvider.overrideWithValue(h.zone),
        ],
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await settleUi(tester);
    // An open task and no plan: the plan banner has the slot.
    expect(find.text(_planBanner), findsOneWidget);
    expect(_nudge, findsNothing);

    await goToTab(tester, 'Tasks');
    await tester.tap(find.byTooltip('Mark Essay complete'));
    await settleUi(tester);
    await goToTab(tester, 'Today');
    await settleUi(tester);

    Future<void> expectReminder(String when) async {
      // The reason is still there, with nothing to draw.
      expect(
        appContainer(tester).read(planAttentionProvider).needsAttention,
        isTrue,
        reason: when,
      );
      expect(find.text(_planBanner), findsNothing, reason: when);
      expect(_nudge, findsOneWidget, reason: when);
    }

    Future<void> restart() async {
      appContainer(tester).read(dataReplacedProvider)();
      await settleUi(tester);
    }

    await expectReminder('at once');
    await restart();
    await expectReminder('after a restart');
    now = now.add(const Duration(days: 60));
    await restart();
    await expectReminder('60 days later');
  }, variant: bothPlatforms);

  testWidgets('the plan banner is announced again when it comes back after '
      'there was nothing to draw', (tester) async {
    final (h, task, _) = await _open(tester);
    appContainer(tester)
        .read(planAttentionProvider.notifier)
        .raise(AttentionKind.studyNow, 'x');
    await settleUi(tester);
    List<String> said() => [
      for (final a in tester.takeAnnouncements()) a.message,
    ];
    expect(said(), contains(_planBanner));
    await seed(tester, () => h.tasks.complete(task));
    await settleUi(tester);
    expect(find.text(_planBanner), findsNothing);
    said();
    await seed(tester, () => h.addTask('More', date: '2027-01-01'));
    await settleUi(tester);
    expect(said(), [_planBanner]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Today is never drawn without it first: it waits for what the '
      'reminder reads', (tester) async {
    final h = todayHarness();
    await seedEssay(tester, h);
    final facts = StreamController<BackupNudgeFacts>();
    await pumpToday(
      tester,
      h,
      backedUp: false,
      overrides: [backupNudgeFactsProvider.overrideWith((ref) => facts.stream)],
    );
    // Everything else has long been read.
    await settleUi(tester);
    expect(find.byType(NextActionBlock), findsNothing);
    facts.add((lastExportAt: null, dismissedAt: null, firstTaskAt: null));
    var frames = 0;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byType(NextActionBlock).evaluate().isEmpty) continue;
      frames++;
      expect(_nudge, findsOneWidget, reason: 'frame $i');
    }
    expect(frames, greaterThan(0));
  }, variant: bothPlatforms);

  testWidgets('when what the reminder reads cannot be read, Today shows '
      'without it', (tester) async {
    final h = todayHarness();
    await seedEssay(tester, h);
    await pumpToday(
      tester,
      h,
      backedUp: false,
      overrides: [
        backupNudgeFactsProvider.overrideWith(
          (ref) => Stream.error(StateError('no')),
        ),
      ],
    );
    await settleUi(tester);
    expect(find.byType(NextActionBlock), findsOneWidget);
    expect(find.text('Next deadlines'), findsOneWidget);
    expect(find.byType(ErrorState), findsNothing);
    expect(_nudge, findsNothing);
  }, variant: bothPlatforms);

  testWidgets('"Back up now" works again after Back without saving', (
    tester,
  ) async {
    await _open(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text(_backUp));
      await settleUi(tester);
      expect(find.byType(BackupScreen), findsOneWidget, reason: 'time $i');
      await tester.pageBack();
      await settleUi(tester);
      expect(find.byType(BackupScreen), findsNothing);
    }
  }, variant: bothPlatforms);

  testWidgets('30 days after "Later" it is back and is announced again', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    // Due far off, so no overdue banner outranks it a month on.
    final h = todayHarness();
    await tester.runAsync(() async {
      await h.addDailyWindow(16 * 60, 21 * 60);
      await h.addTask('Thesis', date: '2027-06-01');
    });
    await pumpToday(tester, h, backedUp: false);
    await settleUi(tester);
    expect(tester.takeAnnouncements().map((a) => a.message), [
      if (isIos) _title,
    ]);
    await tester.tap(find.text(_later));
    await settleUi(tester);
    expect(_nudge, findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    h.advance(const Duration(days: 30));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settleUi(tester);
    appContainer(tester).read(planAttentionProvider.notifier).clear();
    await settleUi(tester);
    expect(_nudge, findsOneWidget);
    expect(tester.takeAnnouncements().map((a) => a.message), [
      if (isIos) _title,
    ]);
    expect(tester.getSemantics(_nudge).flagsCollection.isLiveRegion, !isIos);
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('"Later" is not left dead when the banner stays', (tester) async {
    var writes = 0;
    final h = todayHarness();
    await seedEssay(tester, h);
    await pumpToday(
      tester,
      h,
      backedUp: false,
      overrides: [
        backupRepositoryProvider.overrideWith(
          (ref) => _Unchanged(h.db, clock: h.clock, onLater: () => writes++),
        ),
      ],
    );
    await settleUi(tester);
    await tester.tap(find.text(_later));
    await settleUi(tester);
    expect(_nudge, findsOneWidget);
    await tester.tap(find.text(_later));
    await settleUi(tester);
    expect(writes, 2);
  });

  testWidgets('after "Later" the keyboard is on what follows the banner', (
    tester,
  ) async {
    await _open(tester);
    for (var i = 0; i < 30; i++) {
      await tab(tester);
      if (describeFocus(FocusManager.instance.primaryFocus!).contains(_later)) {
        break;
      }
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settleUi(tester);
    expect(_nudge, findsNothing);
    final node = FocusManager.instance.primaryFocus!;
    // The first deadline, the next control down.
    expect(describeFocus(node), contains('Biology'));
  }, variant: bothPlatforms);

  testWidgets('a tap on "Later" with nothing focused focuses nothing', (
    tester,
  ) async {
    await _open(tester);
    expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
    await tester.tap(find.text(_later));
    await settleUi(tester);
    expect(_nudge, findsNothing);
    expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
  }, variant: bothPlatforms);

  testWidgets('a tap on "Later" leaves focus that is elsewhere', (
    tester,
  ) async {
    await _open(tester);
    for (var i = 0; i < 30; i++) {
      await tab(tester);
      if (describeFocus(FocusManager.instance.primaryFocus!)
          .contains('Study now')) {
        break;
      }
    }
    final node = FocusManager.instance.primaryFocus!;
    expect(describeFocus(node), contains('Study now'));
    await tester.tap(find.text(_later));
    await settleUi(tester);
    expect(_nudge, findsNothing);
    expect(FocusManager.instance.primaryFocus, same(node));
  }, variant: bothPlatforms);

  testWidgets('with every task done but a session still planned, the plan '
      'banner has the slot, on Today and Plan', (tester) async {
    await _open(
      tester,
      prepare: (h, task) async {
        await h.addSession(task, '2026-10-14', 18, 0);
        await h.tasks.complete(task);
      },
    );
    appContainer(tester)
        .read(planAttentionProvider.notifier)
        .raise(AttentionKind.taskCompleted, 'x');
    await settleUi(tester);
    expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
    expect(_nudge, findsNothing);
    await goToTab(tester, 'Plan');
    await settleUi(tester);
    expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('on a tablet it sits in the column of the next action', (
    tester,
  ) async {
    await _open(tester, width: 1024, height: 768);
    expect(_nudge, findsOneWidget);
    expect(tester.getRect(find.byType(AttentionBanner)).right, lessThan(700));
  }, variant: bothPlatforms);
}
