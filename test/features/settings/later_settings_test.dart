import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_widgets.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/data/scheduling_settings_repository.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/settings/application/settings_providers.dart';
import 'package:semester_os/features/settings/data/settings_repository.dart';

import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Settings changes what onboarding promised could be changed later: session
/// length, break, daily limit (Planning defaults) and theme.
class _FailingScheduling extends SchedulingSettingsRepository {
  _FailingScheduling(super.db, {required super.clock});

  @override
  Future<SchedulingSettings> save(SchedulingSettings settings) async =>
      throw const DatabaseWriteFailure();
}

class _FailingTheme extends SettingsRepository {
  _FailingTheme(super.db, {required super.clock});

  @override
  Future<void> saveTheme(ThemePreference theme) async =>
      throw const DatabaseWriteFailure();
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(
    isIos
        ? find.bySemanticsLabel('Settings').first
        : find.byTooltip('Settings'),
  );
  await tester.pumpAndSettle();
}

/// Taps [label] inside the control headed [header].
Future<void> choose(WidgetTester tester, String header, String label) async {
  final target = find.descendant(
    of: find.byWidgetPredicate((w) => w is MinutesChoice && w.header == header),
    matching: find.text(label),
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> chooseTheme(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(ThemeChoice), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
}

Brightness brightnessOf(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).last)).brightness;

/// (session, break, daily limit) chosen on the Planning defaults page.
(int, int, int) shown(WidgetTester tester) => (
  selectedMinutes(tester, 0),
  selectedMinutes(tester, 1),
  selectedMinutes(tester, 2),
);

Future<void> setStored(
  WidgetTester tester,
  PlanHarness h,
  int session,
  int breaks,
  int limit,
) => tester.runAsync(
  () => h.scheduling.save(
    SchedulingSettings.standard.copyWith(
      preferredSessionMinutes: session,
      breakMinutes: breaks,
      dailyLimitMinutes: limit,
    ),
  ),
);

Future<PlanHarness> openDefaults(
  WidgetTester tester, {
  Future<void> Function(PlanHarness h)? seed,
  double width = 400,
}) async {
  final h = PlanHarness(now: '2026-10-12 01:00');
  if (seed != null) await tester.runAsync(() => seed(h));
  await pumpApp(
    tester,
    width: width,
    height: 2000,
    database: h.db,
    clock: h.clock,
  );
  await openPlanningDefaults(tester);
  return h;
}

