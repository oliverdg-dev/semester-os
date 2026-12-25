import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_format.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/grouped_list.dart';
import 'package:semester_os/features/insights/application/insights_providers.dart';
import 'package:semester_os/features/insights/domain/insights_figures.dart';
import 'package:semester_os/features/insights/presentation/insights_copy.dart';
import 'package:semester_os/features/insights/presentation/insights_screen.dart';
import 'package:semester_os/features/insights/presentation/weekly_review_screen.dart';
import 'package:semester_os/features/insights/presentation/widgets/insight_parts.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/tasks/domain/milestone.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show CapacitySummary, TaskPriority, TaskType;

import '../../support/insights_ui.dart';
import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/review_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart' hide bothPlatforms;

final _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

bool get _ios => debugDefaultTargetPlatformOverride == TargetPlatform.iOS;

/// What the engine answers next. [gate] holds the answer back.
class _Capacity {
  int? short;
  Completer<void>? gate;
  bool broken = false;
  int calls = 0;

  Future<CapacitySummary?> call() async {
    calls++;
    await gate?.future;
    if (broken) throw StateError('engine');
    final s = short;
    return s == null
        ? null
        : CapacitySummary(availableMinutes: 60, requiredMinutes: 60 + s);
  }

  late final overrides = [capacityProvider.overrideWith((ref) => call())];
}

Future<void> _answer(WidgetTester tester, _Capacity c, int? short) async {
  c.short = short;
  containerOf(tester).invalidate(capacityProvider);
  await tester.pumpAndSettle();
}

String _sentence(int short) => nb(InsightsCopy.shortfall(short));

Future<PlanHarness> _insights(
  WidgetTester tester,
  Future<void> Function(PlanHarness h) seeding, {
  _Capacity? capacity,
  double width = 400,
  double height = 2400,
  bool settle = true,
  String now = '2026-10-13 07:00',
}) async {
  final h = PlanHarness(now: now);
  await tester.runAsync(() => seeding(h));
  await pumpInsights(
    tester,
    h,
    width: width,
    height: height,
    settle: settle,
    overrides: capacity?.overrides ?? const [],
  );
  return h;
}

/// Something in every section, and tall enough to scroll.
Future<void> _full(PlanHarness h) async {
  await seedBasic(h);
  await h.addTask('Late', date: '2026-10-09');
  await finishedTasks(h, 3);
}

double _top(WidgetTester tester, String words) =>
    tester.getTopLeft(find.text(words).last).dy;

