import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';

import '../../support/plan_harness.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// A real restart through the UI: the app runs on a database file, the widgets
/// and the file go away (what an OS kill leaves), and a second run opens the
/// same file at a later time. The file database answers from a background
/// isolate, so it is built in `runAsync` and every wait is real time in short
/// steps with a limit.
void main() {
  late Directory dir;
  late File file;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('today_reopen');
    file = File('${dir.path}/semesteros.db');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  });

  Future<PlanHarness> open(WidgetTester tester, String now) async {
    final db = (await tester.runAsync(() async => AppDatabase.file(file)))!;
    return PlanHarness(now: now, database: db);
  }

  /// Real time in 50 ms steps, with a pump after each, until [finder] shows.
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
    // The listeners are gone; closing the file must not wait on one.
    await tester.runAsync(
      () => h.db.close().timeout(const Duration(seconds: 5)),
    );
  }

  /// First run: a planned session at 15:00, started from Today at 15:00.
  Future<String> firstRun(WidgetTester tester) async {
    final h = await open(tester, '2026-10-13 07:00');
    final task = await seedEssay(tester, h);
    final session = await seed(
      tester,
      () => h.addSession(task, '2026-10-13', 15, 0),
    );
    await pumpToday(tester, h);
    await until(tester, find.text('Start now'));
    await tester.tap(find.text('Start now'));
    await until(tester, find.text('Studying Essay'));
    await kill(tester, h);
    return session.id;
  }

  testWidgets('paused, then closed and reopened two hours later: the studied '
      'time is kept and does not grow', (tester) async {
    var h = await open(tester, '2026-10-13 07:00');
    final task = await seedEssay(tester, h);
    await seed(tester, () => h.addSession(task, '2026-10-13', 15, 0));
    await pumpToday(tester, h);
    await until(tester, find.text('Start now'));
    await tester.tap(find.text('Start now'));
    await until(tester, blockText('Pause'));
    h.advance(const Duration(minutes: 4));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(blockText('Pause'));
    await until(tester, find.text('Paused: Essay'));
    expect(find.text('4:00 so far · Biology'), findsOneWidget);
    await kill(tester, h);

    h = await open(tester, '2026-10-13 09:00');
    await pumpToday(tester, h);
    await until(tester, find.text('Paused: Essay'));
    expect(find.text('4:00 so far · Biology'), findsOneWidget);
    expect(find.textContaining('Still studying'), findsNothing);
    await kill(tester, h);
  }, variant: bothPlatforms);

  testWidgets('active, reopened 119 minutes after the start: still running, '
      'no question', (tester) async {
    await firstRun(tester);
    final h = await open(tester, '2026-10-13 08:59');
    await pumpToday(tester, h);
    await until(tester, find.text('Studying Essay'));
    await settleUi(tester);
    expect(find.text('1:59:00 of 1 h · Biology'), findsOneWidget);
    expect(find.text('Still studying Essay?'), findsNothing);
    await kill(tester, h);
  }, variant: bothPlatforms);

  testWidgets('active, reopened 121 minutes after the start: "Still '
      'studying Essay?" with the plan prefilled', (tester) async {
    await firstRun(tester);
    final h = await open(tester, '2026-10-13 09:01');
    await pumpToday(tester, h);
    await until(tester, find.text('Still studying Essay?'));
    expect(fieldText(tester), '60');
    await tester.tap(find.text('Save'));
    await until(tester, find.text("Today's plan is done"));
    expect(find.text('1 h studied today'), findsWidgets);
    await kill(tester, h);
  }, variant: bothPlatforms);
}
