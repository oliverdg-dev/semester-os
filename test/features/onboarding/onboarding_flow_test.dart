import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/availability/presentation/study_times_copy.dart';
import 'package:semester_os/features/dashboard/presentation/today_copy.dart';
import 'package:semester_os/features/onboarding/application/onboarding_providers.dart';
import 'package:semester_os/features/onboarding/data/onboarding_repository.dart';
import 'package:semester_os/features/onboarding/domain/onboarding.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/study_times_ui.dart';
import '../../support/ui_helpers.dart';

/// First-run onboarding, walked through the real UI on both platforms. The
/// database is only read, to show what each step wrote.
const _weekdayEvenings = [
  (1, 1080, 1260),
  (2, 1080, 1260),
  (3, 1080, 1260),
  (4, 1080, 1260),
  (5, 1080, 1260),
];
const _weekends = [(6, 600, 960), (7, 600, 960)];

/// Counts the writes the screens ask for and can fail the first
/// [failApplyPresets] preset writes like a full disk.
class SpyRepository extends OnboardingRepository {
  SpyRepository(
    super.db, {
    required super.clock,
    required super.availability,
    this.failApplyPresets = 0,
  });

  int failApplyPresets;
  int applyCalls = 0;
  int finishCalls = 0;
  int skipCalls = 0;

  @override
  Future<void> applyPresets(Set<StudyPreset> presets) async {
    applyCalls++;
    if (failApplyPresets > 0) {
      failApplyPresets--;
      throw const DatabaseWriteFailure();
    }
    return super.applyPresets(presets);
  }

  @override
  Future<void> finish(SchedulingSettings choices, ThemePreference theme) {
    finishCalls++;
    return super.finish(choices, theme);
  }

  @override
  Future<void> skip() {
    skipCalls++;
    return super.skip();
  }
}

/// An override that puts a [SpyRepository] in the app; [spy] receives it.
Override spyOverride(void Function(SpyRepository) spy, {int failApply = 0}) =>
    onboardingRepositoryProvider.overrideWith((ref) {
      final repo = SpyRepository(
        ref.watch(appDatabaseProvider),
        clock: ref.watch(clockProvider),
        availability: ref.watch(availabilityRepositoryProvider),
        failApplyPresets: failApply,
      );
      spy(repo);
      return repo;
    });

