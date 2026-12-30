import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_format.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/grouped_list.dart';
import 'package:semester_os/features/insights/application/insights_providers.dart';
import 'package:semester_os/features/insights/data/calibration_repository.dart';
import 'package:semester_os/features/insights/domain/estimate_calibration.dart';
import 'package:semester_os/features/insights/presentation/widgets/insight_sections.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show CapacitySummary, TaskType;

import '../../support/insights_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/state_support.dart';
import '../../support/ui_helpers.dart' hide bothPlatforms;

const emptyHeadline = 'Insights appear after your first studied session';
// The duration is held together with no-break spaces.
const question =
    'Your last 3 assignments took longer than estimated. '
    'Start new ones at 2\u00a0h\u00a045\u00a0m?';

class _Counting extends CalibrationRepository {
  _Counting(PlanHarness h)
    : super(h.db, clock: h.clock, tasks: h.tasks, settings: h.settings);

  int applies = 0;

  /// Runs before the write, as something else changing the data would.
  Future<void> Function()? meanwhile;

  @override
  Future<bool> apply(CalibrationSuggestion shown) async {
    applies++;
    await meanwhile?.call();
    return super.apply(shown);
  }
}

/// The semantics label of the node that shows [words].
String labelOf(WidgetTester tester, String words) =>
    tester.getSemantics(find.text(words)).label;

void expectSummary(WidgetTester tester, String text) {
  final words = nb(text);
  expect(find.text(words), findsOneWidget);
  // The summary is the whole label, durations spoken: nothing of the bars is
  // read with it.
  expect(labelOf(tester, words), spokenDurations(words));
}

double barHeight(WidgetTester tester, String key) =>
    tester.getSize(find.byKey(ValueKey(key))).height;

Future<PlanHarness> harness(
  WidgetTester tester,
  Future<void> Function(PlanHarness h) body, {
  String now = '2026-10-13 07:00',
}) async {
  final h = PlanHarness(now: now);
  await tester.runAsync(() => body(h));
  return h;
}

Future<int> defaultFor(
  WidgetTester tester,
  PlanHarness h,
  TaskType type,
) async =>
    (await tester.runAsync(h.settings.planningDefaults))!.estimateFor(type);

final bothPlatforms = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