final _task = Task(
  id: 't',
  subjectId: null,
  title: 'T',
  description: null,
  type: TaskType.assignment,
  deadline: CivilDateTime(CivilDate(2026, 10, 16), 1439),
  estimatedMinutes: 60,
  priority: TaskPriority.medium,
  gradeWeightPct: null,
  status: TaskStatus.incomplete,
  completedAt: null,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

TypeEstimate _estimate(
  int difference, {
  TaskType type = TaskType.assignment,
  int count = 1,
}) => TypeEstimate(
  type,
  count: count,
  estimatedMinutes: 600,
  trackedMinutes: 600 + difference,
);

void main() {
  group('copy', () {
    test('the shortfall is rounded up, never to nothing', () {
      for (final (minutes, shown) in [
        (1, 5),
        (5, 5),
        (6, 10),
        (59, 60),
        (60, 60),
        (61, 75),
        (599, 600),
        (600, 600),
        (601, 660),
        (4014, 4020),
      ]) {
        expect(InsightsCopy.roundedUp(minutes), shown, reason: '$minutes');
      }
      expect(InsightsCopy.shortfall(0), InsightsCopy.fits);
      expect(
        InsightsCopy.shortfall(4014),
        nb('About 67 h of work is beyond your study time.')
            .replaceAll('About\u00a0', 'About '),
      );
    });

    test('spoken durations', () {
      for (final (minutes, spoken) in [
        (0, '0 minutes'),
        (1, '1 minute'),
        (45, '45 minutes'),
        (60, '1 hour'),
        (61, '1 hour 1 minute'),
        (165, '2 hours 45 minutes'),
        (6005, '100 hours 5 minutes'),
      ]) {
        expect(spokenDurations(formatMinutes(minutes)), spoken);
        expect(spokenDurations(InsightsCopy.minutes(minutes)), spoken);
      }
      expect(
        spokenDurations('3 more, 5 mins, 2 months'),
        '3 more, 5 mins, 2 months',
      );
    });

    test('the deadline summary always says what is overdue', () {
      final today = CivilDate(2026, 10, 13);
      String said(List<DeadlineWeek> weeks, int overdue) =>
          InsightsCopy.deadlineSummary(
            DeadlineConcentration(
              weeks: weeks,
              overdue: List.filled(overdue, _task),
            ),
            today,
          );
      final one = DeadlineWeek(CivilDate(2026, 10, 12), [_task]);
      final two = DeadlineWeek(CivilDate(2026, 10, 19), [_task, _task]);
      expect(said([], 0), 'No open deadlines.');
      expect(said([], 1), 'No upcoming deadlines. 1 task is overdue.');
      expect(said([one], 0), '1 deadline in the week of Mon 12 Oct.');
      expect(
        said([one], 1),
        '1 deadline in the week of Mon 12 Oct. 1 task is overdue.',
      );
      expect(
        said([one, two], 3),
        'Busiest: the week of Mon 19 Oct, with 2 deadlines. '
        '3 tasks are overdue.',
      );
      expect(
        said([one, one], 2),
        'No week has more than 1 deadline. 2 tasks are overdue.',
      );
      expect(
        said([two, two], 2),
        'The busiest weeks have 2 deadlines each. 2 tasks are overdue.',
      );
    });

    test('the estimate finding', () {
      String said(List<TypeEstimate> e) =>
          InsightsCopy.estimateFinding(e).replaceAll('\u00a0', ' ');
      expect(said([]), 'No finished task has tracked time yet.');
      expect(
        said([_estimate(45)]),
        '1 finished assignment took 45 m longer than estimated.',
      );
      expect(
        said([_estimate(-90, type: TaskType.quiz, count: 3)]),
        '3 finished quizzes together took 1 h 30 m shorter than estimated.',
      );
      expect(
        said([_estimate(0)]),
        '1 finished assignment matched its estimate.',
      );
      expect(
        said([_estimate(0, type: TaskType.other, count: 2)]),
        '2 finished other tasks together matched their total estimate.',
      );
      expect(
        said([_estimate(0), _estimate(0, type: TaskType.exam)]),
        'Studied time matched the estimated total for every type.',
      );
      // The largest either way; a tie goes to the first type.
      expect(
        said([_estimate(30), _estimate(-31, type: TaskType.project)]),
        '1 finished project took 31 m shorter than estimated.',
      );
      expect(
        said([_estimate(-30), _estimate(30, type: TaskType.project)]),
        '1 finished assignment took 30 m shorter than estimated.',
      );
      expect(
        said([_estimate(0), _estimate(1, type: TaskType.reading)]),
        '1 finished reading took 1 m longer than estimated.',
      );
    });

    test('the week to be planned, over month and year ends', () {
      expect(
        ReviewCopy.planDates(CivilDate(2026, 10, 13)),
        'Plans Tue 13 Oct to Mon 19 Oct.',
      );
      expect(
        ReviewCopy.planDates(CivilDate(2026, 10, 28)),
        'Plans Wed 28 Oct to Tue 3 Nov.',
      );
      expect(
        ReviewCopy.planDates(CivilDate(2026, 12, 28)),
        'Plans Mon 28 Dec to Sun 3 Jan 2027.',
      );
      // Over the spring clock change: civil days, not 24-hour steps.
      expect(
        ReviewCopy.planDates(CivilDate(2027, 3, 8)),
        'Plans Mon 8 Mar to Sun 14 Mar.',
      );
    });
  });

  group('the shortfall leads', () {
    testWidgets('only above zero, once, with its icon, ink and action', (
      tester,
    ) async {
      final c = _Capacity()..short = 0;
      await _insights(tester, _full, capacity: c);
      void last() {
        expect(
          _top(tester, 'Not planned yet'),
          greaterThan(_top(tester, 'Estimated and studied time')),
        );
        expect(find.byType(CapacityLine), findsNothing);
        expect(find.text('Add study time'), findsNothing);
        expect(find.text('Open Plan'), findsOneWidget);
      }

      last();
      await _answer(tester, c, null);
      last();

      await _answer(tester, c, 1);
      expect(find.text(_sentence(1)), findsOneWidget);
      expect(find.byType(CapacityLine), findsOneWidget);
      // Above every other section, under the suggestion.
      expect(
        tester.getTopLeft(find.text(_sentence(1))).dy,
        lessThan(_top(tester, 'Last 7 days')),
      );
      expect(
        tester.getTopLeft(find.text(_sentence(1))).dy,
        greaterThan(tester.getTopLeft(find.textContaining('usually take')).dy),
      );
      expect(find.text('All open work is planned.'), findsNothing);
      expect(find.textContaining('not planned yet.'), findsOneWidget);
      final icon = tester.widget<Icon>(
        find.descendant(
          of: find.byType(CapacityLine),
          matching: find.byType(Icon),
        ),
      );
      final colors = tester.element(find.byType(CapacityLine));
      expect(
        icon.icon,
        _ios ? CupertinoIcons.exclamationmark_triangle : Icons.warning_amber,
      );
      expect(icon.color, colors.semantic.capacity);
      // The words are neutral: indigo words read as a link.
      expect(
        tester.widget<Text>(find.text(_sentence(1))).style!.color,
        Theme.of(colors).colorScheme.onSurface,
      );
      await tester.tap(find.text('Add study time'));
      await tester.pumpAndSettle();
      expect(find.text('Copy to weekdays'), findsOneWidget);
    }, variant: _both);

    for (final width in [400.0, 1366.0]) {
      testWidgets('arriving under a reader moves nothing they see, $width', (
        tester,
      ) async {
        final c = _Capacity()..short = 0;
        final height = width > 600 ? 560.0 : 420.0;
        // A long week, so there is page left below the row that is read: at the
        // very end of a page that got shorter the view would have to move.
        await _insights(
          tester,
          (h) async {
            await _full(h);
            for (var i = 0; i < 15; i++) {
              await h.addTask('More $i', date: '2026-10-17', estimate: 15);
            }
          },
          capacity: c,
          width: width,
          height: height,
        );
        await tester.ensureVisible(
          find.text('Week of Mon 12 Oct', skipOffstage: false),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Week of Mon 12 Oct'));
        await tester.pumpAndSettle();
        final node = Focus.of(tester.element(find.text('Week of Mon 12 Oct')));
        node.requestFocus();
        await tester.pump();
        final at = tester.getTopLeft(find.text('Week of Mon 12 Oct')).dy;

        for (final short in [360, 90, 0, 360, null]) {
          await _answer(tester, c, short);
          expect(
            tester.getTopLeft(find.text('Week of Mon 12 Oct')).dy,
            moreOrLessEquals(at, epsilon: 0.5),
            reason: '$short',
          );
          expect(find.text('Essay'), findsOneWidget, reason: '$short');
          expect(FocusManager.instance.primaryFocus, same(node));
        }
        expect(tester.takeException(), isNull);
      }, variant: _both);
    }

    testWidgets('focus stays on a button of the section as it moves', (
      tester,
    ) async {
      final c = _Capacity()..short = 0;
      await _insights(tester, _full, capacity: c);
      Focus.of(tester.element(find.text('Open Plan'))).requestFocus();
      await tester.pump();
      final node = FocusManager.instance.primaryFocus;
      for (final short in [360, 0]) {
        await _answer(tester, c, short);
        expect(
          FocusManager.instance.primaryFocus,
          same(node),
          reason: '$short',
        );
        expect(Focus.of(tester.element(find.text('Open Plan'))), same(node));
      }
    }, variant: _both);

    testWidgets('at the top of the page it shows at once', (tester) async {
      final c = _Capacity()..gate = Completer<void>();
      await _insights(tester, _full, capacity: c, height: 700, settle: false);
      expect(find.byType(CapacityLine), findsNothing);
      c
        ..short = 360
        ..gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CapacityLine).hitTestable(), findsOneWidget);
    }, variant: _both);

    testWidgets('the real engine: behind leads, on Insights and the review', (
      tester,
    ) async {
      await _insights(tester, seedBehind);
      final said = find.textContaining('beyond your study time');
      expect(said, findsOneWidget);
      expect(tester.getTopLeft(said).dy, lessThan(_top(tester, 'Last 7 days')));
    }, variant: _both);

    testWidgets('the review repeats it above the action, only above zero', (
      tester,
    ) async {
      final c = _Capacity()..short = 360;
      final h = todayHarness();
      await tester.runAsync(() => seedReview(h));
      await pumpPlan(tester, h, height: 1200, overrides: c.overrides);
      await tapReviewLink(tester);
      final said = find.text(_sentence(360));
      expect(said, findsOneWidget);
      expect(
        tester.getTopLeft(said).dy,
        lessThan(tester.getTopLeft(find.text('Plan this week')).dy),
      );
      expect(find.text('Plans Tue 13 Oct to Mon 19 Oct.'), findsOneWidget);
      for (final none in [0, null]) {
        await _answer(tester, c, none);
        expect(find.byType(CapacityLine), findsNothing, reason: '$none');
        expect(find.text('Plan this week'), findsOneWidget);
      }
    }, variant: _both);

    testWidgets('the review dates the week over a year end', (tester) async {
      final h = todayHarness(now: '2026-12-29 07:00');
      await tester.runAsync(() => h.addDailyWindow(16 * 60, 21 * 60));
      await pumpPlan(tester, h, height: 1200);
      await tapReviewLink(tester);
      expect(find.text('Plans Tue 29 Dec to Mon 4 Jan 2027.'), findsOneWidget);
    }, variant: _both);
  });

  group('the capacity result is announced once', () {
    final said = InsightsCopy.shortfall(360);

    Future<List<String>> heard(WidgetTester tester) async => [
      for (final a in tester.takeAnnouncements()) a.message,
    ];

    void expectLive(WidgetTester tester, Finder f, bool live) {
      if (_ios) return;
      expect(tester.getSemantics(f).flagsCollection.isLiveRegion, live);
    }

    testWidgets('after Checking, not on later unchanged refreshes', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final c = _Capacity()..gate = Completer<void>();
      await _insights(tester, seedBasic, capacity: c, settle: false);
      expectLive(tester, find.text('Checking your study time.'), false);
      tester.takeAnnouncements();
      c
        ..short = 360
        ..gate!.complete();
      await tester.pumpAndSettle();
      expect(await heard(tester), _ios ? [spokenDurations(said)] : isEmpty);
      expectLive(tester, find.text(nb(said)), true);
      expect(
        tester.getSemantics(find.text(nb(said))).label,
        spokenDurations(said),
      );
      for (var i = 0; i < 3; i++) {
        await _answer(tester, c, 360);
      }
      expect(await heard(tester), isEmpty);
      semantics.dispose();
    }, variant: _both);

    testWidgets('after Retry, also when it fails again', (tester) async {
      final semantics = tester.ensureSemantics();
      final c = _Capacity();
      await _insights(tester, seedBasic, capacity: c);
      const unknown =
          'Whether all the work fits your study time is unknown right now.';
      tester.takeAnnouncements();

      for (final (short, words) in [(null, unknown), (360, said)]) {
        c
          ..short = short
          ..gate = Completer<void>();
        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Checking your study time.'), findsOneWidget);
        expectLive(tester, find.text('Checking your study time.'), false);
        expect(await heard(tester), isEmpty);
        c.gate!.complete();
        await tester.pumpAndSettle();
        expect(await heard(tester), _ios ? [spokenDurations(words)] : isEmpty);
        expectLive(tester, find.text(nb(words)), true);
      }
      semantics.dispose();
    }, variant: _both);
  });

  group('overdue rows read as on Today', () {
    void expectRow(WidgetTester tester) {
      expect(find.text('Overdue since Fri 9 Oct'), findsOneWidget);
      expect(
        find.byIcon(
          _ios ? CupertinoIcons.exclamationmark_circle : Icons.error_outline,
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Lab report, Biology, Due Fri 9 Oct, end of day, '
          'Overdue since Fri 9 Oct',
        ),
        findsOneWidget,
      );
    }

    testWidgets('on Insights and in the review', (tester) async {
      final semantics = tester.ensureSemantics();
      await _insights(tester, seedBehind);
      await tester.tap(find.text('Overdue'));
      await tester.pumpAndSettle();
      expectRow(tester);
      await tester.tap(find.text('Weekly review'));
      await tester.pumpAndSettle();
      expectRow(tester);
      expect(find.text('1 task is overdue.'), findsOneWidget);
      semantics.dispose();
    }, variant: _both);
  });

  group('a week with nothing studied', () {
    testWidgets('offers the weekly review, and Back returns', (tester) async {
      await _insights(tester, seedBehind);
      await tester.tap(find.text('Weekly review'));
      await tester.pumpAndSettle();
      expect(find.text('Plan this week'), findsOneWidget);
      await systemBack(tester);
      expect(find.text('Plan this week'), findsNothing);
      expect(find.text('Deadlines by week'), findsOneWidget);
    }, variant: _both);

    testWidgets('not with study on record, nor with nothing planned', (
      tester,
    ) async {
      await _insights(tester, seedBasic);
      expect(find.text('Weekly review'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await _insights(tester, (h) async {
        final t = await h.addTask('Essay', date: '2026-10-30');
        await studiedSession(h, t.id, '2026-09-01');
      });
      expect(find.textContaining('Nothing was planned'), findsOneWidget);
      expect(find.text('Weekly review'), findsNothing);
    }, variant: _both);
  });

  testWidgets('estimate rows are spoken with commas, the question is a '
      'heading, and the legend follows the bars', (tester) async {
    final semantics = tester.ensureSemantics();
    await _insights(tester, _full);
    expect(
      find.bySemanticsLabel(
        'Assignments, 3 tasks, estimated 6 hours, studied 8 hours 15 minutes, '
        '2 hours 15 minutes longer',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        nb(
          '3 finished assignments together took 2 h 15 m longer than '
          'estimated.',
        ),
      ),
      findsOneWidget,
    );
    final question = find.textContaining('usually take');
    expect(tester.getSemantics(question).flagsCollection.isHeader, isTrue);
    expect(
      tester.getTopLeft(find.text('Planned').first).dx,
      lessThan(tester.getTopLeft(find.text('Studied')).dx),
    );
    semantics.dispose();
  }, variant: _both);

  group('answered notes are not Tab stops', () {
    Future<void> tabAround(WidgetTester tester, String label) async {
      for (var i = 0; i < 40; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus?.debugLabel, isNot(label));
      }
    }

    testWidgets('after an estimate answer', (tester) async {
      await _insights(tester, _full);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'estimate answer');
      await tabAround(tester, 'estimate answer');
    }, variant: _both);

    testWidgets('after dismissing the card', (tester) async {
      final h = todayHarness();
      await tester.runAsync(() => seedReview(h));
      await pumpHome(tester, h);
      await tapText(tester, 'Dismiss');
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'weekly review dismissed',
      );
      await tabAround(tester, 'weekly review dismissed');
    }, variant: _both);
  });

  group('rows of a group on iOS', () {
    testWidgets('respond and highlight from edge to edge, and by keyboard', (
      tester,
    ) async {
      await _insights(tester, _full);
      final row = find.ancestor(
        of: find.text('Week of Mon 12 Oct'),
        matching: find.byType(GroupedRow),
      );
      final section = find.ancestor(
        of: row,
        matching: find.byType(GroupedSection),
      );
      final rect = tester.getRect(row);
      expect(rect.width, tester.getSize(section).width);

      Color? fill() => tester
          .widgetList<ColoredBox>(
            find.descendant(of: row, matching: find.byType(ColoredBox)),
          )
          .first
          .color;
      final edge = rect.centerLeft + const Offset(2, 0);
      final press = await tester.startGesture(edge);
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        fill(),
        Theme.of(tester.element(row)).colorScheme.surfaceContainerHighest,
      );
      await press.up();
      await tester.pumpAndSettle();
      expect(find.text('Essay'), findsOneWidget);

      Focus.of(tester.element(find.text('Week of Mon 12 Oct'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Essay'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('wide layouts', () {
    for (final width in [1024.0, 1366.0]) {
      testWidgets('the review has two columns, read left then right, $width', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final h = todayHarness();
        await tester.runAsync(() async {
          await seedReview(h);
          await h.addTask('Late', date: '2026-10-09');
        });
        await pumpPlan(tester, h, width: width, height: 800);
        await tapReviewLink(tester);
        final left = tester.getTopLeft(find.text('Last 7 days'));
        final right = tester.getTopLeft(find.text('Coming up'));
        expect(right.dy, left.dy);
        expect(right.dx, greaterThan(left.dx + 200));
        expect(
          tester.getTopRight(find.text('Plan this week')).dx,
          lessThan(right.dx),
        );
        final labels = [
          for (final n in tester.semantics.simulatedAccessibilityTraversal())
            n.label,
        ];
        var last = -1;
        for (final mark in ['Last 7', 'Plan this week', 'Coming up', 'Late']) {
          final at = labels.indexWhere((l) => l.contains(mark), last + 1);
          expect(at, greaterThan(last), reason: '$mark in $labels');
          last = at;
        }
        semantics.dispose();
      }, variant: _both);
    }

    for (final (width, short) in [
      (700.0, 0),
      (700.0, 360),
      (1366.0, 0),
      (1366.0, 360),
    ]) {
      testWidgets('Insights fills its last row, $width, short $short', (
        tester,
      ) async {
        await _insights(
          tester,
          _full,
          width: width,
          capacity: _Capacity()..short = short,
        );
        final sections = find.byType(InsightSection).evaluate().toList();
        expect(sections, hasLength(5));
        double right(Finder f) => tester.getRect(f).right;
        // The workload legend says "Not planned yet" too: the heading is last.
        Finder of(String header) => find
            .ancestor(
              of: find.text(header).last,
              matching: find.byType(InsightSection),
            )
            .first;
        final edge = [
          for (var i = 0; i < 5; i++) right(find.byType(InsightSection).at(i)),
        ].reduce((a, b) => a > b ? a : b);
        expect(
          right(
            of(short > 0 ? 'Estimated and studied time' : 'Not planned yet'),
          ),
          moreOrLessEquals(edge, epsilon: 0.5),
        );
      }, variant: _both);
    }
  });

  group('a long review', () {
    for (final width in [400.0, 1366.0]) {
      testWidgets('builds only the rows near the screen, $width', (
        tester,
      ) async {
        final h = todayHarness();
        await tester.runAsync(() async {
          await h.addDailyWindow(16 * 60, 21 * 60);
          await h.db.transaction(() async {
            for (var i = 0; i < 100; i++) {
              final n = '$i'.padLeft(3, '0');
              await h.addTask('Soon $n', date: '2026-10-19', estimate: 15);
              await h.addTask('Late $n', date: '2026-10-09', estimate: 15);
            }
          });
        });
        await pumpPlan(tester, h, width: width, height: 800);
        await tapReviewLink(tester);
        expect(find.text('Soon 000'), findsOneWidget);
        expect(find.byType(TapRow).evaluate().length, lessThan(40));
        // The Plan under this page lists them too: look at the review's rows.
        Finder row(String title) =>
            find.widgetWithText(TapRow, title, skipOffstage: false);
        expect(row('Soon 099'), findsNothing);
        expect(row('Late 099'), findsNothing);
        await tester.scrollUntilVisible(
          row('Late 099'),
          2000,
          maxScrolls: 100,
          scrollable: find.byType(Scrollable).last,
        );
        expect(row('Late 099'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, variant: _both);
    }
  });

  group('bars', () {
    for (final (name, scheduled, unplanned) in [
      ('a small part not planned', 6000, 15),
      ('a small part planned', 15, 6000),
      ('one minute of each', 1, 1),
    ]) {
      testWidgets('$name stays at least 6 wide and inside at 320', (
        tester,
      ) async {
        await _insights(tester, (h) async {
          await h.addDailyWindow(16 * 60, 21 * 60);
          final t = await h.addTask(
            'Big',
            estimate: scheduled + unplanned,
            date: '2026-11-30',
          );
          await studiedSession(h, t.id, '2026-09-01', studied: 0);
          await h.addSession(t.id, '2026-10-20', 16, 0, minutes: scheduled);
          final other = await h.addTask('Seen', date: '2026-10-30');
          await studiedSession(h, other.id, '2026-09-02');
          await h.tasks.complete(other.id);
        }, width: 320);
        final bars = find.descendant(
          of: find.widgetWithText(InsightSection, 'Work ahead by subject'),
          matching: find.byType(Bar),
        );
        final drawn = [
          for (var i = 0; i < bars.evaluate().length; i++)
            if (tester.getSize(bars.at(i)).height == 8)
              tester.getRect(bars.at(i)),
        ];
        expect(drawn, hasLength(2));
        for (final bar in drawn) {
          expect(bar.width, greaterThanOrEqualTo(Bar.minExtent));
          expect(bar.left, greaterThanOrEqualTo(0));
          expect(bar.right, lessThanOrEqualTo(320));
        }
        expect(tester.takeException(), isNull);
      }, variant: _both);
    }
  });

  group('a name that looks like a duration', () {
    for (final (name, mangled) in [
      ('Unit 3 h', 'Unit 3 hours'),
      ('5 m', '5 minutes'),
      ('2 h lab', '2 hours lab'),
    ]) {
      testWidgets('"$name" is read as written', (tester) async {
        final semantics = tester.ensureSemantics();
        Future<void> seeding(PlanHarness h) async {
          // The week starts today, so Today has the card.
          await seedReview(h);
          final s = (await h.subjects.summaries()).single.subject;
          await h.subjects.update(
            s.id,
            SubjectInput(name: name, colorIndex: 0),
          );
          await h.addTask(name, date: '2026-10-16', subjectId: s.id);
          await h.addTask(name, date: '2026-10-09', subjectId: s.id);
        }

        List<String> read() {
          final labels = [
            for (final n in tester.semantics.simulatedAccessibilityTraversal())
              n.label,
          ];
          for (final label in labels) {
            expect(
              label,
              isNot(matches(RegExp('(?<![0-9])${RegExp.escape(mangled)}'))),
            );
          }
          return labels;
        }

        await _insights(tester, seeding);
        for (final row in ['Overdue', 'Week of Tue 13 Oct']) {
          await tester.tap(find.text(row));
          await tester.pumpAndSettle();
        }
        var labels = read();
        expect(labels, contains(startsWith('$name has ')), reason: '$labels');
        expect(labels.where((l) => l.contains(name)).length, greaterThan(3));
        await goToTab(tester, 'Today');
        read();
        await tapText(tester, 'Open review');
        labels = read();
        expect(labels.where((l) => l.contains(name)), isNotEmpty);
        semantics.dispose();
      }, variant: _both);
    }
  });

  group('Retry by keyboard', () {
    testWidgets('keeps focus while it checks, and checks once', (tester) async {
      final c = _Capacity();
      await _insights(tester, seedBasic, capacity: c);
      Focus.of(tester.element(find.text('Retry'))).requestFocus();
      await tester.pump();
      final node = FocusManager.instance.primaryFocus;
      c.gate = Completer<void>();
      final before = c.calls;
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Checking your study time.'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus, same(node));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(c.calls, before + 1);
      // Unknown again: the button and the focus are still there.
      c.gate!.complete();
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, same(node));
      expect(Focus.of(tester.element(find.text('Retry'))), same(node));
    }, variant: _both);

    for (final focused in [true, false]) {
      testWidgets('success, Retry focused: $focused', (tester) async {
        final c = _Capacity();
        await _insights(tester, seedBasic, capacity: c);
        final on = focused ? 'Retry' : 'Open Plan';
        // Not focused: the person has moved on to another control.
        final other = find.text(focused ? on : 'Daily values');
        Focus.of(tester.element(other)).requestFocus();
        await tester.pump();
        final node = FocusManager.instance.primaryFocus;
        c.short = 0;
        if (focused) {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          await tester.tap(find.text('Retry'));
        }
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsNothing);
        expect(
          FocusManager.instance.primaryFocus,
          focused
              ? same(Focus.of(tester.element(find.text('Open Plan'))))
              : same(node),
        );
      }, variant: _both);
    }
  });

  for (final size in const [Size(400, 500), Size(320, 568), Size(400, 700)]) {
    testWidgets('a shortfall after Retry at ${size.width.round()}x'
        '${size.height.round()}: the focused "Open Plan" is on screen', (
      tester,
    ) async {
      final c = _Capacity();
      await _insights(
        tester,
        _full,
        capacity: c,
        width: size.width,
        height: size.height,
      );
      final retry = find.text('Retry', skipOffstage: false);
      await tester.scrollUntilVisible(
        find.text('Retry'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      Focus.of(tester.element(retry)).requestFocus();
      await tester.pumpAndSettle();
      c.short = 360;
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      final button = find.text('Open Plan');
      expect(
        FocusManager.instance.primaryFocus,
        same(Focus.of(tester.element(button))),
      );
      final rect = tester.getRect(button);
      expect(rect.top, greaterThanOrEqualTo(0), reason: '$rect');
      expect(rect.bottom, lessThanOrEqualTo(size.height), reason: '$rect');
      // Not under the app bar either.
      expect(button.hitTestable(), findsOneWidget);
    }, variant: _both);
  }

  testWidgets('first opened during a recheck, Insights keeps the answer', (
    tester,
  ) async {
    final h = todayHarness();
    await tester.runAsync(() => seedBehind(h));
    final c = _Capacity()..short = 360;
    await pumpPlan(tester, h, width: 400, height: 2400, overrides: c.overrides);
    await tapReviewLink(tester);
    c.gate = Completer<void>();
    containerOf(tester).invalidate(capacityProvider);
    await tester.pump();
    await tester.tap(find.text('Insights').last);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(c.calls, 2);
    expect(find.text(_sentence(360)), findsOneWidget);
    expect(find.text('Add study time'), findsOneWidget);
    expect(find.text('Checking your study time.'), findsNothing);
    c.gate!.complete();
    await tester.pumpAndSettle();
  }, variant: _both);

  group('an engine that throws', () {
    const unknown =
        'Whether all the work fits your study time is unknown right now.';

    testWidgets('its first "unknown" is announced once', (tester) async {
      final semantics = tester.ensureSemantics();
      final c = _Capacity()
        ..broken = true
        ..gate = Completer<void>();
      await _insights(tester, seedBasic, capacity: c, settle: false);
      tester.takeAnnouncements();
      c.gate!.complete();
      // The one automatic retry.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      expect(find.text(unknown), findsOneWidget);
      expect([
        for (final a in tester.takeAnnouncements()) a.message,
      ], _ios ? [unknown] : isEmpty);
      if (!_ios) {
        expect(
          tester.getSemantics(find.text(unknown)).flagsCollection.isLiveRegion,
          isTrue,
        );
      }
      // A later recheck that fails too says nothing.
      containerOf(tester).invalidate(capacityProvider);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text(unknown), findsOneWidget);
      expect(tester.takeAnnouncements(), isEmpty);
      semantics.dispose();
    }, variant: _both);

    testWidgets('after a shortfall it reads unknown, not the old figure', (
      tester,
    ) async {
      final c = _Capacity()..short = 360;
      await _insights(tester, seedBasic, capacity: c);
      expect(find.text(_sentence(360)), findsOneWidget);
      c.broken = true;
      containerOf(tester).invalidate(capacityProvider);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      expect(find.text(unknown), findsOneWidget);
      expect(find.text(_sentence(360)), findsNothing);
      expect(find.byType(CapacityLine), findsNothing);
      expect(
        _top(tester, 'Not planned yet'),
        greaterThan(_top(tester, 'Estimated and studied time')),
      );
    }, variant: _both);
  });

  group('the review never waits for the engine', () {
    Future<PlanHarness> open(
      WidgetTester tester,
      _Capacity c, {
      double width = 400,
      double height = 900,
    }) async {
      final h = todayHarness();
      await tester.runAsync(() => seedReview(h));
      await pumpPlan(
        tester,
        h,
        width: width,
        height: height,
        overrides: c.overrides,
      );
      await tester.ensureVisible(find.text('Weekly review'));
      await tester.tap(find.text('Weekly review'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return h;
    }

    for (final engine in ['never finishes', 'throws', 'is slow']) {
      testWidgets('an engine that $engine: the page is usable at once', (
        tester,
      ) async {
        final c = _Capacity()
          ..broken = engine == 'throws'
          ..gate = engine == 'throws' ? null : Completer<void>();
        await open(tester, c);
        expect(find.text('Coming up'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(CapacityLine), findsNothing);
        await tapText(tester, 'Plan this week');
        expect(reviewState(tester).proposal!.weekPlan, isTrue);
        if (engine == 'is slow') c.gate!.complete();
      }, variant: _both);
    }

    for (final (layout, width, height, scale) in [
      ('pinned', 400.0, 900.0, 1.0),
      ('pinned', 400.0, 1400.0, 3.0),
      ('one column, unpinned', 852.0, 320.0, 1.0),
      ('one column, unpinned', 400.0, 800.0, 3.0),
      ('two columns', 1366.0, 800.0, 1.0),
      ('two columns', 1366.0, 1024.0, 3.0),
    ]) {
      testWidgets('the button never moves, $layout at $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final c = _Capacity()..gate = Completer<void>();
        await open(tester, c, width: width, height: height);
        final button = find.widgetWithText(
          AppButton,
          'Plan this week',
          skipOffstage: false,
        );
        await tester.ensureVisible(button);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final before = tester.getRect(button);
        final line = find.byType(CapacityLine, skipOffstage: false);
        expect(line, findsNothing);

        c
          ..short = 360
          ..gate!.complete();
        await tester.pumpAndSettle();
        expect(line, findsOneWidget);
        expect(tester.getRect(button), before, reason: 'arrived');
        final below = tester.getTopLeft(line).dy > before.top;
        expect(below, layout != 'pinned');

        // A much longer figure, then none.
        for (final short in [599999, 0]) {
          c.short = short;
          containerOf(tester).invalidate(capacityProvider);
          await tester.pumpAndSettle();
          expect(tester.getRect(button), before, reason: '$short');
        }
        expect(line, findsNothing);
        expect(tester.takeException(), isNull);
      }, variant: _both);
    }

    testWidgets('a shortfall of one minute shows the sentence', (tester) async {
      final c = _Capacity()..short = 1;
      final h = todayHarness();
      await tester.runAsync(() => seedReview(h));
      await pumpPlan(tester, h, height: 1200, overrides: c.overrides);
      await tapReviewLink(tester);
      expect(find.text(_sentence(1)), findsOneWidget);
    }, variant: _both);
  });

  group('the scroll position', () {
    ScrollPosition position(WidgetTester tester) =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;

    RenderSliver lead(WidgetTester tester) => tester.renderObject<RenderSliver>(
      find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_AnchoredSliver',
        skipOffstage: false,
      ),
    );

    Future<void> long(PlanHarness h) async {
      // With a suggestion, so there is something above the section.
      await _full(h);
      for (var i = 0; i < 15; i++) {
        await h.addTask('More $i', date: '2026-10-17', estimate: 15);
      }
    }

    testWidgets('leaving while partly scrolled past stops at the header', (
      tester,
    ) async {
      final c = _Capacity()..short = 360;
      await _insights(tester, long, capacity: c, height: 500);
      final above = lead(tester).constraints.precedingScrollExtent;
      expect(above, greaterThan(100));
      expect(lead(tester).geometry!.scrollExtent, greaterThan(60));
      position(tester).jumpTo(above + 30);
      await tester.pumpAndSettle();
      await _answer(tester, c, 0);
      expect(position(tester).pixels, moreOrLessEquals(above, epsilon: 0.5));
    }, variant: _both);

    testWidgets('a new width is not taken for a change to hold against', (
      tester,
    ) async {
      final c = _Capacity()..short = 360;
      await _insights(tester, long, capacity: c, width: 500, height: 500);
      final height = lead(tester).geometry!.scrollExtent;
      position(tester)
          .jumpTo(lead(tester).constraints.precedingScrollExtent + height + 40);
      await tester.pumpAndSettle();
      final at = position(tester).pixels;
      resizeWindow(tester, const Size(320, 500));
      await tester.pumpAndSettle();
      // The section really did change height.
      expect(lead(tester).geometry!.scrollExtent, isNot(height));
      expect(position(tester).pixels, moreOrLessEquals(at, epsilon: 0.5));
    }, variant: _both);
  });

  testWidgets('an overdue row says its progress as Today does', (tester) async {
    final semantics = tester.ensureSemantics();
    await _insights(tester, (h) async {
      await seedBasic(h);
      final late = await h.tasks.create(
        TaskInput(
          title: 'Poster',
          type: TaskType.project,
          deadline: CivilDateTime(CivilDate(2026, 10, 9), 1439),
          estimatedMinutes: 120,
          milestones: const [
            MilestoneInput(title: 'Draft', isCompleted: true),
            MilestoneInput(title: 'Print'),
          ],
        ),
      );
      await studiedSession(h, late.id, '2026-10-08');
    });
    await tester.tap(find.text('Overdue'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        'Poster, Due Fri 9 Oct, end of day, Overdue since Fri 9 Oct, '
        'Studied 45 minutes of 2 hours estimated, 1 of 2 done',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  }, variant: _both);

  testWidgets('the Use button and the Today card are spoken in words', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _insights(tester, _full);
    expect(find.bySemanticsLabel('Use 2 hours 45 minutes'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    final h = todayHarness();
    await tester.runAsync(() => seedReview(h));
    await pumpHome(tester, h);
    expect(
      find.bySemanticsLabel(
        'You studied 45 minutes of 1 hour planned in the last 7 days.',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  }, variant: _both);

  testWidgets('an expanded review with nothing due is one column', (
    tester,
  ) async {
    final h = todayHarness();
    await pumpPlan(tester, h, width: 1366, height: 800);
    await tapReviewLink(tester);
    expect(find.text('A quiet week'), findsOneWidget);
    // Two columns would give the left one a scroll view of its own.
    expect(find.byType(SingleChildScrollView), findsNothing);
    // Not pinned: the button follows the words, far from the foot.
    final button = tester.getRect(
      find.widgetWithText(AppButton, 'Plan this week'),
    );
    final said = tester.getRect(find.textContaining('Nothing was planned'));
    expect(button.top - said.bottom, lessThan(100));
    expect(button.bottom, lessThan(400));
  }, variant: _both);

  testWidgets('iOS: a row focused by keyboard shows a border', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await _insights(tester, _full);
    Finder bordered() => find.ancestor(
      of: find.text('Week of Mon 12 Oct'),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.position == DecorationPosition.foreground &&
            (w.decoration as BoxDecoration).border != null,
      ),
    );
    expect(bordered(), findsNothing);
    Focus.of(tester.element(find.text('Week of Mon 12 Oct'))).requestFocus();
    await tester.pumpAndSettle();
    expect(bordered(), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  group('behind, at every size', () {
    setUpAll(() async {
      await loadAppFonts();
      await loadIosStandInFont();
    });

    for (final (width, height) in [
      (320.0, 568.0),
      (320.0, 640.0),
      (390.0, 844.0),
      (852.0, 393.0),
      (700.0, 900.0),
      (1024.0, 768.0),
      (1366.0, 1024.0),
    ]) {
      for (final scale in [1.0, 2.0, 3.0]) {
        testWidgets('${width}x$height at $scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await _insights(
            tester,
            (h) async {
              await seedBehind(h);
              // Long ago: a suggestion, and the week stays unstudied.
              await finishedTasks(h, 3, date: '2026-09-02');
            },
            width: width,
            height: height,
          );

          /// Every control of the page [on] can be scrolled to and pressed.
          Future<void> reachable(Type on, List<String> labels) async {
            for (final label in labels) {
              // Built rows count, on this page only.
              final words = find.descendant(
                of: find.byType(on),
                matching: find.text(nb(label), skipOffstage: false),
                skipOffstage: false,
              );
              if (words.evaluate().isEmpty) {
                await tester.scrollUntilVisible(
                  find.text(nb(label)),
                  200,
                  scrollable: find.byType(Scrollable).last,
                );
              }
              await tester.ensureVisible(words.first);
              await tester.pumpAndSettle();
              expect(
                find.text(nb(label)).hitTestable(),
                findsWidgets,
                reason: label,
              );
            }
          }

          await reachable(InsightsScreen, [
            'Use 2 h 45 m',
            'Not now',
            'Add study time',
            'Open Plan',
            // Replaced by plain rows where the day labels do not fit.
            if (find
                .text('Daily values', skipOffstage: false)
                .evaluate()
                .isNotEmpty)
              'Daily values',
            'Overdue',
            'Week of Mon 12 Oct',
          ]);
          Future<void> through() async {
            final last = find.byType(Scrollable).last;
            for (var i = 0; i < 30; i++) {
              await tester.drag(last, const Offset(0, -250));
              await tester.pump();
              expect(tester.takeException(), isNull);
            }
          }

          await tester.ensureVisible(
            find.text('Weekly review', skipOffstage: false),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Weekly review'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          // Below the fold it is not built yet: scroll to it.
          await tester.scrollUntilVisible(
            find.text('Coming up'),
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await through();
          await reachable(WeeklyReviewScreen, ['Plan this week']);
          // Back to the top, for the rows.
          await tester.drag(
            find.byType(Scrollable).last,
            const Offset(0, 9000),
          );
          await tester.pumpAndSettle();
          await reachable(WeeklyReviewScreen, ['Essay', 'Lab report']);
          await systemBack(tester);
          await tester.pumpAndSettle();
          await through();
        }, variant: _both);
      }
    }
  });
}