void main() {
  testWidgets('fresh install opens onboarding, not Today', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await pumpOnboarding(tester, h);
    expect(find.text(OnboardingCopy.welcomeHeadline), findsOneWidget);
    expect(find.text(OnboardingCopy.welcomeBody), findsOneWidget);
    expect(find.text(OnboardingCopy.getStarted), findsOneWidget);
    expect(find.text(OnboardingCopy.skip), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(CupertinoTabBar), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(await storedMark(tester, h), isNull, reason: 'nothing written yet');
  }, variant: bothPlatforms);

  group('study time presets write exactly their windows', () {
    for (final (name, labels, expected) in [
      ('Weekday evenings', [StudyPreset.weekdayEvenings], _weekdayEvenings),
      ('Weekends', [StudyPreset.weekends], _weekends),
      (
        'both presets',
        [StudyPreset.weekdayEvenings, StudyPreset.weekends],
        [..._weekdayEvenings, ..._weekends],
      ),
      ('no preset', <StudyPreset>[], <(int, int, int)>[]),
    ]) {
      testWidgets(name, (tester) async {
        final h = PlanHarness(now: '2026-10-12 01:00');
        await pumpOnboarding(tester, h);
        await getStarted(tester);
        expect(find.text(OnboardingCopy.studyTimesHeadline), findsOneWidget);
        for (final p in labels) {
          await tapText(tester, p.label);
        }
        expect(
          await windowsOf(tester, h),
          isEmpty,
          reason: 'not before Continue',
        );
        await tapText(tester, OnboardingCopy.continueLabel);
        expect(await windowsOf(tester, h), expected);
        expect(find.text(OnboardingCopy.rhythmHeadline), findsOneWidget);
        expect(await storedMark(tester, h), 0, reason: 'started, not finished');
      }, variant: bothPlatforms);
    }
  });

  testWidgets('the presets are checked when ticked and unchecked when ticked '
      'again', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await pumpOnboarding(tester, h);
    await getStarted(tester);
    final handle = tester.ensureSemantics();
    bool checked(StudyPreset p) => presetChecked(tester, p);
    expect(checked(StudyPreset.weekends), isFalse);
    await tapText(tester, StudyPreset.weekends.label);
    expect(checked(StudyPreset.weekends), isTrue);
    await tapText(tester, StudyPreset.weekends.label);
    expect(checked(StudyPreset.weekends), isFalse);
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('Custom: the editor inside onboarding validates like Settings '
      'does, and Continue keeps what was set', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await pumpOnboarding(tester, h);
    await getStarted(tester);
    await tapText(tester, StudyPreset.weekends.label);
    await tapText(tester, OnboardingCopy.custom);
    // The same editor: seven day rows, copy, busy times.
    expect(find.text(StudyTimesCopy.copy), findsOneWidget);
    for (final day in ['Monday', 'Sunday']) {
      expect(addChip(day), findsOneWidget);
    }
    await addStudyTime(tester, 'Monday');
    expect(studyChip('Monday', '18:00', '21:00'), findsOneWidget);
    // The same time again overlaps: refused with the editor's message.
    await tapVisible(tester, addChip('Monday'));
    await tapSave(tester);
    expect(find.textContaining('overlaps another study time'), findsOneWidget);
    await tapBackButton(tester); // leaves the form: nothing typed to discard
    expect(await windowsOf(tester, h), [(1, 1080, 1260)]);
    await tapText(tester, OnboardingCopy.continueLabel);
    expect(find.text(OnboardingCopy.rhythmHeadline), findsOneWidget);
    // The preset ticked before Custom was dropped: only Monday exists.
    expect(await windowsOf(tester, h), [(1, 1080, 1260)]);
  }, variant: bothPlatforms);

  testWidgets('week start Sunday: presets still mean Monday to Friday and '
      'the weekend, the custom editor lists Sunday first', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await tester.runAsync(
      () => h.db.customStatement('UPDATE settings SET week_start_day = 7'),
    );
    await pumpOnboarding(tester, h);
    await getStarted(tester);
    await tapText(tester, StudyPreset.weekdayEvenings.label);
    await tapText(tester, StudyPreset.weekends.label);
    await tapText(tester, OnboardingCopy.continueLabel);
    expect(await windowsOf(tester, h), [..._weekdayEvenings, ..._weekends]);
    await tapBackButton(tester);
    await tapText(tester, OnboardingCopy.custom);
    final sunday = tester.getTopLeft(find.text('Sunday').first).dy;
    final monday = tester.getTopLeft(find.text('Monday').first).dy;
    expect(sunday, lessThan(monday));
  }, variant: bothPlatforms);

  group('Skip for now', () {
    testWidgets('writes exactly Monday to Friday 18:00-21:00, goes to Today '
        'and shows "Edit study times"', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await tapText(tester, OnboardingCopy.skip);
      expect(await windowsOf(tester, h), _weekdayEvenings);
      expect(find.text(OnboardingCopy.welcomeHeadline), findsNothing);
      expect(find.text('Today'), findsWidgets);
      expect(find.text(TodayCopy.noTasksHeadline), findsOneWidget);
      expect(find.text(OnboardingCopy.skippedNote), findsOneWidget);
      expect(find.text(OnboardingCopy.editStudyTimes), findsOneWidget);
      expect((await storedMark(tester, h))!, lessThan(0), reason: 'skipped');
    }, variant: bothPlatforms);

    testWidgets('"Edit study times" opens the editor, then the link is gone '
        'for good', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await tapText(tester, OnboardingCopy.skip);
      await tapText(tester, OnboardingCopy.editStudyTimes);
      expect(find.text(StudyTimesCopy.copy), findsOneWidget);
      expect(studyChip('Monday', '18:00', '21:00'), findsOneWidget);
      await tapBackButton(tester);
      expect(find.text(OnboardingCopy.editStudyTimes), findsNothing);
      expect((await storedMark(tester, h))!, greaterThan(0), reason: 'done');
    }, variant: bothPlatforms);

    testWidgets('the link also goes when the times are edited elsewhere', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await tapText(tester, OnboardingCopy.skip);
      expect(find.text(OnboardingCopy.editStudyTimes), findsOneWidget);
      await tester.runAsync(
        () => h.availability.addWindow(
          const StudyWindowInput(
            dayOfWeek: 6,
            startMinute: 600,
            endMinute: 720,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(OnboardingCopy.editStudyTimes), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('the default times are enough to plan: Skip, add a task, '
        'generate, accept, the first session starts at 18:00', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await tapText(tester, OnboardingCopy.skip);
      await tester.tap(appButton(AppButtonKind.filled, 'Quick add'));
      await tester.pumpAndSettle();
      await typeInto(tester, 0, 'Essay');
      await tester.tap(find.text('Tomorrow').last);
      await tester.pumpAndSettle();
      await tapSave(tester);
      await goToTab(tester, 'Plan');
      expect(find.text(PlanCopy.noStudyTimesHeadline), findsNothing);
      await tapPlanAction(tester, PlanCopy.generatePlan);
      expect(find.text(PlanCopy.reviewTitle), findsOneWidget);
      await tester.ensureVisible(
        appButton(AppButtonKind.filled, PlanCopy.accept),
      );
      await tester.pumpAndSettle();
      await tester.tap(appButton(AppButtonKind.filled, PlanCopy.accept));
      await tester.pumpAndSettle();
      final rows = (await tester.runAsync(
        () => h.db
            .customSelect(
              'SELECT planned_start FROM study_sessions ORDER BY planned_start',
            )
            .get(),
      ))!;
      expect(rows, isNotEmpty);
      final first = h.zone.fromInstant(rows.first.read<int>('planned_start'));
      expect(first.minuteOfDay, 18 * 60);
    }, variant: bothPlatforms);

    testWidgets('the link stays gone when the edited times equal the default '
        'again (add a Saturday, delete it)', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await tapText(tester, OnboardingCopy.skip);
      final w = (await tester.runAsync(
        () => h.availability.addWindow(
          const StudyWindowInput(
            dayOfWeek: 6,
            startMinute: 600,
            endMinute: 720,
          ),
        ),
      ))!;
      await tester.pumpAndSettle();
      expect(find.text(OnboardingCopy.editStudyTimes), findsNothing);
      await tester.runAsync(() => h.availability.deleteWindow(w.id));
      await tester.pumpAndSettle();
      expect(await windowsOf(tester, h), _weekdayEvenings);
      expect(find.text(OnboardingCopy.editStudyTimes), findsNothing);
      expect(find.text(OnboardingCopy.skippedNote), findsNothing);
      expect((await storedMark(tester, h))!, greaterThan(0));
    }, variant: bothPlatforms);

    testWidgets('a theme previewed before Back does not stay after Skip', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, OnboardingCopy.themeDark);
      ThemeMode mode() =>
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode!;
      expect(mode(), ThemeMode.dark);
      for (var i = 0; i < 3; i++) {
        await tapBackButton(tester);
      }
      expect(find.text(OnboardingCopy.welcomeHeadline), findsOneWidget);
      await tapText(tester, OnboardingCopy.skip);
      expect(mode(), ThemeMode.system);
      expect((await storedChoices(tester, h)).$4, 'system');
    }, variant: bothPlatforms);

    testWidgets('a double tap writes the study times once', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      final skip = find.text(OnboardingCopy.skip);
      await tester.tap(skip);
      await tester.tap(skip, warnIfMissed: false);
      await tester.pumpAndSettle();
      final rows = (await tester.runAsync(
        () => h.db.customSelect('SELECT id FROM availability').get(),
      ))!;
      expect(rows, hasLength(5), reason: 'five rows, not ten');
      expect(await windowsOf(tester, h), _weekdayEvenings);
    }, variant: bothPlatforms);

    testWidgets('after Get started and Back, Skip keeps the times the student '
        'already set', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await getStarted(tester);
      await tapText(tester, StudyPreset.weekends.label);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapBackButton(tester);
      await tapBackButton(tester);
      expect(find.text(OnboardingCopy.welcomeHeadline), findsOneWidget);
      await tapText(tester, OnboardingCopy.skip);
      expect(await windowsOf(tester, h), _weekends);
    }, variant: bothPlatforms);
  });

  group('finishing', () {
    Future<void> walk(WidgetTester tester) async {
      await getStarted(tester);
      await tapText(tester, StudyPreset.weekdayEvenings.label);
      await tapText(tester, OnboardingCopy.continueLabel);
      // Session length and break.
      expect(find.text(OnboardingCopy.rhythmHeadline), findsOneWidget);
      await tapText(tester, '25 m');
      await tapText(tester, '5 m');
      await tapText(tester, OnboardingCopy.continueLabel);
      // Daily limit and theme.
      expect(find.text(OnboardingCopy.limitsHeadline), findsOneWidget);
      await tapText(tester, '2 h');
      await tapText(tester, OnboardingCopy.themeDark);
    }

    testWidgets('saves the choices, opens quick add on Today, and a saved '
        'task shows "Task added."', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await walk(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      expect(await storedChoices(tester, h), (25, 5, 120, 'dark'));
      expect((await storedMark(tester, h))!, greaterThan(0));
      expect(await windowsOf(tester, h), _weekdayEvenings);
      // Quick add is open over Today.
      expect(find.text('Quick add'), findsWidgets);
      await typeInto(tester, 0, 'Essay');
      await tester.tap(find.text('Tomorrow').last);
      await tester.pumpAndSettle();
      await tapSave(tester);
      expect(find.text('Task added.'), findsOneWidget);
      expect(find.text(OnboardingCopy.welcomeHeadline), findsNothing);
      final tasks = (await tester.runAsync(
        () => h.db.customSelect('SELECT title FROM tasks').get(),
      ))!;
      expect([for (final r in tasks) r.read<String>('title')], ['Essay']);
    }, variant: bothPlatforms);

    testWidgets('cancelling quick add leaves Today with no task and no '
        'second onboarding', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await walk(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      expect(find.text('Quick add'), findsWidgets);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(find.text(TodayCopy.noTasksHeadline), findsOneWidget);
      expect(find.text(OnboardingCopy.welcomeHeadline), findsNothing);
      expect(
        find.text(OnboardingCopy.editStudyTimes),
        findsNothing,
        reason: 'only Skip shows the link',
      );
      final tasks = (await tester.runAsync(
        () => h.db.customSelect('SELECT id FROM tasks').get(),
      ))!;
      expect(tasks, isEmpty);
    }, variant: bothPlatforms);

    testWidgets('the theme choice previews at once and is stored on Continue', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, OnboardingCopy.themeDark);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      expect((await storedChoices(tester, h)).$4, 'system', reason: 'unsaved');
      await tapText(tester, OnboardingCopy.continueLabel);
      expect((await storedChoices(tester, h)).$4, 'dark');
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
    }, variant: bothPlatforms);

    testWidgets('the defaults are kept when nothing is changed: 50, 10, 4 h, '
        'system', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, OnboardingCopy.continueLabel);
      expect(await storedChoices(tester, h), (50, 10, 240, 'system'));
    }, variant: bothPlatforms);
  });

  group('existing data never sees onboarding', () {
    for (final (name, seed) in <(String, Future<void> Function(PlanHarness))>[
      ('study times only', (h) => h.addDailyWindow(1080, 1260)),
      ('tasks only', (h) async => h.addTask('Essay')),
      (
        'study times and tasks',
        (h) async {
          await h.addDailyWindow(1080, 1260);
          await h.addTask('Essay');
        },
      ),
      (
        'a subject only',
        (h) async =>
            h.subjects.create(const SubjectInput(name: 'Maths', colorIndex: 0)),
      ),
      (
        'a deleted task only',
        (h) async {
          final t = await h.addTask('Essay');
          await h.tasks.delete(t.id);
        },
      ),
    ]) {
      testWidgets(name, (tester) async {
        final h = PlanHarness(now: '2026-10-12 01:00');
        await tester.runAsync(() => seed(h));
        await pumpOnboarding(tester, h);
        expect(find.text(OnboardingCopy.welcomeHeadline), findsNothing);
        expect(find.text('Today'), findsWidgets);
        expect(await storedMark(tester, h), isNull, reason: 'decided by data');
      }, variant: bothPlatforms);
    }
  });

  group('one write, whatever the taps', () {
    testWidgets('a double tap on Continue (study times) writes the presets '
        'once', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      late SpyRepository spy;
      await pumpOnboarding(tester, h, overrides: [spyOverride((r) => spy = r)]);
      await getStarted(tester);
      await tapText(tester, StudyPreset.weekdayEvenings.label);
      final cont = find.text(OnboardingCopy.continueLabel);
      await tester.tap(cont);
      await tester.tap(cont, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(spy.applyCalls, 1);
      expect(await windowsOf(tester, h), _weekdayEvenings);
      expect(find.text(OnboardingCopy.rhythmHeadline), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a double tap on Skip asks for the write once', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      late SpyRepository spy;
      await pumpOnboarding(tester, h, overrides: [spyOverride((r) => spy = r)]);
      final skip = find.text(OnboardingCopy.skip);
      await tester.tap(skip);
      await tester.tap(skip, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(spy.skipCalls, 1);
    }, variant: bothPlatforms);

    testWidgets('a double tap on the last Continue saves once', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      late SpyRepository spy;
      await pumpOnboarding(tester, h, overrides: [spyOverride((r) => spy = r)]);
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, OnboardingCopy.continueLabel);
      final cont = find.text(OnboardingCopy.continueLabel);
      await tester.tap(cont);
      await tester.tap(cont, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(spy.finishCalls, 1);
    }, variant: bothPlatforms);

    testWidgets('Back and forward again does not write the presets twice '
        'over each other', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await getStarted(tester);
      await tapText(tester, StudyPreset.weekdayEvenings.label);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapBackButton(tester);
      // The choice is still ticked; Continue again leaves the same rows.
      await tapText(tester, OnboardingCopy.continueLabel);
      final rows = (await tester.runAsync(
        () => h.db
            .customSelect(
              'SELECT id FROM availability WHERE deleted_at IS NULL',
            )
            .get(),
      ))!;
      expect(rows, hasLength(5));
      expect(await windowsOf(tester, h), _weekdayEvenings);
      final all = (await tester.runAsync(
        () => h.db.customSelect('SELECT id FROM availability').get(),
      ))!;
      expect(all, hasLength(5), reason: 'the same rows, nothing replaced');
    }, variant: bothPlatforms);
  });

  group('a failed write', () {
    testWidgets('shows its code, keeps the choice, and Retry writes once', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      late SpyRepository spy;
      await pumpOnboarding(
        tester,
        h,
        overrides: [spyOverride((r) => spy = r, failApply: 1)],
      );
      await getStarted(tester);
      await tapText(tester, StudyPreset.weekends.label);
      await tapText(tester, OnboardingCopy.continueLabel);
      expect(find.textContaining('SEM-DB-003'), findsOneWidget);
      expect(find.text(OnboardingCopy.studyTimesHeadline), findsOneWidget);
      expect(await windowsOf(tester, h), isEmpty);
      // The preset is still ticked.
      final handle = tester.ensureSemantics();
      expect(presetChecked(tester, StudyPreset.weekends), isTrue);
      handle.dispose();
      await tapText(tester, OnboardingCopy.continueLabel);
      expect(spy.applyCalls, 2);
      expect(await windowsOf(tester, h), _weekends);
      expect(find.text(OnboardingCopy.rhythmHeadline), findsOneWidget);
      expect(find.textContaining('SEM-DB-003'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a failed save on the last step keeps the choices and the '
        'mark', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, '25 m');
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, '2 h');
      // The settings row vanished (a damaged restore): the save fails.
      await tester.runAsync(() => h.db.customStatement('DELETE FROM settings'));
      await tapText(tester, OnboardingCopy.continueLabel);
      expect(find.text(OnboardingCopy.limitsHeadline), findsOneWidget);
      expect(find.textContaining('SEM-'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('back and deep entry', () {
    testWidgets('Back retraces the steps and keeps what was chosen', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      await tapText(tester, '1 h 30 m');
      await tapBackButton(tester);
      expect(find.text(OnboardingCopy.studyTimesHeadline), findsOneWidget);
      await tapBackButton(tester);
      expect(find.text(OnboardingCopy.welcomeHeadline), findsOneWidget);
      // Welcome is the root: no Back button.
      expect(
        find.byType(isIos ? CupertinoNavigationBarBackButton : BackButton),
        findsNothing,
      );
      await getStarted(tester);
      await tapText(tester, OnboardingCopy.continueLabel);
      // The session length picked before is still the one selected.
      expect(selectedMinutes(tester, 0), 90);
    }, variant: bothPlatforms);

    testWidgets('Android system Back goes one step back', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await getStarted(tester);
      await systemBack(tester);
      expect(find.text(OnboardingCopy.welcomeHeadline), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a tab cannot be entered before onboarding is over', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      for (final path in ['/plan', '/tasks', '/today/settings', '/insights']) {
        routerOf(tester).go(path);
        await tester.pumpAndSettle();
        expect(
          find.text(OnboardingCopy.welcomeHeadline),
          findsOneWidget,
          reason: path,
        );
        expect(find.byType(NavigationBar), findsNothing, reason: path);
      }
    }, variant: bothPlatforms);

    testWidgets('after onboarding, its locations lead to Today', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await pumpOnboarding(tester, h);
      await tapText(tester, OnboardingCopy.skip);
      routerOf(tester).go('/onboarding/study-times');
      await tester.pumpAndSettle();
      expect(find.text(OnboardingCopy.studyTimesHeadline), findsNothing);
      expect(find.text(TodayCopy.noTasksHeadline), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
