import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';

import '../../support/plan_harness.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// A real restart with a session in progress: the mini bar and the timer come
/// back from the stored columns alone. Same method as
/// `today_reopen_test.dart`: a database file, built in `runAsync`, real waits.
void main() {
  late Directory dir;
  late File file;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('session_restart');
    file = File('${dir.path}/semesteros.db');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  });

  Future<PlanHarness> open(WidgetTester tester, String now) async {
    final db = (await tester.runAsync(() async => AppDatabase.file(file)))!;
    return PlanHarness(now: now, database: db);
  }

  Future<void> until(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets, reason: 'waited for it: ${texts(tester)}');
  }

  Future<void> kill(WidgetTester tester, PlanHarness h) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => h.db.close().timeout(const Duration(seconds: 5)),
    );
  }

  testWidgets('active: closed and reopened 20 minutes later, the bar shows '
      'the running time on any tab and opens the timer', (tester) async {
    var h = await open(tester, '2026-10-13 07:00');
    final task = await seedEssay(tester, h);
    await seed(tester, () => h.addSession(task, '2026-10-13', 15, 0));
    await pumpToday(tester, h);
    await until(tester, find.text('Start now'));
    await tester.tap(find.text('Start now'));
    // Today hides the bar; look for it from the Plan tab.
    await until(tester, blockText('Pause'));
    await goToTab(tester, 'Plan');
    await until(tester, barText('Pause'));
    await kill(tester, h);

    h = await open(tester, '2026-10-13 07:20');
    await pumpToday(tester, h);
    await until(tester, blockText('Pause'));
    await goToTab(tester, 'Insights');
    expect(barShown(tester), isTrue);
    expect(barText('20 m of 1 h'), findsOneWidget);
    await tester.tap(miniBar);
    await settleUi(tester);
    await until(tester, find.text('Study timer'));
    expect(find.text('20:00'), findsOneWidget);
    expect(barShown(tester), isFalse);
    await kill(tester, h);
  }, variant: bothPlatforms);

  testWidgets('paused: reopened two hours later the time is kept and does '
      'not grow; Resume continues from it', (tester) async {
    var h = await open(tester, '2026-10-13 07:00');
    final task = await seedEssay(tester, h);
    await seed(tester, () => h.addSession(task, '2026-10-13', 15, 0));
    await pumpToday(tester, h);
    await until(tester, find.text('Start now'));
    await tester.tap(find.text('Start now'));
    // Today hides the bar; look for it from the Plan tab.
    await until(tester, blockText('Pause'));
    await goToTab(tester, 'Plan');
    await until(tester, barText('Pause'));
    h.advance(const Duration(minutes: 4));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(
      find.descendant(of: miniBar, matching: find.text('Pause')),
    );
    await until(tester, barText('Resume'));
    await kill(tester, h);

    h = await open(tester, '2026-10-13 09:00');
    await pumpToday(tester, h);
    await until(tester, blockText('Resume'));
    await goToTab(tester, 'Tasks');
    expect(barText('4 m so far'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(seconds: 30));
    expect(barText('4 m so far'), findsOneWidget, reason: 'paused: no growth');
    await tester.tap(barText('Resume'));
    await until(tester, barText('Pause'));
    h.advance(const Duration(minutes: 1));
    await until(tester, barText('5 m of 1 h'));
    await kill(tester, h);
  }, variant: bothPlatforms);
}
