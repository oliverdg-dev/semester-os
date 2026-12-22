import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/features/onboarding/domain/onboarding.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';

import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/ui_helpers.dart';

/// A real kill and reopen: the database is a file, built in `runAsync`, and
/// every wait is a real one (LEARNING: a file database answers from another
/// isolate).
void main() {
  late Directory dir;
  late File file;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('onboarding_restart');
    file = File('${dir.path}/semesteros.db');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  });

  Future<PlanHarness> open(WidgetTester tester) async {
    final db = (await tester.runAsync(() async => AppDatabase.file(file)))!;
    return PlanHarness(now: '2026-10-12 01:00', database: db);
  }

  /// Pumps until [finder] is on screen: the first frame waits for a read.
  Future<void> until(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets);
  }

  Future<void> kill(WidgetTester tester, PlanHarness h) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => h.db.close().timeout(const Duration(seconds: 5)),
    );
  }

  /// Taps [label] and waits for [next] (the write goes through the isolate).
  Future<void> tapUntil(WidgetTester tester, String label, Finder next) async {
    await tester.ensureVisible(find.text(label).first);
    await tester.pump();
    await tester.tap(find.text(label).first);
    await until(tester, next);
    await tester.pumpAndSettle();
  }

  Future<List<(int, int, int)>> windows(
    WidgetTester tester,
    PlanHarness h,
  ) async => (await tester.runAsync(
    () async => [
      for (final w in await h.availability.windows())
        (w.dayOfWeek, w.startMinute, w.endMinute),
    ],
  ))!;

  testWidgets('killed before Get started: a fresh run shows Welcome again', (
    tester,
  ) async {
    var h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text(OnboardingCopy.welcomeHeadline));
    await kill(tester, h);

    h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text(OnboardingCopy.welcomeHeadline));
    await kill(tester, h);
  }, variant: bothPlatforms);

  testWidgets('killed after Get started: reopens at the study times step, '
      'Back reaches Welcome', (tester) async {
    var h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text(OnboardingCopy.getStarted));
    await tapUntil(
      tester,
      OnboardingCopy.getStarted,
      find.text(OnboardingCopy.studyTimesHeadline),
    );
    await kill(tester, h);

    h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text(OnboardingCopy.studyTimesHeadline));
    expect(find.text(OnboardingCopy.welcomeHeadline), findsNothing);
    await tester.tap(
      find.byType(isIos ? CupertinoNavigationBarBackButton : BackButton),
    );
    await tester.pumpAndSettle();
    expect(find.text(OnboardingCopy.welcomeHeadline), findsOneWidget);
    await kill(tester, h);
  }, variant: bothPlatforms);

  testWidgets('killed after the presets were written: onboarding is offered '
      'again and the times are not written twice', (tester) async {
    var h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text(OnboardingCopy.getStarted));
    await tapUntil(
      tester,
      OnboardingCopy.getStarted,
      find.text(OnboardingCopy.studyTimesHeadline),
    );
    await tester.tap(find.text(StudyPreset.weekdayEvenings.label));
    await tester.pumpAndSettle();
    await tapUntil(
      tester,
      OnboardingCopy.continueLabel,
      find.text(OnboardingCopy.rhythmHeadline),
    );
    final before = await windows(tester, h);
    expect(before, hasLength(5));
    await kill(tester, h);

    h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text(OnboardingCopy.studyTimesHeadline));
    expect(await windows(tester, h), before, reason: 'kept');
    await tester.tap(find.text(StudyPreset.weekdayEvenings.label));
    await tester.pumpAndSettle();
    await tapUntil(
      tester,
      OnboardingCopy.continueLabel,
      find.text(OnboardingCopy.rhythmHeadline),
    );
    expect(await windows(tester, h), before, reason: 'the same five, once');
    final rows = (await tester.runAsync(
      () => h.db.customSelect('SELECT id FROM availability').get(),
    ))!;
    expect(rows, hasLength(5));
    await kill(tester, h);
  }, variant: bothPlatforms);

  testWidgets('killed after Skip: reopens on Today with the link and the '
      'five rows', (tester) async {
    var h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text(OnboardingCopy.skip));
    await tapUntil(
      tester,
      OnboardingCopy.skip,
      find.text(OnboardingCopy.editStudyTimes),
    );
    await kill(tester, h);

    h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text(OnboardingCopy.editStudyTimes));
    expect(find.text(OnboardingCopy.welcomeHeadline), findsNothing);
    expect(await windows(tester, h), hasLength(5));
    await kill(tester, h);
  }, variant: bothPlatforms);

  testWidgets('killed after the last Continue: reopens on Today, no '
      'onboarding, the choices kept', (tester) async {
    var h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text(OnboardingCopy.getStarted));
    await tapUntil(
      tester,
      OnboardingCopy.getStarted,
      find.text(OnboardingCopy.studyTimesHeadline),
    );
    await tapUntil(
      tester,
      OnboardingCopy.continueLabel,
      find.text(OnboardingCopy.rhythmHeadline),
    );
    await tester.tap(find.text('25 m'));
    await tester.pumpAndSettle();
    await tapUntil(
      tester,
      OnboardingCopy.continueLabel,
      find.text(OnboardingCopy.limitsHeadline),
    );
    await tester.tap(find.text(OnboardingCopy.themeDark));
    await tester.pumpAndSettle();
    await tapUntil(
      tester,
      OnboardingCopy.continueLabel,
      find.text('Quick add'),
    );
    await kill(tester, h);

    h = await open(tester);
    await pumpOnboarding(tester, h, settle: false);
    await until(tester, find.text('Add your first deadline'));
    expect(find.text(OnboardingCopy.welcomeHeadline), findsNothing);
    final row = (await tester.runAsync(
      () => h.db
          .customSelect(
            'SELECT preferred_session_minutes AS s, theme_mode AS t FROM settings',
          )
          .getSingle(),
    ))!;
    expect(row.read<int>('s'), 25);
    expect(row.read<String>('t'), 'dark');
    await kill(tester, h);
  }, variant: bothPlatforms);
}
