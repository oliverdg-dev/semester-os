import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/insights/application/insights_providers.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';
import 'package:semester_os/features/tasks/application/task_providers.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/insights_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/review_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// For tests that count engine runs: only plans are left to run it.
final _noCapacity = [capacityProvider.overrideWith((ref) async => null)];

Finder _plan() => appButton(AppButtonKind.filled, 'Plan this week');

/// Essay (due in the window), Soon (today+6), Far (today+7) and two overdue.
Future<void> _deadlines(PlanHarness h) async {
  await seedReview(h);
  await h.addTask('Soon', date: '2026-10-19');
  await h.addTask('Far', date: '2026-10-20');
  await h.addTask('Late', date: '2026-10-12');
  await h.addTask('Later still', date: '2026-10-09');
}

Future<PlanHarness> _open(
  WidgetTester tester,
  Future<void> Function(PlanHarness h) seeding, {
  SchedulerRunner? runner,
  double height = 2000,
  List<Override> overrides = const [],
}) async {
  final h = todayHarness();
  await tester.runAsync(() => seeding(h));
  await pumpPlan(
    tester,
    h,
    height: height,
    runner: runner,
    overrides: overrides,
  );
  await tapReviewLink(tester);
  return h;
}

void main() {
  group('figures', () {
    testWidgets('last seven days, coming up to today+6 and overdue apart', (
      tester,
    ) async {
      await _open(tester, _deadlines);
      expect(find.text(nb('45 m studied of 1 h planned.')), findsOneWidget);
      expect(
        find.text('Studied time counts finished sessions.'),
        findsOneWidget,
      );
      expect(find.text('2 deadlines in the next 7 days.'), findsOneWidget);
      expect(find.text('Essay'), findsOneWidget);
      expect(find.text('Soon'), findsOneWidget);
      expect(find.text('Far'), findsNothing);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.text('2 tasks are overdue.'), findsOneWidget);
      // Overdue rows stand under the overdue heading, not in the count above.
      expect(
        tester.getTopLeft(find.text('Late')).dy,
        greaterThan(tester.getTopLeft(find.text('Overdue')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Soon')).dy,
        lessThan(tester.getTopLeft(find.text('Overdue')).dy),
      );
      expect(appButtons(AppButtonKind.filled), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('one deadline is singular and no overdue section shows', (
      tester,
    ) async {
      await _open(tester, seedReview);
      expect(find.text('1 deadline in the next 7 days.'), findsOneWidget);
      expect(find.text('Overdue'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a studied week with nothing due says 0 deadlines', (
      tester,
    ) async {
      await _open(tester, (h) async {
        final essay = await seedReview(h);
        await h.tasks.complete(essay);
      });
      expect(find.text('0 deadlines in the next 7 days.'), findsOneWidget);
      expect(find.text('A quiet week'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a quiet week with nothing due', (tester) async {
      await _open(tester, (h) async {});
      expect(find.text('A quiet week'), findsOneWidget);
      expect(
        find.text('Nothing was planned or studied in the last 7 days.'),
        findsOneWidget,
      );
      expect(find.text('Coming up'), findsNothing);
      expect(find.text('Last 7 days'), findsNothing);
      expect(_plan(), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a quiet week keeps its deadlines in view', (tester) async {
      await _open(tester, (h) async {
        await h.addTask('Soon', date: '2026-10-19');
        await h.addTask('Late', date: '2026-10-09');
      });
      expect(find.text('A quiet week'), findsOneWidget);
      expect(find.text('1 deadline in the next 7 days.'), findsOneWidget);
      expect(find.text('Soon'), findsOneWidget);
      expect(find.text('1 task is overdue.'), findsOneWidget);
      expect(find.text('Late'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets(
      'a quiet week with only overdue work lists no empty Coming up',
      (tester) async {
        await _open(tester, (h) => h.addTask('Late', date: '2026-10-09'));
        expect(find.text('Coming up'), findsNothing);
        expect(find.text('Late'), findsOneWidget);
      },
      variant: bothPlatforms,
    );

    testWidgets('many deadlines: the button stays in reach and the list '
        'scrolls to its end', (tester) async {
      await _open(tester, (h) async {
        for (var i = 0; i < 60; i++) {
          await h.addTask('Task ${'$i'.padLeft(2, '0')}', date: '2026-10-19');
        }
      }, height: 800);
      expect(find.text('60 deadlines in the next 7 days.'), findsOneWidget);
      expect(_plan().hitTestable(), findsOneWidget);
      // Rows are built as they are reached.
      await tester.scrollUntilVisible(
        find.text('Task 59'),
        400,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('Task 59').hitTestable(), findsOneWidget);
      expect(_plan().hitTestable(), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a task added while it is open shows at once', (tester) async {
      final h = await _open(tester, seedReview);
      await seed(tester, () => h.addTask('New one', date: '2026-10-15'));
      await tester.pumpAndSettle();
      expect(find.text('2 deadlines in the next 7 days.'), findsOneWidget);
      expect(find.text('New one'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('getting there and back', () {
    testWidgets('from Plan: a row opens its form in the Plan tab, Back returns '
        'to the review, then to the Plan', (tester) async {
      await _open(tester, seedReview);
      await tapText(tester, 'Essay');
      expect(find.byType(TaskFormScreen), findsOneWidget);
      await tapBackButton(tester);
      expect(find.text('Coming up'), findsOneWidget);
      // Tab state is kept.
      await goToTab(tester, 'Today');
      await goToTab(tester, 'Plan');
      expect(find.text('Coming up'), findsOneWidget);
      await tapBackButton(tester);
      expect(find.text('Coming up'), findsNothing);
      expect(find.text('Update plan'), findsOneWidget);
    }, variant: bothPlatforms);

    for (final tab in ['Plan', 'Today']) {
      testWidgets('a form opened from the review in $tab stays in that tab', (
        tester,
      ) async {
        final h = todayHarness();
        await tester.runAsync(() => seedReview(h));
        await pumpHome(tester, h);
        final other = tab == 'Plan' ? 'Today' : 'Plan';
        if (tab == 'Plan') {
          await openFromPlan(tester);
        } else {
          await tapText(tester, 'Open review');
        }
        await tapText(tester, 'Essay');
        await goToTab(tester, other);
        expect(find.byType(TaskFormScreen), findsNothing);
        await goToTab(tester, tab);
        expect(find.byType(TaskFormScreen), findsOneWidget);
        await systemBack(tester);
        expect(find.text('Coming up'), findsOneWidget);
      }, variant: bothPlatforms);
    }

    testWidgets(
      'from Today: a row opens its form in Today, Back returns there',
      (tester) async {
        final h = todayHarness();
        await tester.runAsync(() => seedReview(h));
        await pumpHome(tester, h);
        await tapText(tester, 'Open review');
        expect(find.text('Coming up'), findsOneWidget);
        await tapText(tester, 'Essay');
        expect(find.byType(TaskFormScreen), findsOneWidget);
        await tapBackButton(tester);
        expect(find.text('Coming up'), findsOneWidget);
        await systemBack(tester);
        expect(find.text('Open review'), findsOneWidget);
        expect(find.text('Coming up'), findsNothing);
      },
      variant: bothPlatforms,
    );

    testWidgets('the Plan keeps the entry with no plan, no tasks and no study '
        'times', (tester) async {
      await _open(tester, (h) async {});
      expect(find.text('A quiet week'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('Plan this week', () {
    testWidgets('reviews today..today+6 and leaves later sessions alone', (
      tester,
    ) async {
      late String later;
      final h = await _open(tester, (h) async {
        final essay = await seedReview(h);
        later = (await h.addSession(essay, '2026-10-22', 18, 0)).id;
      });
      await tapText(tester, 'Plan this week');
      final proposal = reviewState(tester).proposal!;
      expect(proposal.weekPlan, isTrue);
      expect(proposal.horizonStart.toIso(), '2026-10-13');
      expect(proposal.horizonEnd.toIso(), '2026-10-19');
      await tapText(tester, 'Accept');
      final kept = await tester.runAsync(() => h.sessions.find(later));
      expect(kept, isNotNull);
    }, variant: bothPlatforms);

    testWidgets('a double tap builds one plan', (tester) async {
      var runs = 0;
      await _open(
        tester,
        seedReview,
        overrides: _noCapacity,
        runner: (input) async {
          runs++;
          return sched.plan(input);
        },
      );
      await tester.tap(find.text('Plan this week'));
      await tester.tap(find.text('Plan this week'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(runs, 1);
    }, variant: bothPlatforms);

    testWidgets('shows progress while it runs; a failure is coded and Retry '
        'keeps the week', (tester) async {
      final gate = Completer<void>();
      var fail = true;
      await _open(
        tester,
        // A far deadline, so the default range is longer than the week.
        (h) async {
          await seedReview(h);
          await h.addTask('Thesis', date: '2026-11-10');
        },
        runner: (input) async {
          if (!fail) return sched.plan(input);
          await gate.future;
          throw StateError('boom');
        },
      );
      await tester.tap(find.text('Plan this week'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        tester
            .widget<AppButton>(appButton(AppButtonKind.filled, 'Update plan'))
            .busy,
        isTrue,
      );
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('SEM-PLAN-003'), findsOneWidget);
      fail = false;
      await tapText(tester, 'Retry');
      expect(reviewState(tester).proposal!.horizonEnd.toIso(), '2026-10-19');
    }, variant: bothPlatforms);

    testWidgets('with no study times and no plan it lands on "When can you '
        'study?"', (tester) async {
      await _open(tester, (h) => h.addTask('Essay', date: '2026-10-16'));
      await tapText(tester, 'Plan this week');
      expect(find.text('When can you study?'), findsOneWidget);
      expect(reviewState(tester).proposal, isNull);
      await tapText(tester, 'Set study times');
      expect(find.text('Copy to weekdays'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('with no study times but a plan, the review offers to add '
        'some', (tester) async {
      await _open(tester, (h) async {
        final task = await h.addTask('Essay', date: '2026-10-16');
        await h.addSession(task.id, '2026-10-14', 18, 0);
      });
      await tapText(tester, 'Plan this week');
      expect(find.text('Add study time'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('an unsaved form in the Plan tab is asked about first', (
      tester,
    ) async {
      var runs = 0;
      final h = todayHarness();
      await tester.runAsync(() => seedReview(h));
      await pumpHome(
        tester,
        h,
        overrides: _noCapacity,
        runner: (input) async {
          runs++;
          return sched.plan(input);
        },
      );
      await openFromPlan(tester);
      await tapText(tester, 'Essay');
      await typeInto(tester, 0, 'Essay, edited');
      await goToTab(tester, 'Today');
      await tapText(tester, 'Open review');

      await tapText(tester, 'Plan this week');
      expect(find.text('Discard changes?'), findsOneWidget);
      await tapDialogButton(tester, 'Keep editing');
      expect(runs, 0);
      expect(find.text('Coming up'), findsOneWidget);
      await goToTab(tester, 'Plan');
      expect(find.text('Essay, edited'), findsOneWidget);

      await goToTab(tester, 'Today');
      await tapText(tester, 'Plan this week');
      await tapDialogButton(tester, 'Discard');
      expect(runs, 1);
      expect(reviewState(tester).proposal!.weekPlan, isTrue);
    }, variant: bothPlatforms);
  });

  group('states', () {
    testWidgets(
      'loading shows progress and no button; a failure offers Retry',
      (tester) async {
        final h = todayHarness();
        await tester.runAsync(() => seedReview(h));
        var broken = false;
        await pumpPlan(
          tester,
          h,
          overrides: [
            taskListProvider.overrideWith(
              (ref) =>
                  broken ? Stream.error(StateError('no')) : h.tasks.watchAll(),
            ),
          ],
        );
        await tapReviewLink(tester);
        expect(find.text('Coming up'), findsOneWidget);

        broken = true;
        containerOf(tester).invalidate(taskListProvider);
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Plan this week'), findsNothing);
        broken = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Coming up'), findsOneWidget);
      },
      variant: bothPlatforms,
    );

    testWidgets('while the figures load there is progress and no button', (
      tester,
    ) async {
      final h = todayHarness();
      await tester.runAsync(() => seedReview(h));
      await pumpPlan(
        tester,
        h,
        overrides: [
          weeklyReviewProvider.overrideWithValue(const AsyncValue.loading()),
        ],
      );
      await tester.ensureVisible(find.text('Weekly review'));
      await tester.tap(find.text('Weekly review'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Plan this week'), findsNothing);
    }, variant: bothPlatforms);
  });
}