void main() {
  group('planning defaults', () {
    for (final (header, label, expected) in [
      (OnboardingCopy.sessionHeader, '25 m', (25, 10, 240)),
      (OnboardingCopy.sessionHeader, '1 h 30 m', (90, 10, 240)),
      (OnboardingCopy.breakHeader, '5 m', (50, 5, 240)),
      (OnboardingCopy.breakHeader, '15 m', (50, 15, 240)),
      (OnboardingCopy.limitHeader, '2 h', (50, 10, 120)),
      (OnboardingCopy.limitHeader, '6 h', (50, 10, 360)),
    ]) {
      testWidgets('$header $label is saved and shown again', (tester) async {
        final h = await openDefaults(tester);
        expect(shown(tester), (50, 10, 240));
        await choose(tester, header, label);
        await save(tester);
        final c = await storedChoices(tester, h);
        expect((c.$1, c.$2, c.$3), expected);
        await tester.tap(find.text('Planning defaults'));
        await tester.pumpAndSettle();
        expect(shown(tester), expected);
      }, variant: bothPlatforms);
    }

    testWidgets('stored values outside the options are shown as they are, and '
        'saving something else keeps them', (tester) async {
      final h = await openDefaults(
        tester,
        seed: (h) => h.scheduling.save(
          SchedulingSettings.standard.copyWith(
            preferredSessionMinutes: 45,
            breakMinutes: 0,
            dailyLimitMinutes: 500,
          ),
        ),
      );
      expect(shown(tester), (45, 0, 500));
      expect(find.text('45 m'), findsOneWidget);
      expect(find.text('8 h 20 m'), findsOneWidget);
      final before = await dataVersionOf(h.db);

      // Another field on the same page.
      await tester.enterText(find.byType(EditableText).first, '100');
      await save(tester);
      var c = await storedChoices(tester, h);
      expect((c.$1, c.$2, c.$3), (45, 0, 500));
      expect(
        (await tester.runAsync(() => dataVersionOf(h.db))),
        before,
        reason: 'nothing the scheduler reads changed',
      );

      // Picking another, and the stored one is still there to go back to.
      await tester.tap(find.text('Planning defaults'));
      await tester.pumpAndSettle();
      await choose(tester, OnboardingCopy.sessionHeader, '50 m');
      expect(find.text('45 m'), findsOneWidget);
      await choose(tester, OnboardingCopy.sessionHeader, '45 m');
      await choose(tester, OnboardingCopy.limitHeader, '4 h');
      await save(tester);
      c = await storedChoices(tester, h);
      expect((c.$1, c.$2, c.$3), (45, 0, 240));
    }, variant: bothPlatforms);

    testWidgets('a skipped onboarding can still choose everything', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await tapText(tester, OnboardingCopy.skip);
      await openPlanningDefaults(tester);
      await choose(tester, OnboardingCopy.sessionHeader, '25 m');
      await choose(tester, OnboardingCopy.breakHeader, '15 m');
      await choose(tester, OnboardingCopy.limitHeader, '6 h');
      await save(tester);
      await chooseTheme(tester, OnboardingCopy.themeDark);
      expect(await storedChoices(tester, h), (25, 15, 360, 'dark'));
      expect(brightnessOf(tester), Brightness.dark);
    }, variant: bothPlatforms);

    testWidgets('a failed write keeps every old value and says so', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpApp(
        tester,
        height: 2000,
        database: h.db,
        clock: h.clock,
        overrides: [
          schedulingSettingsRepositoryProvider.overrideWithValue(
            _FailingScheduling(h.db, clock: h.clock),
          ),
        ],
      );
      await openPlanningDefaults(tester);
      final before = (await tester.runAsync(() => fullDump(h.db)))!;
      await tester.enterText(find.byType(EditableText).first, '100');
      await choose(tester, OnboardingCopy.limitHeader, '6 h');
      await save(tester);
      expect(find.textContaining('SEM-DB-003'), findsOneWidget);
      // One transaction: the estimate did not change either.
      expect(await tester.runAsync(() => fullDump(h.db)), before);
      expect(shown(tester), (50, 10, 360), reason: 'the choice stays to retry');
    }, variant: bothPlatforms);

    testWidgets('Back with a changed choice asks first', (tester) async {
      await openDefaults(tester);
      await choose(tester, OnboardingCopy.breakHeader, '5 m');
      await tester.tap(
        find.byType(BackButton).evaluate().isNotEmpty
            ? find.byType(BackButton)
            : find.bySemanticsLabel('Back'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Discard'), findsWidgets);
    }, variant: bothPlatforms);

    for (final (header, label) in [
      (OnboardingCopy.sessionHeader, '25 m'),
      (OnboardingCopy.breakHeader, '15 m'),
      (OnboardingCopy.limitHeader, '2 h'),
    ]) {
      testWidgets('a proposal open in review goes stale when "$header" '
          'changes, and no attention banner is raised', (tester) async {
        final h = PlanHarness(now: '2026-10-12 01:00');
        await seedStudent(tester, h);
        await pumpPlan(tester, h, width: 1024, height: 2000);
        await tapPlanAction(tester, PlanCopy.generatePlan);
        expect(reviewState(tester).hasProposal, isTrue);

        await openPlanningDefaults(tester);
        await choose(tester, header, label);
        await save(tester);
        await goToTab(tester, 'Plan');
        // Back out of Settings to the Plan page and its panel.
        while (find.text(PlanCopy.accept).evaluate().isEmpty) {
          await tester.pageBack();
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text(PlanCopy.accept));
        await tester.pumpAndSettle();
        expect(find.text('Your plan changed. Regenerate?'), findsOneWidget);
        expect(await tester.runAsync(h.liveSessions), isEmpty);
        expect(
          containerOf(tester).read(planAttentionProvider).reasons,
          isEmpty,
        );
      }, variant: bothPlatforms);
    }
  });

  group('theme', () {
    Future<PlanHarness> settings(WidgetTester tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpApp(tester, database: h.db, clock: h.clock);
      await openSettings(tester);
      return h;
    }

    testWidgets('applies at once: dark, light, then the system again', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final h = await settings(tester);
      final version = await tester.runAsync(() => dataVersionOf(h.db));
      expect(brightnessOf(tester), Brightness.dark);
      await chooseTheme(tester, OnboardingCopy.themeLight);
      expect(brightnessOf(tester), Brightness.light);
      expect((await storedChoices(tester, h)).$4, 'light');
      await chooseTheme(tester, OnboardingCopy.themeDark);
      expect(brightnessOf(tester), Brightness.dark);
      await chooseTheme(tester, OnboardingCopy.themeSystem);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(brightnessOf(tester), Brightness.light);
      expect((await storedChoices(tester, h)).$4, 'system');
      expect(await tester.runAsync(() => dataVersionOf(h.db)), version);
    }, variant: bothPlatforms);

    testWidgets('a failed write keeps the old theme and says so', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpApp(
        tester,
        database: h.db,
        clock: h.clock,
        overrides: [
          settingsRepositoryProvider.overrideWithValue(
            _FailingTheme(h.db, clock: h.clock),
          ),
        ],
      );
      await openSettings(tester);
      await chooseTheme(tester, OnboardingCopy.themeDark);
      expect(brightnessOf(tester), Brightness.light);
      expect((await storedChoices(tester, h)).$4, 'system');
      expect(find.textContaining('SEM-DB-003'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('guidelines, ${dark ? 'dark' : 'light'} at $scale: Settings '
          'and Planning defaults', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = PlanHarness(now: '2026-10-12 01:00');
        // Four segments, the widest case.
        await setStored(tester, h, 45, 0, 500);
        await pumpApp(
          tester,
          width: 360,
          height: 2400,
          database: h.db,
          clock: h.clock,
        );
        await openSettings(tester);
        final handle = tester.ensureSemantics();
        Future<void> check() async {
          expect(tester.takeException(), isNull);
          await expectLater(
            tester,
            meetsGuideline(
              isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
            ),
          );
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        }

        await check();
        await tester.ensureVisible(find.text('Planning defaults'));
        await tester.tap(find.text('Planning defaults'));
        await tester.pumpAndSettle();
        await check();
        handle.dispose();
      }, variant: bothPlatforms);
    }
  }

  group('after a restart', () {
    testWidgets('theme and choices come back from the file', (tester) async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final dir = Directory.systemTemp.createTempSync('later_settings');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/semesteros.db');

      Future<PlanHarness> open() async {
        final db = (await tester.runAsync(() async => AppDatabase.file(file)))!;
        final h = PlanHarness(now: '2026-10-12 01:00', database: db);
        await pumpApp(
          tester,
          height: 2000,
          database: db,
          clock: h.clock,
          settle: false,
        );
        return h;
      }

      // Real waits: the file database answers from another isolate, so a
      // loading spinner would keep pumpAndSettle going for ever.
      Future<void> until(bool Function() ready) async {
        Future<void> step() async {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }

        for (var i = 0; i < 200 && !ready(); i++) {
          await step();
        }
        expect(ready(), isTrue);
        for (var i = 0; i < 20; i++) {
          await step();
        }
      }

      Future<void> kill(PlanHarness h) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(
          () => h.db.close().timeout(const Duration(seconds: 5)),
        );
      }

      var h = await open();
      await until(() => find.text('Today').evaluate().isNotEmpty);
      await openSettings(tester);
      await until(() => find.byType(ThemeChoice).evaluate().isNotEmpty);
      await chooseTheme(tester, OnboardingCopy.themeDark);
      await until(() => brightnessOf(tester) == Brightness.dark);
      await tester.tap(find.text('Planning defaults'));
      await until(() => find.byType(MinutesChoice).evaluate().isNotEmpty);
      await choose(tester, OnboardingCopy.limitHeader, '6 h');
      await tester.tap(find.text('Save'));
      await until(() => find.byType(MinutesChoice).evaluate().isEmpty);
      await kill(h);

      h = await open();
      await until(
        () =>
            find.text('Today').evaluate().isNotEmpty &&
            brightnessOf(tester) == Brightness.dark,
      );
      await openSettings(tester);
      await until(() => find.byType(ThemeChoice).evaluate().isNotEmpty);
      await tester.tap(find.text('Planning defaults'));
      await until(() => find.byType(MinutesChoice).evaluate().isNotEmpty);
      expect(shown(tester), (50, 10, 360));
      await kill(h);
    }, variant: bothPlatforms);
  });
}