void main() {
  group('before the first studied session', () {
    testWidgets('only the empty state, with work waiting', (tester) async {
      final h = await harness(tester, (h) async {
        await h.addTask('Essay', date: '2026-10-16');
      });
      await pumpInsights(tester, h);
      expect(find.text(nb(emptyHeadline)), findsOneWidget);
      expect(
        find.text(nb('Start a session and come back here.')),
        findsOneWidget,
      );
      expect(find.text(nb('Go to Today')), findsOneWidget);
      expect(find.text(nb('Last 7 days')), findsNothing);
      expect(find.text(nb('Not planned yet')), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a completed session shows the charts without a restart', (
      tester,
    ) async {
      late String id;
      final h = await harness(tester, (h) async {
        final t = await h.addTask('Essay', date: '2026-10-16');
        id = (await h.addSession(t.id, '2026-10-13', 14, 0)).id;
      });
      await pumpInsights(tester, h);
      expect(find.text(nb(emptyHeadline)), findsOneWidget);
      // One transaction: the screen's reads wait until all of it is written.
      await asyncDb(
        tester,
        () => h.db.transaction(() async {
          await h.sessions.start(id);
          await h.sessions.complete(id, actualMinutes: 1);
        }),
      );
      expect(find.text(nb(emptyHeadline)), findsNothing);
      expectSummary(
        tester,
        'You studied 1 m of 1 h planned in the last 7 days.',
      );
    });
  });

  testWidgets('every section with seeded numbers', (tester) async {
    final h = await harness(tester, seedBasic);
    await pumpInsights(tester, h);
    expectSummary(
      tester,
      'You studied 45 m of 1 h planned in the last 7 days.',
    );
    expect(
      find.text(nb('Studied time counts finished sessions.')),
      findsOneWidget,
    );
    expect(find.text(nb('Studied')), findsOneWidget);
    // The first chart's legend and the workload's.
    expect(find.text(nb('Planned')), findsNWidgets(2));
    expect(find.text(nb('Planned 1 h · Not planned yet 15 m')), findsOneWidget);
    // The last section's heading and the workload legend.
    expect(find.text(nb('Not planned yet')), findsNWidgets(2));
    expect(
      find.text(nb('The most planned or studied in one day was 1 h.')),
      findsOneWidget,
    );
    // Today last: Wed 7 to Tue 13.
    expect(barHeight(tester, 'planned 2026-10-12'), 112);
    expect(barHeight(tester, 'studied 2026-10-12'), 84);
    expect(barHeight(tester, 'planned 2026-10-13'), 0);
    expect(find.byKey(const ValueKey('planned 2026-10-07')), findsOneWidget);
    expect(find.byKey(const ValueKey('planned 2026-10-06')), findsNothing);

    expectSummary(tester, 'Biology has 1 h 15 m of work ahead.');
    expectSummary(tester, '1 deadline in the week of Mon 12 Oct.');
    expect(find.text(nb('Week of Mon 12 Oct')), findsOneWidget);
    expect(
      find.text(nb('No finished task has tracked time yet.')),
      findsOneWidget,
    );
    expect(
      find.text(nb('1 task has 15 m of work not planned yet.')),
      findsOneWidget,
    );
    // Not beside work that is still unplanned.
    expect(find.textContaining('fits in your study time'), findsNothing);
    expect(find.textContaining('than estimated. Start'), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('daily values are behind one tap, as text', (tester) async {
    final h = await harness(tester, seedBasic);
    await pumpInsights(tester, h);
    const monday = 'Mon 12 Oct: 45 m studied, 1 h planned';
    expect(find.text(nb(monday)), findsNothing);
    await tester.tap(find.text(nb('Daily values')));
    await tester.pumpAndSettle();
    expect(find.text(nb(monday)), findsOneWidget);
    expect(
      find.text(nb('Wed 7 Oct: 0 m studied, 0 m planned')),
      findsOneWidget,
    );
    expect(find.textContaining('m studied, '), findsNWidgets(7));
  }, variant: bothPlatforms);

  group('planned and studied', () {
    Future<void> only(
      WidgetTester tester,
      Future<void> Function(PlanHarness h, String task) body,
    ) async {
      final h = await harness(tester, (h) async {
        final t = await h.addTask('Essay', date: '2026-10-30');
        // Something studied long ago keeps the charts on.
        await studiedSession(h, t.id, '2026-09-01');
        await body(h, t.id);
      });
      await pumpInsights(tester, h);
    }

    testWidgets('nothing in the week: a sentence, no bars', (tester) async {
      await only(tester, (h, t) async {});
      expectSummary(
        tester,
        'Nothing was planned or studied in the last 7 days.',
      );
      expect(find.byKey(const ValueKey('planned 2026-10-13')), findsNothing);
      expect(find.textContaining('in one day'), findsNothing);
      expect(find.text(nb('Daily values')), findsNothing);
    });

    testWidgets('studied with nothing planned', (tester) async {
      await only(tester, (h, t) async {
        await h.addSession(
          t,
          '2026-10-13',
          9,
          0,
          status: SessionStatus.completed,
          adHoc: true,
          startedAt: h.instant('2026-10-13', 9),
          actualMinutes: 30,
        );
      });
      expectSummary(
        tester,
        'You studied 30 m in the last 7 days. Nothing was planned.',
      );
    });

    testWidgets('studied exactly what was planned', (tester) async {
      await only(tester, (h, t) async {
        await studiedSession(h, t, '2026-10-12', studied: 60);
      });
      expectSummary(
        tester,
        'You studied 1 h of 1 h planned in the last 7 days.',
      );
    });

    testWidgets('planned with nothing studied', (tester) async {
      await only(tester, (h, t) => h.addSession(t, '2026-10-12', 9, 0));
      expectSummary(
        tester,
        'Nothing was studied in the last 7 days. 1 h was planned.',
      );
    });

    testWidgets('one minute beside more than a hundred hours', (tester) async {
      await only(tester, (h, t) async {
        await studiedSession(h, t, '2026-10-12', planned: 6005, studied: 1);
      });
      expectSummary(
        tester,
        'You studied 1 m of 100 h 5 m planned in the last 7 days.',
      );
      expect(barHeight(tester, 'planned 2026-10-12'), 112);
      expect(barHeight(tester, 'studied 2026-10-12'), 6);
      expect(tester.takeException(), isNull);
    });
  });

  group('work by subject', () {
    testWidgets('nothing waiting', (tester) async {
      final h = await harness(tester, (h) => finishedTasks(h, 1));
      await pumpInsights(tester, h);
      expectSummary(tester, 'No work is waiting.');
      expect(find.text(nb('No open deadlines.')), findsOneWidget);
      expect(find.text(nb('All open work is planned.')), findsOneWidget);
    });

    testWidgets('no subject, a very long one, and a tie', (tester) async {
      const long =
          'Comparative constitutional law and the history of public '
          'institutions, seminar';
      final h = await harness(tester, (h) async {
        final s = await h.subjects.create(
          const SubjectInput(name: long, colorIndex: 3),
        );
        final a = await h.addTask('A', subjectId: s.id, estimate: 90);
        await h.addTask('B' * 120, estimate: 90);
        await studiedSession(h, a.id, '2026-10-12', studied: 30);
      });
      await pumpInsights(tester, h, width: 320);
      expectSummary(
        tester,
        'Work with no subject has the most work ahead: '
        '1 h 30 m.',
      );
      expect(find.text(nb(long)), findsOneWidget);
      expect(find.text(nb('No subject')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await asyncDb(tester, () => h.addTask('C', estimate: 1));
      expectSummary(
        tester,
        'Work with no subject has the most work ahead: '
        '1 h 31 m.',
      );
    });

    testWidgets('a tie names the number that share it', (tester) async {
      final h = await harness(tester, (h) async {
        for (final name in ['Art', 'Math']) {
          final s = await h.subjects.create(
            SubjectInput(name: name, colorIndex: 0),
          );
          await h.addTask(name, subjectId: s.id, estimate: 60);
        }
        await finishedTasks(h, 1);
      });
      await pumpInsights(tester, h);
      expectSummary(tester, '2 subjects share the most work ahead, 1 h each.');
    });
  });

  group('deadlines', () {
    testWidgets('overdue only', (tester) async {
      final h = await harness(tester, (h) async {
        final t = await h.addTask('Late one', date: '2026-10-09');
        await studiedSession(h, t.id, '2026-10-08');
      });
      await pumpInsights(tester, h);
      expectSummary(tester, 'No upcoming deadlines. 1 task is overdue.');
      expect(find.text(nb('Overdue')), findsOneWidget);
      expect(find.text(nb('1 task')), findsOneWidget);
      expect(find.textContaining('Week of'), findsNothing);
    });

    testWidgets('a week starting on Sunday, across a DST change', (
      tester,
    ) async {
      // America/New_York leaves daylight saving on Sun 1 Nov 2026.
      final h = PlanHarness(
        now: '2026-11-02 17:00',
        zone: OffsetZoneConverter(
          (at) => Duration(
            hours: at < DateTime.utc(2026, 11, 1, 6).millisecondsSinceEpoch
                ? -4
                : -5,
          ),
        ),
      );
      await tester.runAsync(() async {
        await h.db.customStatement(
          'UPDATE settings SET week_start_day = 7 WHERE id = 1',
        );
        final d = await h.settings.planningDefaults();
        await h.settings.savePlanningDefaults(d.copyWith(weekStartDay: 7));
        final a = await h.addTask('A', date: '2026-11-07');
        await h.addTask('B', date: '2026-11-08');
        await h.addTask('C', date: '2026-11-09');
        await studiedSession(h, a.id, '2026-11-01', hour: 23);
      });
      await pumpInsights(tester, h);
      expectSummary(
        tester,
        'Busiest: the week of Sun 8 Nov, with 2 deadlines.',
      );
      expect(find.text(nb('Week of Sun 1 Nov')), findsOneWidget);
      await tester.tap(find.text(nb('Daily values')));
      await tester.pumpAndSettle();
      expect(
        find.text(nb('Sun 1 Nov: 45 m studied, 1 h planned')),
        findsOneWidget,
      );
      expect(
        find.text(nb('Tue 27 Oct: 0 m studied, 0 m planned')),
        findsOneWidget,
      );
      expect(find.textContaining('m studied, '), findsNWidgets(7));
    });

    testWidgets('a row opens the task form and Back returns', (tester) async {
      final h = await harness(tester, seedBasic);
      await pumpInsights(tester, h);
      expect(find.text(nb('Due Fri 16 Oct, end of day')), findsNothing);
      await tester.tap(find.text(nb('Week of Mon 12 Oct')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(nb('Due Fri 16 Oct, end of day')));
      await tester.pumpAndSettle();
      expect(find.byType(TaskFormScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(nb('Deadlines by week')), findsOneWidget);
    }, variant: bothPlatforms);
  });

  testWidgets('estimate rows are plain totals per type', (tester) async {
    final h = await harness(tester, (h) async {
      await finishedTasks(h, 2, studied: 100);
      await finishedTasks(
        h,
        1,
        type: TaskType.quiz,
        estimate: 45,
        studied: 30,
        date: '2026-10-11',
      );
    });
    await pumpInsights(tester, h);
    expect(find.text(nb('Assignments')), findsOneWidget);
    expect(
      find.text(
        nb('2 tasks · estimated 4 h · studied 3 h 20 m · 40 m shorter'),
      ),
      findsOneWidget,
    );
    expect(find.text(nb('Quizzes')), findsOneWidget);
    expect(
      find.text(nb('1 task · estimated 45 m · studied 30 m · 15 m shorter')),
      findsOneWidget,
    );
  });

  group('beyond study time', () {
    Future<void> show(
      WidgetTester tester,
      Future<CapacitySummary?> Function() answer, {
      bool settle = true,
    }) async {
      final h = await harness(tester, seedBasic);
      await pumpInsights(
        tester,
        h,
        settle: settle,
        overrides: [capacityProvider.overrideWith((ref) => answer())],
      );
    }

    testWidgets('unknown says so and never shows zero', (tester) async {
      await show(tester, () async => null);
      expect(
        find.text(
          nb('Whether all the work fits your study time is unknown right now.'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('fits in your study time'), findsNothing);
      expect(find.textContaining('0 m of work is beyond'), findsNothing);
      expect(find.text(nb('Retry')), findsOneWidget);
      expect(find.text(nb('Deadlines by week')), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('loading leaves the rest of the page usable', (tester) async {
      await show(
        tester,
        () => Completer<CapacitySummary?>().future,
        settle: false,
      );
      expect(find.text(nb('Checking your study time.')), findsOneWidget);
      await tester.tap(find.text(nb('Week of Mon 12 Oct')));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(nb('Due Fri 16 Oct, end of day')), findsOneWidget);
    });

    testWidgets('a shortfall in words', (tester) async {
      await show(
        tester,
        () async =>
            const CapacitySummary(availableMinutes: 60, requiredMinutes: 420),
      );
      expect(
        find.text(nb('About 6 h of work is beyond your study time.')),
        findsOneWidget,
      );
    });

    testWidgets('a failure retries and recovers', (tester) async {
      final flaky = Flaky();
      await show(
        tester,
        () => flaky.future(
          () async =>
              const CapacitySummary(availableMinutes: 60, requiredMinutes: 60),
        ),
      );
      expect(find.textContaining('unknown right now'), findsOneWidget);
      expect(find.text(nb('Work ahead by subject')), findsOneWidget);
      flaky.heal();
      await tester.tap(find.text(nb('Retry')));
      await tester.pumpAndSettle();
      // Recovered; the essay has unplanned work, so "fits" stays hidden.
      expect(find.textContaining('unknown right now'), findsNothing);
      expect(find.textContaining('fits in your study time'), findsNothing);
      expect(find.text(nb('Retry')), findsNothing);
    });

    testWidgets('a hidden line leaves no row, and Retry hands its focus on', (
      tester,
    ) async {
      // Tall enough that the last section is built.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 2400);
      addTearDown(tester.view.reset);
      final flaky = Flaky();
      await show(
        tester,
        () => flaky.future(
          () async =>
              const CapacitySummary(availableMinutes: 60, requiredMinutes: 60),
        ),
      );
      // The provider's own second try.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final section = find.byType(UnplannedSection);
      int rows() => tester
          .widgetList(
            find.descendant(
              of: section,
              matching: find.byType(
                defaultTargetPlatform == TargetPlatform.iOS
                    ? GroupedRow
                    : Divider,
              ),
            ),
          )
          .length;
      final before = rows();
      final retry = tester.element(find.text(nb('Retry')));
      Focus.of(retry).requestFocus();
      await tester.pump();
      flaky.heal();
      await tester.tap(find.text(nb('Retry')));
      await tester.pumpAndSettle();
      expect(rows(), before - 1);
      expect(
        Focus.of(tester.element(find.text(nb('Open Plan')))).hasPrimaryFocus,
        isTrue,
      );
    }, variant: bothPlatforms);

    testWidgets('Open Plan goes to the Plan tab', (tester) async {
      await show(tester, () async => null);
      await tester.tap(find.text(nb('Open Plan')));
      await tester.pumpAndSettle();
      expect(find.text(nb('Upcoming sessions')), findsNothing);
      expect(find.text(nb('Deadlines by week')), findsNothing);
      expect(find.text(nb('Plan')), findsWidgets);
    });
  });

  testWidgets('figures that cannot load show an error with Retry', (
    tester,
  ) async {
    final flaky = Flaky();
    final h = await harness(tester, seedBasic);
    await pumpInsights(tester, h, overrides: [flakySessions(flaky)]);
    expect(find.text(nb(genericMessage)), findsOneWidget);
    expect(find.text(nb(genericCode)), findsOneWidget);
    flaky.heal();
    await tester.tap(find.text(nb('Retry')));
    await tester.pumpAndSettle();
    expect(find.text(nb('Last 7 days')), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('suggestions that cannot load leave the charts', (tester) async {
    final flaky = Flaky();
    final h = await harness(tester, seedBasic);
    await pumpInsights(
      tester,
      h,
      overrides: [
        calibrationStatesProvider.overrideWith(
          (ref) => flaky.stream(
            () => ref.watch(calibrationRepositoryProvider).watch(),
          ),
        ),
      ],
    );
    expect(
      find.text(nb('Estimate suggestions could not load. (SEM-APP-001)')),
      findsOneWidget,
    );
    expect(find.text(nb('Last 7 days')), findsOneWidget);
    flaky.heal();
    await tester.tap(find.text(nb('Retry')));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not load'), findsNothing);
  });

  group('the estimate suggestion', () {
    Future<PlanHarness> three(WidgetTester tester) =>
        harness(tester, (h) => finishedTasks(h, 3));

    testWidgets('asks once, with both answers', (tester) async {
      final h = await harness(tester, (h) async {
        await finishedTasks(h, 3);
        await finishedTasks(
          h,
          3,
          type: TaskType.reading,
          estimate: 60,
          studied: 90,
          date: '2026-10-11',
        );
      });
      await pumpInsights(tester, h);
      expect(find.text(nb(question)), findsOneWidget);
      expect(
        find.text(
          nb(
            'New ones start at 2 h now. Tasks you already have keep their '
            'estimate.',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(nb('Use 2 h 45 m')), findsOneWidget);
      expect(find.text(nb('Not now')), findsOneWidget);
      expect(find.textContaining('than estimated. Start'), findsOneWidget);

      tester.takeAnnouncements();
      await tester.tap(find.text(nb('Use 2 h 45 m')));
      await tester.pumpAndSettle();
      final done = nb('Assignments you add now start at 2 h 45 m.');
      expect(find.text(nb(done)), findsOneWidget);
      expect(find.text(nb(question)), findsNothing);
      // The next type takes its turn, still one at a time.
      expect(find.textContaining('than estimated. Start'), findsOneWidget);
      expect(find.textContaining('Your last 3 readings'), findsOneWidget);
      expect(await defaultFor(tester, h, TaskType.assignment), 165);
      final tasks = await tester.runAsync(h.tasks.listAll);
      expect(
        tasks!
            .where((i) => i.task.type == TaskType.assignment)
            .map((i) => i.task.estimatedMinutes),
        [120, 120, 120],
      );
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'estimate answer');
      final said = [for (final a in tester.takeAnnouncements()) a.message];
      if (debugDefaultTargetPlatformOverride == TargetPlatform.iOS) {
        expect(said, contains(spokenDurations(done)));
      } else {
        expect(
          tester.getSemantics(find.text(nb(done))),
          isSemantics(label: spokenDurations(done), isLiveRegion: true),
        );
      }
    }, variant: bothPlatforms);

    testWidgets('Not now stays put after a restart, and 3 more bring it back', (
      tester,
    ) async {
      final h = await three(tester);
      await pumpInsights(tester, h);
      await tester.tap(find.text(nb('Not now')));
      await tester.pumpAndSettle();
      expect(find.text(nb(question)), findsNothing);
      expect(
        find.text(nb('Assignments: asking again after 3 more are finished.')),
        findsOneWidget,
      );
      expect(await defaultFor(tester, h, TaskType.assignment), 120);

      // A fresh set of providers on the same database, as after a restart.
      final after = await tester.runAsync(() async {
        final c = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(h.db),
            clockProvider.overrideWithValue(h.clock),
          ],
        );
        final sub = c.listen(calibrationSuggestionsProvider, (_, _) {});
        while (!sub.read().hasValue) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final value = sub.read().requireValue;
        sub.close();
        c.dispose();
        return value;
      });
      expect(after, isEmpty);

      await asyncDb(
        tester,
        () => h.db.transaction(() => finishedTasks(h, 2, date: '2026-10-11')),
      );
      expect(find.text(nb(question)), findsNothing);
      await asyncDb(
        tester,
        () => h.db.transaction(() => finishedTasks(h, 1, date: '2026-10-10')),
      );
      // The count is the real sample size by now.
      expect(
        find.text(nb(question.replaceFirst('last 3', 'last 6'))),
        findsOneWidget,
      );
      // The old answer goes: it no longer holds.
      expect(find.textContaining('asking again'), findsNothing);
    });

    testWidgets('a number that changed saves nothing and shows the new one', (
      tester,
    ) async {
      final h = await three(tester);
      final repository = _Counting(h)
        ..meanwhile = () => h.db.customUpdate(
          'UPDATE study_sessions SET actual_minutes = 180',
          updates: {h.db.studySessions, h.db.tasks},
        );
      await pumpInsights(
        tester,
        h,
        overrides: [
          calibrationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      await tester.tap(find.text(nb('Use 2 h 45 m')));
      await tester.pumpAndSettle();
      expect(
        find.text(nb('Your tasks changed, so nothing was saved.')),
        findsOneWidget,
      );
      expect(find.text(nb('Use 3 h')), findsOneWidget);
      expect(find.textContaining('SEM-'), findsNothing);
      expect(await defaultFor(tester, h, TaskType.assignment), 120);
    });

    testWidgets('a failed save shows its code and keeps the card', (
      tester,
    ) async {
      final h = await three(tester);
      await tester.runAsync(
        () => h.db.customStatement(
          'CREATE TRIGGER boom BEFORE INSERT ON estimate_calibration '
          "BEGIN SELECT RAISE(ABORT, 'boom'); END",
        ),
      );
      await pumpInsights(tester, h);
      for (final button in ['Use 2 h 45 m', 'Not now']) {
        await tester.tap(find.text(nb(button)));
        await tester.pumpAndSettle();
        expect(find.textContaining('SEM-DB-'), findsOneWidget, reason: button);
        expect(find.text(nb(question)), findsOneWidget, reason: button);
      }
      expect(await defaultFor(tester, h, TaskType.assignment), 120);
      await tester.runAsync(() => h.db.customStatement('DROP TRIGGER boom'));
      await tester.tap(find.text(nb('Use 2 h 45 m')));
      await tester.pumpAndSettle();
      expect(find.textContaining('SEM-DB-'), findsNothing);
      expect(await defaultFor(tester, h, TaskType.assignment), 165);
    }, variant: bothPlatforms);

    testWidgets('two taps write once', (tester) async {
      final h = await three(tester);
      final repository = _Counting(h);
      await pumpInsights(
        tester,
        h,
        overrides: [
          calibrationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      await tester.tap(find.text(nb('Use 2 h 45 m')));
      await tester.tap(find.byType(FilledButton), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(repository.applies, 1);
      expect(
        find.text(nb('Assignments you add now start at 2 h 45 m.')),
        findsOneWidget,
      );
    });
  });

  group('as time passes', () {
    // Wed 14 Oct 17:00 Manila, the session of seedBasic is 18:00-19:00.
    const later = '2026-10-14 09:00';
    const before = '1 task has 15 m of work not planned yet.';
    const after = '1 task has 1 h 15 m of work not planned yet.';

    testWidgets('a session ending while Insights is open', (tester) async {
      final h = await harness(tester, seedBasic, now: later);
      await pumpInsights(tester, h);
      expect(find.text(nb(before)), findsOneWidget);
      h.advance(const Duration(hours: 3));
      await tester.pump(const Duration(hours: 3));
      await tester.pumpAndSettle();
      expect(find.text(nb(after)), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a session end is not held back to the longest wait', (
      tester,
    ) async {
      // 18:55, the session ends at 19:00.
      final h = await harness(tester, seedBasic, now: '2026-10-14 10:55');
      await pumpInsights(tester, h);
      expect(find.text(nb(before)), findsOneWidget);
      h.advance(const Duration(minutes: 5, seconds: 1));
      await tester.pump(const Duration(minutes: 5, seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(nb(after)), findsOneWidget);
    });

    /// Study time 16:00 to 21:00 and four hours of work due tonight, opened
    /// at 15:00 with nothing planned: no session will ever end or start.
    Future<PlanHarness> tonight(WidgetTester tester) async {
      final h = await harness(tester, (h) async {
        await h.addDailyWindow(16 * 60, 21 * 60);
        await h.addTask('Essay', date: '2026-10-13', estimate: 240);
        final old = await h.addTask('Old', date: '2026-10-30', estimate: 30);
        await studiedSession(h, old.id, '2026-10-01', studied: 30);
        await h.tasks.complete(old.id);
      });
      await pumpInsights(tester, h);
      return h;
    }

    Future<void> wait(WidgetTester tester, PlanHarness h, int quarters) async {
      for (var i = 0; i < quarters; i++) {
        h.advance(AppLimits.figuresMaxWait);
        await tester.pump(AppLimits.figuresMaxWait);
      }
      await tester.pumpAndSettle();
    }

    int tick(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(AdaptiveShell)))
            .read(figuresTickProvider);

    const fits = 'Your open work fits in your study time.';

    testWidgets('work stops fitting with the clock alone', (tester) async {
      final h = await tonight(tester);
      expect(find.textContaining('is beyond your study time'), findsNothing);
      await wait(tester, h, 20); // 20:00, one hour of study time left
      expect(find.text(nb(fits)), findsNothing);
      expect(find.textContaining('is beyond your study time'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('nothing wakes on a hidden tab', (tester) async {
      final h = await tonight(tester);
      var seen = tick(tester);
      await wait(tester, h, 1);
      expect(tick(tester), greaterThan(seen), reason: 'visible: it wakes');

      await goToTab(tester, 'Plan');
      seen = tick(tester);
      await wait(tester, h, 8);
      expect(tick(tester), seen);
    });

    testWidgets('nothing wakes while the app is paused', (tester) async {
      final h = await tonight(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final seen = tick(tester);
      h.advance(const Duration(hours: 2));
      await tester.pump(const Duration(hours: 2));
      expect(tick(tester), seen);
    });

    testWidgets('a session that ended while another tab was open', (
      tester,
    ) async {
      final h = await harness(tester, seedBasic, now: later);
      await pumpInsights(tester, h);
      await goToTab(tester, 'Plan');
      // No fake time passes: no timer can have done it.
      h.advance(const Duration(hours: 3));
      await goToTab(tester, 'Insights');
      expect(find.text(nb(after)), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the study time check runs again too', (tester) async {
      final h = await harness(tester, (h) async {
        await h.addDailyWindow(18 * 60, 19 * 60);
        final t = await h.addTask('Essay', date: '2026-10-14', estimate: 60);
        await studiedSession(h, t.id, '2026-10-12', planned: 1, studied: 0);
        final other = await h.addTask('Old', date: '2026-10-30', estimate: 30);
        await studiedSession(h, other.id, '2026-10-01', studied: 30);
        await h.tasks.complete(other.id);
      }, now: later);
      await pumpInsights(tester, h);
      expect(find.textContaining('is beyond your study time'), findsNothing);
      await goToTab(tester, 'Plan');
      h.advance(const Duration(hours: 3));
      await goToTab(tester, 'Insights');
      expect(find.textContaining('is beyond your study time'), findsOneWidget);
    });
  });

  testWidgets('a session started on another day than planned', (tester) async {
    final h = await harness(tester, (h) async {
      final t = await h.addTask('Essay', date: '2026-10-30');
      await h.addSession(
        t.id,
        '2026-10-12',
        18,
        0,
        status: SessionStatus.completed,
        startedAt: h.instant('2026-10-13', 9),
        actualMinutes: 30,
      );
    });
    await pumpInsights(tester, h);
    await tester.tap(find.text(nb('Daily values')));
    await tester.pumpAndSettle();
    expect(
      find.text(nb('Mon 12 Oct: 0 m studied, 1 h planned')),
      findsOneWidget,
    );
    expect(
      find.text(nb('Tue 13 Oct: 30 m studied, 0 m planned')),
      findsOneWidget,
    );
  });

  testWidgets('a pinned session ahead of a finished task is not planned', (
    tester,
  ) async {
    final h = await harness(tester, (h) async {
      final t = await h.addTask('Essay', date: '2026-10-30');
      await studiedSession(h, t.id, '2026-10-12', studied: 45);
      await h.addSession(t.id, '2026-10-13', 18, 0, pinned: true);
      await h.tasks.complete(t.id);
    });
    await pumpInsights(tester, h);
    expectSummary(
      tester,
      'You studied 45 m of 1 h planned in the last 7 days.',
    );
  });

  testWidgets('more studied than planned reads as two totals', (tester) async {
    final h = await harness(tester, (h) async {
      final t = await h.addTask('Essay', date: '2026-10-30');
      await studiedSession(h, t.id, '2026-10-12', planned: 390, studied: 470);
    });
    await pumpInsights(tester, h);
    expectSummary(
      tester,
      'You studied 7 h 50 m in the last 7 days. 6 h 30 m was planned.',
    );
  });

  testWidgets('a part of a subject that is zero is left out', (tester) async {
    final h = await harness(tester, (h) async {
      await h.addTask('Essay', estimate: 60);
      await finishedTasks(h, 1);
    });
    await pumpInsights(tester, h);
    expect(find.text(nb('Not planned yet 1 h')), findsOneWidget);
    // Only the first chart's legend says "Planned".
    expect(find.text(nb('Planned')), findsOneWidget);
    // The workload legend and the last section's heading.
    expect(find.text(nb('Not planned yet')), findsNWidgets(2));
  });

  testWidgets('nothing unplanned, so the legend does not name it', (
    tester,
  ) async {
    final h = await harness(tester, (h) async {
      final t = await h.addTask('Essay', estimate: 60);
      await h.addSession(t.id, '2026-10-14', 18, 0);
      await finishedTasks(h, 1);
    });
    await pumpInsights(tester, h);
    expect(find.text(nb('Planned 1 h')), findsOneWidget);
    // Both charts' legends.
    expect(find.text(nb('Planned')), findsNWidgets(2));
    // The section's heading only.
    expect(find.textContaining('Not planned yet'), findsOneWidget);
  });

  group('the busiest week', () {
    Future<void> show(WidgetTester tester, List<String> dates) async {
      final h = await harness(tester, (h) async {
        for (final (i, d) in dates.indexed) {
          await h.addTask('T$i', date: d);
        }
        await finishedTasks(h, 1);
      });
      await pumpInsights(tester, h);
    }

    testWidgets('a tie of two each', (tester) async {
      await show(tester, [
        '2026-10-14',
        '2026-10-15',
        '2026-10-21',
        '2026-10-22',
        '2026-10-28',
      ]);
      expectSummary(tester, 'The busiest weeks have 2 deadlines each.');
    });

    testWidgets('one each', (tester) async {
      await show(tester, ['2026-10-14', '2026-10-21']);
      expectSummary(tester, 'No week has more than 1 deadline.');
    });

    testWidgets('one week ahead of the others', (tester) async {
      await show(tester, ['2026-10-14', '2026-10-21', '2026-10-22']);
      expectSummary(
        tester,
        'Busiest: the week of Mon 19 Oct, with 2 deadlines.',
      );
    });
  });

  testWidgets('open over midnight, the week moves on', (tester) async {
    // 23:55 in Manila: midnight comes before the longest wait is over.
    final h = await harness(tester, (h) async {
      final t = await h.addTask('Essay', date: '2026-10-13');
      await studiedSession(h, t.id, '2026-10-07');
    }, now: '2026-10-13 15:55');
    await pumpInsights(tester, h);
    expectSummary(
      tester,
      'You studied 45 m of 1 h planned in the last 7 days.',
    );
    h.advance(const Duration(minutes: 5, seconds: 1));
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await tester.pumpAndSettle();
    expectSummary(tester, 'Nothing was planned or studied in the last 7 days.');
    expectSummary(tester, 'No upcoming deadlines. 1 task is overdue.');
  });

  group('layouts', () {
    Future<PlanHarness> full(WidgetTester tester) => harness(tester, (h) async {
      await seedBasic(h, subject: 'Molecular biology and biochemistry II');
      await finishedTasks(h, 3);
      await h.addTask('Late', date: '2026-10-09');
    });

    for (final (width, height) in [
      (320.0, 700.0),
      (390.0, 844.0),
      (852.0, 393.0),
      (700.0, 900.0),
      (1024.0, 768.0),
      (1366.0, 1024.0),
    ]) {
      for (final scale in [1.5, 2.0]) {
        testWidgets('${width}x$height at text $scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final h = await full(tester);
          await pumpInsights(tester, h, width: width, height: height);
          expect(tester.takeException(), isNull);
          final list = find.byType(Scrollable).hitTestable().first;
          for (final title in ['Week of Mon 12 Oct', 'Open Plan']) {
            await tester.scrollUntilVisible(
              find.text(nb(title)),
              200,
              scrollable: list,
            );
            expect(tester.takeException(), isNull);
          }
        }, variant: bothPlatforms);
      }
    }

    testWidgets('labels that cannot fit become text rows', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = await harness(tester, seedBasic);
      await pumpInsights(tester, h, width: 320);
      expect(find.byKey(const ValueKey('planned 2026-10-12')), findsNothing);
      expect(find.text(nb('Daily values')), findsNothing);
      expect(
        find.text(nb('Mon 12 Oct: 45 m studied, 1 h planned')),
        findsOneWidget,
      );
      expectSummary(
        tester,
        'You studied 45 m of 1 h planned in the last 7 days.',
      );
    });

    for (final brightness in Brightness.values) {
      testWidgets('accessibility, ${brightness.name}', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final semantics = tester.ensureSemantics();
        final h = await full(tester);
        await pumpInsights(tester, h, width: 390);
        await tester.tap(find.text(nb('Daily values')));
        await tester.tap(find.text(nb('Overdue')));
        await tester.pumpAndSettle();
        final ios = debugDefaultTargetPlatformOverride == TargetPlatform.iOS;
        await expectLater(
          tester,
          meetsGuideline(
            ios ? iOSTapTargetGuideline : androidTapTargetGuideline,
          ),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(find.byType(AppButton), findsWidgets);
        semantics.dispose();
      }, variant: bothPlatforms);
    }
  });
}
