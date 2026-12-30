import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/attention_banner.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_nudge.dart';
import 'package:semester_os/features/backup/presentation/backup_screen.dart';
import 'package:semester_os/features/dashboard/presentation/today_copy.dart';
import 'package:semester_os/features/insights/domain/estimate_calibration.dart';
import 'package:semester_os/features/insights/presentation/insights_copy.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_widgets.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/reminders/presentation/reminders_screen.dart';
import 'package:semester_os/features/settings/domain/planning_defaults.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../support/fake_zones.dart';
import '../support/insights_ui.dart';
import '../support/plan_harness.dart';
import '../support/plan_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart' hide rowOf;

/// The wording and small screen changes approved on 2026-12-29.

const _day = Duration.millisecondsPerDay;

void main() {
  group('words', () {
    test('the review names work beyond the study time', () {
      const w = sched.TermOverload(90);
      expect(
        PlanCopy.capacityLabel(w, termEnd: CivilDate.parse('2026-10-16')),
        'About 1 h 30 m of work is beyond your study time before Fri 16 Oct',
      );
      expect(
        PlanCopy.capacityLabel(w),
        'About 1 h 30 m of work is beyond your study time',
      );
    });

    test(
      'a task past its time is not "Overdue" while it is still due today',
      () {
        const reasons = <sched.SessionReason>[sched.OverdueReason()];
        expect(
          PlanCopy.why(reasons, dueToday: true),
          'Past its deadline, so it goes first',
        );
        expect(PlanCopy.why(reasons), 'Overdue, so it goes first');
      },
    );

    test('the reminder, backup and error lines', () {
      expect(
        ReminderCopy.when,
        'You get a reminder 10 minutes before each study session.',
      );
      expect(
        ReminderCopy.androidLate,
        'On Android, reminders can arrive up to an hour late.',
      );
      expect(
        BackupCopy.nudgeMessage,
        'Keep a copy in case you lose this device.',
      );
      expect(
        const ReminderScheduleFailure().userMessage,
        "Reminders couldn't be updated.",
      );
    });

    test('the estimate question names the real count and every type', () {
      const nouns = {
        sched.TaskType.assignment: ('assignment', 'assignments'),
        sched.TaskType.project: ('project', 'projects'),
        sched.TaskType.quiz: ('quiz', 'quizzes'),
        sched.TaskType.exam: ('exam', 'exams'),
        sched.TaskType.reading: ('reading', 'readings'),
        sched.TaskType.other: ('other task', 'other tasks'),
      };
      expect(nouns.keys, containsAll(sched.TaskType.values));
      for (final MapEntry(key: type, value: (one, many)) in nouns.entries) {
        CalibrationSuggestion of(int count, {bool longer = true}) =>
            CalibrationSuggestion(
              type: type,
              currentMinutes: 120,
              suggestedMinutes: 165,
              qualifyingCount: count,
              tookLonger: longer,
            );
        expect(
          InsightsCopy.suggestion(of(3)),
          'Your last 3 $many took longer than estimated. Start new ones at '
          '2\u00a0h\u00a045\u00a0m?',
        );
        expect(InsightsCopy.suggestion(of(1)), startsWith('Your last 1 $one '));
        expect(
          InsightsCopy.suggestion(of(12, longer: false)),
          contains('Your last 12 $many took less time than estimated.'),
        );
      }
    });

    test('a suggestion knows which way it goes; on estimate asks nothing', () {
      CalibrationSuggestion? from(int studied, {int? last}) {
        final defaults = PlanningDefaults.standard;
        return calibrationSuggestion(
          sched.TaskType.assignment,
          [
            finished(0, studied),
            finished(1, studied),
            finished(2, last ?? studied),
          ],
          defaults: PlanningDefaults(
            estimates: {...defaults.estimates, sched.TaskType.assignment: 62},
            weekStartDay: defaults.weekStartDay,
            significantDiffPct: defaults.significantDiffPct,
            significantDiffMinutes: defaults.significantDiffMinutes,
          ),
        );
      }

      expect(from(90)!.tookLonger, isTrue);
      expect(from(30)!.tookLonger, isFalse);
      // 62 minutes rounds to 60: neither longer nor less time, so no question.
      expect(from(60), isNull);
      // One minute over in all: "took longer" must not offer 1 h for 1 h 2 m.
      expect(from(60, last: 61), isNull);
      expect(from(61)!.suggestedMinutes, 65);
    });
  });

  group('the plan review', () {
    testWidgets('a day over its limit is noted without "Doesn\'t fit"', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      final ids = await seedStudent(tester, h);
      await seed(
        tester,
        () => h.addSession(
          ids.essay,
          '2026-10-12',
          2,
          0,
          minutes: 300,
          status: SessionStatus.completed,
          actualMinutes: 300,
        ),
      );
      await pumpPlan(tester, h, height: 1400);
      await tapPlanAction(tester, PlanCopy.generatePlan);
      expect(find.textContaining('over your daily limit'), findsOneWidget);
      expect(find.text(PlanCopy.doesntFitHeader), findsNothing);
      expect(find.textContaining('DOESN'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('"Why here?" of a task past its time on its due day', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await seed(tester, () async {
        await h.addDailyWindow(16 * 60, 20 * 60);
        await h.addTask('Today', date: '2026-10-12', minute: 60, estimate: 30);
        await h.addTask('Before', date: '2026-10-11', estimate: 30);
      });
      await pumpPlan(tester, h, height: 1400);
      await tapPlanAction(tester, PlanCopy.generatePlan);
      for (var i = 0; i < 2; i++) {
        final why = find.text(PlanCopy.whyHere).at(i);
        await tester.ensureVisible(why);
        await tester.tap(why);
        await tester.pumpAndSettle();
      }
      expect(
        find.textContaining('Past its deadline, so it goes first'),
        findsOneWidget,
      );
      expect(find.textContaining('Overdue, so it goes first'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('the first backup reminder waits a week after the first task', () {
    final zone = manila();
    int at(String date) =>
        zone.toInstant(CivilDateTime(CivilDate.parse(date), 12 * 60));
    bool due(String? first, {String now = '2026-10-20'}) => backupNudgeDue(
      tasks: 1,
      facts: (
        lastExportAt: null,
        dismissedAt: null,
        firstTaskAt: first == null ? null : at(first),
      ),
      nowUtcMs: at(now),
      zone: zone,
    );

    test('6 days: not yet; 7 days: shown; also late on the seventh day', () {
      expect(due('2026-10-14'), isFalse);
      expect(due('2026-10-13'), isTrue);
      expect(due('2025-01-01'), isTrue);
      expect(due('2026-10-20'), isFalse, reason: 'today');
    });

    test('a clock set back: one day ahead waits, further ahead is ignored', () {
      expect(due('2026-10-21'), isFalse);
      expect(due('2026-10-22'), isTrue);
      expect(due(null), isTrue);
    });

    test(
      'the first task counts from its creation, also once deleted',
      () async {
        final h = PlanHarness(now: '2026-10-01 07:00');
        final repository = BackupRepository(h.db, clock: const Clock());
        Future<int?> first() async =>
            (await repository.watchNudgeFacts().first).firstTaskAt;
        expect(await first(), isNull);
        final old = await h.addTask('Old');
        final created = h.now.millisecondsSinceEpoch;
        h.advance(const Duration(milliseconds: _day));
        await h.addTask('New');
        expect(await first(), created);
        await h.tasks.delete(old.id);
        expect(await first(), created);
      },
    );

    testWidgets('on Today: hidden on day 6, shown on day 7', (tester) async {
      for (final (days, shown) in [(6, false), (7, true)]) {
        final h = todayHarness();
        await seedEssay(tester, h);
        await seed(
          tester,
          () => h.db.customStatement(
            'UPDATE tasks SET created_at = created_at - ?',
            [days * _day],
          ),
        );
        // Marked backed up and then forgotten, so nothing ages the tasks.
        await pumpToday(tester, h);
        await seed(
          tester,
          () => h.db.customUpdate(
            'UPDATE settings SET last_successful_export_at = NULL',
            updates: {h.db.settings},
          ),
        );
        await settleUi(tester);
        expect(
          find.text(BackupCopy.nudgeTitle),
          shown ? findsOneWidget : findsNothing,
          reason: '$days days',
        );
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: bothPlatforms);
  });

  group('Today', () {
    testWidgets('"first" only for a student who never had a task', (
      tester,
    ) async {
      final h = todayHarness();
      await seed(tester, () => h.addDailyWindow(16 * 60, 21 * 60));
      await pumpToday(tester, h);
      await settleUi(tester);
      expect(find.text(TodayCopy.noTasksHeadline), findsOneWidget);

      final task = await seed(tester, () => h.addTask('Essay'));
      await seed(tester, () => h.tasks.complete(task.id));
      await settleUi(tester);
      expect(find.text('Add your next deadline'), findsOneWidget);
      expect(find.text(TodayCopy.noTasksHeadline), findsNothing);

      await seed(tester, () => h.tasks.delete(task.id));
      await settleUi(tester);
      expect(find.text('Add your next deadline'), findsOneWidget);
    }, variant: bothPlatforms);

    for (final (name, missed) in [('one', 1), ('two', 2)]) {
      testWidgets(
        '$name slipped by: Re-plan once, the banner keeps its words',
        (tester) async {
          final h = todayHarness(now: '2026-10-13 08:00');
          final task = await seedEssay(tester, h);
          await seed(tester, () async {
            for (var i = 0; i < missed; i++) {
              await h.addSession(task, '2026-10-12', 16 + i, 0);
            }
          });
          await pumpToday(tester, h);
          appContainer(tester)
              .read(planAttentionProvider.notifier)
              .raise(AttentionKind.sessionSkipped, 'x');
          await settleUi(tester);
          expect(find.byType(AttentionBanner), findsOneWidget);
          expect(find.text(TodayCopy.replan), findsOneWidget);
          expect(find.text(PlanCopy.updatePlan), findsNothing);
          expect(find.text(PlanCopy.generatePlan), findsNothing);
        },
        variant: bothPlatforms,
      );
    }
  });

  group('a task row', () {
    testWidgets('overdue names its date once; completed and due today keep '
        '"Due"', (tester) async {
      final h = todayHarness();
      await seed(tester, () async {
        await h.addTask('Late', date: '2026-10-09');
        await h.addTask('Now', date: '2026-10-13');
        final done = await h.addTask('Done', date: '2026-10-08');
        await h.tasks.complete(done.id);
      });
      await pumpToday(tester, h);
      await goToTab(tester, 'Tasks');
      expect(find.text('Overdue since Fri 9 Oct'), findsOneWidget);
      expect(find.textContaining('Due Fri 9 Oct'), findsNothing);
      expect(find.text('Due Tue 13 Oct, end of day'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  testWidgets('Insights says the work fits only when all of it is planned', (
    tester,
  ) async {
    final h = todayHarness();
    await seed(tester, () async {
      await h.addDailyWindow(16 * 60, 21 * 60);
      final t = await h.addTask('Essay', date: '2026-10-30');
      await studiedSession(h, t.id, '2026-10-01');
      await h.tasks.complete(t.id);
    });
    await pumpInsights(tester, h);
    expect(
      find.textContaining('fits\u00a0in', skipOffstage: false),
      findsNothing,
    );
    expect(
      find.text(nb('Your open work fits in your study time.')),
      findsOneWidget,
    );
  }, variant: bothPlatforms);

  testWidgets('the first page keeps clear of iPad window controls', (
    tester,
  ) async {
    Future<double> top(Size window) async {
      tester.view.display.devicePixelRatio = 2;
      tester.view.display.size = const Size(2064, 2752);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = window * 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.view.display.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const OnboardingPage(children: [Text('headline')]),
        ),
      );
      return tester.getTopLeft(find.text('headline')).dy;
    }

    final full = await top(const Size(1032, 1376));
    expect(await top(const Size(700, 900)), full + Space.windowControlsBottom);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('About and the backup screen', (tester) async {
    final h = todayHarness();
    await pumpToday(tester, h, height: 1400);
    await tester.tap(
      isIos
          ? find.bySemanticsLabel('Settings').first
          : find.byTooltip('Settings').first,
    );
    await tester.pumpAndSettle();
    await tapAndOpen(tester, BackupCopy.title);
    expect(find.text(BackupCopy.nudgeMessage), findsOneWidget);
    await systemBack(tester);
    await tapAndOpen(tester, 'About & diagnostics');
    expect(find.text('SemesterOS sends your data nowhere.'), findsOneWidget);
    expect(find.byType(AppButton), findsNothing);
  }, variant: bothPlatforms);
}

Future<void> tapAndOpen(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

TaskListItem finished(int i, int studied) => TaskListItem(
  task: Task(
    id: 't$i',
    subjectId: null,
    description: null,
    gradeWeightPct: null,
    title: 'T$i',
    type: sched.TaskType.assignment,
    deadline: CivilDateTime(CivilDate.parse('2026-10-20'), 1439),
    estimatedMinutes: 60,
    priority: sched.TaskPriority.medium,
    status: TaskStatus.completed,
    completedAt: DateTime.utc(2026, 10, 1),
    createdAt: DateTime.utc(2026, 9, 1),
    updatedAt: DateTime.utc(2026, 9, 1),
  ),
  subject: null,
  trackedMinutes: studied,
);
