import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/dev/seed_semester.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/recompute_service.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/insights/application/insights_providers.dart';
import 'package:semester_os/features/insights/domain/insights_figures.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/application/proposal_review.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/presentation/plan_actions.dart';
import 'package:semester_os/features/tasks/application/task_providers.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../support/plan_harness.dart';

ProviderContainer container(PlanHarness h, {SchedulerRunner? runner}) {
  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(h.db),
      clockProvider.overrideWithValue(h.clock),
      zoneConverterProvider.overrideWithValue(h.zone),
      if (runner != null) schedulerRunnerProvider.overrideWithValue(runner),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

/// Keeps [provider] alive and returns its value once the database has answered.
Future<T> settled<T>(
  ProviderContainer c,
  ProviderListenable<T> provider,
) async {
  final sub = c.listen(provider, (_, _) {});
  addTearDown(sub.close);
  await pumpEventQueue(times: 100);
  return sub.read();
}

Future<InsightsFigures> figures(ProviderContainer c) async =>
    (await settled(c, insightsProvider)).requireValue;

void main() {
  group('the seeded semester, literal figures', () {
    // Seed "now": Monday 12 October 2026, 09:00 Manila.
    Future<PlanHarness> seeded() async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await SeedSemester.load(h.db);
      return h;
    }

    test('insights', () async {
      final f = await figures(container(await seeded()));
      expect(f.hasStudied, isTrue);
      expect(f.lastSevenDays.plannedMinutes, 100);
      expect(f.lastSevenDays.studiedMinutes, 45);
      expect(
        [
          for (final w in f.workload)
            (w.subject?.name, w.scheduledMinutes, w.unplannedMinutes),
        ],
        [
          ('Software Engineering', 0, 480),
          ('Calculus II', 180, 180),
          ('Intro to Psychology', 0, 270),
          ('Academic Writing', 0, 180),
          (null, 0, 15),
        ],
      );
      expect(
        [for (final w in f.deadlines.weeks) (w.firstDay.toIso(), w.count)],
        [
          ('2026-10-12', 4),
          ('2026-10-19', 2),
          ('2026-10-26', 2),
          ('2026-11-16', 1),
        ],
      );
      expect(f.deadlines.overdue, isEmpty);
      expect(
        [
          for (final e in f.estimates)
            (e.type.name, e.count, e.estimatedMinutes, e.trackedMinutes),
        ],
        [('assignment', 1, 120, 105), ('reading', 1, 60, 50)],
      );
      expect(f.unscheduledMinutes, 1125);
      expect(f.unscheduled, hasLength(9));
    });

    test('weekly review', () async {
      final c = container(await seeded());
      final w = (await settled(c, weeklyReviewProvider)).requireValue;
      expect(w.lastSevenDays.plannedMinutes, 100);
      expect(w.lastSevenDays.studiedMinutes, 45);
      expect(w.comingUp.map((t) => t.title), [
        'Renew library card',
        'Problem set 5',
        'Read chapters 5 and 6',
        'Memory quiz',
      ]);
      expect(w.overdue, isEmpty);
      expect(w.isWeekStart, isTrue);
    });
  });

  test('a tick reads the clock again, for the review too', () async {
    final h = PlanHarness(now: '2026-10-13 07:00');
    await h.addTask('a', date: '2026-10-13');
    final c = container(h);
    expect((await settled(c, weeklyReviewProvider)).requireValue.overdue, []);
    expect((await figures(c)).deadlines.overdue, isEmpty);
    h.advance(const Duration(days: 1));
    c.read(figuresTickProvider.notifier).bump();
    await pumpEventQueue(times: 100);
    expect(c.read(weeklyReviewProvider).requireValue.overdue, hasLength(1));
    expect((await figures(c)).deadlines.overdue, hasLength(1));
  });

  test('loading first, then data; an empty database is all zeros', () async {
    final c = container(PlanHarness());
    final sub = c.listen(insightsProvider, (_, _) {});
    addTearDown(sub.close);
    expect(sub.read().isLoading, isTrue);
    final f = await figures(c);
    expect(f.hasStudied, isFalse);
    expect(f.workload, isEmpty);
    expect(f.unscheduledMinutes, 0);
  });

  test('a database that fails is an error, not empty figures', () async {
    final h = PlanHarness();
    await h.db.customStatement('DROP TABLE study_sessions');
    final c = container(h);
    expect((await settled(c, insightsProvider)).hasError, isTrue);
  });

  test('deleted rows leave the figures and come back with Undo', () async {
    final h = PlanHarness();
    final subject = await h.db.transaction(() async {
      await SeedSemester.load(h.db);
      return SeedSemester.software;
    });
    final c = container(h);
    expect((await figures(c)).unscheduledMinutes, 1125);

    final undo = await h.tasks.delete(SeedSemester.teamProject);
    await pumpEventQueue(times: 100);
    expect((await figures(c)).unscheduledMinutes, 765);
    await undo.undo();
    await pumpEventQueue(times: 100);
    expect((await figures(c)).unscheduledMinutes, 1125);

    // A deleted subject that keeps its tasks: they count under no subject.
    await h.subjects.delete(subject);
    await pumpEventQueue(times: 100);
    final none = (await figures(c)).workload.first;
    expect((none.subject, none.totalMinutes), (null, 495));
  });

  test('a recompute after midnight and a zone change moves the days', () async {
    final h = PlanHarness(now: '2026-10-13 07:00');
    final task = await h.addTask('a', date: '2026-10-13');
    final c = container(h);
    expect((await figures(c)).deadlines.overdue, isEmpty);
    expect(
      (await figures(c)).lastSevenDays.days.last.date.toIso(),
      '2026-10-13',
    );

    h.advance(const Duration(days: 1));
    c.read(recomputeServiceProvider).check(resumed: true);
    await pumpEventQueue(times: 100);
    final after = await figures(c);
    expect(after.lastSevenDays.days.last.date.toIso(), '2026-10-14');
    expect(after.deadlines.overdue.map((t) => t.id), [task.id]);
  });

  test(
    'a zone change and a recompute move studied time to the new day',
    () async {
      var offset = const Duration(hours: 8);
      final h = PlanHarness(
        now: '2026-10-13 07:00',
        zone: OffsetZoneConverter((_) => offset),
      );
      final task = await h.addTask('a');
      // 06:00 on 13 Oct in Manila, 12:00 on 12 Oct in New York.
      await h.addSession(
        task.id,
        '2026-10-13',
        6,
        0,
        status: SessionStatus.completed,
        actualMinutes: 30,
      );
      final c = container(h);
      String studiedOn(InsightsFigures f) =>
          f.lastSevenDays.days.singleWhere((d) => d.studied > 0).date.toIso();
      expect(studiedOn(await figures(c)), '2026-10-13');

      offset = const Duration(hours: -4);
      c.read(recomputeServiceProvider).check(resumed: true);
      await pumpEventQueue(times: 100);
      expect(studiedOn(await figures(c)), '2026-10-12');
    },
  );

  group('capacity (work beyond available time)', () {
    test('the engine figure, with nothing stored or raised', () async {
      final h = PlanHarness(now: '2026-10-13 07:00');
      await h.addDailyWindow(18 * 60, 20 * 60);
      await h.addTask('a', date: '2026-10-14', estimate: 600);
      await h.db.customStatement('DELETE FROM attention_reasons');
      final before = await fullDump(h.db);
      final c = container(h);
      // Today and tomorrow, two hours each.
      // The real runner: a short-lived isolate, so await it.
      addTearDown(c.listen(capacityProvider, (_, _) {}).close);
      final report = (await c.read(capacityProvider.future))!;
      expect(report.availableMinutes, 240);
      expect(report.requiredMinutes, 600);
      expect(report.shortfallMinutes, 360);
      expect(await fullDump(h.db), before);
      expect(await readAttention(h.db), isEmpty);
      expect(c.read(planAttentionProvider).needsAttention, isFalse);
    });

    test('runs again only when an input changes', () async {
      var runs = 0;
      Future<sched.ScheduleResult> counting(sched.SchedulerInput input) async {
        runs++;
        return sched.plan(input);
      }

      final h = PlanHarness();
      final c = container(h, runner: counting);
      await settled(c, capacityProvider);
      expect(runs, 1);

      await h.db.customUpdate(
        "UPDATE settings SET theme_mode = 'dark'",
        updates: {h.db.settings},
      );
      await pumpEventQueue(times: 100);
      expect(runs, 1);

      await h.addTask('a', estimate: 45);
      await pumpEventQueue(times: 100);
      expect(runs, 2);
      expect(c.read(capacityProvider).requireValue!.requiredMinutes, 45);
    });

    test('an engine failure is unknown, never zero', () async {
      final c = container(
        PlanHarness(),
        runner: (_) => throw StateError('boom'),
      );
      final value = await settled(c, capacityProvider);
      expect(value.hasValue, isTrue);
      expect(value.requireValue, isNull);
    });
  });

  group('Plan this week', () {
    late PlanHarness h;
    late ProviderContainer c;
    late String pinned;
    late String loose;

    setUp(() async {
      // Tuesday 13 Oct; the week is 13..19, day 8 is the 20th.
      h = PlanHarness(now: '2026-10-13 07:00');
      await h.addDailyWindow(18 * 60, 20 * 60);
      final task = await h.addTask('a', date: '2026-10-30', estimate: 300);
      loose = (await h.addSession(task.id, '2026-10-20', 18, 0)).id;
      pinned = (await h.addSession(
        task.id,
        '2026-10-21',
        18,
        0,
        pinned: true,
      )).id;
      c = container(h);
      await settled(c, taskListProvider);
    });

    Future<List<Map<String, Object?>>> rows() async => [
      for (final r in (await fullDump(h.db))['study_sessions']!)
        if (r['id'] == loose || r['id'] == pinned) r,
    ];

    test('plans today..today+6; Accept leaves day 8 row-identical', () async {
      final before = await rows();
      final review = c.read(proposalReviewProvider.notifier);
      await review.generate(thisWeek: true);
      final p = c.read(proposalReviewProvider).proposal!;
      expect(
        (p.horizonStart.toIso(), p.horizonEnd.toIso()),
        ('2026-10-13', '2026-10-19'),
      );
      // 300 minutes less the two hours already planned after the week.
      expect(
        p.sessions.fold(0, (s, x) => s + (x.endUtcMs - x.startUtcMs) ~/ 60000),
        180,
      );
      expect(await review.accept(), isTrue);
      expect(await rows(), before);
      expect(await h.liveSessions(), hasLength(2 + p.sessions.length));
    });

    test(
      'Regenerate keeps the week; a new plan goes back to the default',
      () async {
        final review = c.read(proposalReviewProvider.notifier);
        String end() =>
            c.read(proposalReviewProvider).proposal!.horizonEnd.toIso();
        await review.generate(thisWeek: true);
        await review.generate();
        expect(end(), '2026-10-19');
        await review.generate(thisWeek: false);
        expect(end(), '2026-10-30');
        await review.generate(thisWeek: true);
        review.dismiss();
        await review.generate();
        expect(end(), '2026-10-30');
      },
    );
  });

  testWidgets('open over midnight: figures and missed sessions follow', (
    tester,
  ) async {
    // 15:59:30 UTC is 23:59:30 in Manila.
    final h = PlanHarness(now: '2026-10-13 15:59');
    h.advance(const Duration(seconds: 30));
    final task = await h.addTask('a', date: '2026-10-13');
    final c = container(h, runner: (input) async => sched.plan(input));
    final insights = c.listen(insightsProvider, (_, _) {});
    final weekly = c.listen(weeklyReviewProvider, (_, _) {});
    var reports = 0;
    c.listen(capacityProvider, (_, next) {
      if (next.hasValue && !next.isLoading) reports++;
    });
    c.listen(planAttentionProvider, (_, _) {});
    c.read(lifecycleRecomputeProvider);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(insights.read().requireValue.deadlines.overdue, isEmpty);
    expect(weekly.read().requireValue.isWeekStart, isFalse);
    expect(reports, 1);

    h.advance(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(insights.read().requireValue.deadlines.overdue.map((t) => t.id), [
      task.id,
    ]);
    expect(
      weekly.read().requireValue.lastSevenDays.days.last.date.toIso(),
      '2026-10-14',
    );
    expect(reports, 2);
    c.dispose();
  });

  group('loading and error', () {
    test('weekly, calibration and capacity start loading', () {
      final c = container(PlanHarness());
      for (final p in <ProviderListenable<AsyncValue<Object?>>>[
        weeklyReviewProvider,
        calibrationSuggestionsProvider,
        capacityProvider,
      ]) {
        final sub = c.listen(p, (_, _) {});
        expect(sub.read().isLoading, isTrue);
        addTearDown(sub.close);
      }
    });

    test('a database that fails is an error on each', () async {
      final h = PlanHarness();
      await h.db.customStatement('DROP TABLE study_sessions');
      await h.db.customStatement('DROP TABLE data_version');
      final c = container(h);
      expect((await settled(c, weeklyReviewProvider)).hasError, isTrue);
      expect(
        (await settled(c, calibrationSuggestionsProvider)).hasError,
        isTrue,
      );
      final capacity = c.listen(capacityProvider, (_, _) {});
      // One retry after 200 ms (databaseReadRetry).
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(capacity.read().hasError, isTrue);
    });
  });

  test('a recompute runs the capacity check again', () async {
    var runs = 0;
    final h = PlanHarness();
    final c = container(
      h,
      runner: (input) async {
        runs++;
        return sched.plan(input);
      },
    );
    await settled(c, capacityProvider);
    c.read(recomputeServiceProvider).check(resumed: true);
    await pumpEventQueue(times: 100);
    expect(runs, 2);
  });

  test('an engine failure is logged with its code and type only', () async {
    final c = container(
      PlanHarness(),
      runner: (_) => throw StateError('secret task title'),
    );
    await settled(c, capacityProvider);
    final entry = c.read(errorLogProvider).entries.single;
    expect(entry.type, 'StateError');
    expect(entry.frames, isEmpty);
    expect(entry.format(), isNot(contains('secret')));
  });

  group('the kind of plan asked for', () {
    late PlanHarness h;
    late ProviderContainer c;
    late ProposalReviewController review;
    var runs = 0;

    setUp(() async {
      runs = 0;
      h = PlanHarness(now: '2026-10-13 07:00');
      await h.addDailyWindow(18 * 60, 20 * 60);
      await h.addTask('a', date: '2026-10-30');
      c = container(
        h,
        runner: (input) async {
          runs++;
          return sched.plan(input);
        },
      );
      await settled(c, taskListProvider);
      review = c.read(proposalReviewProvider.notifier);
    });

    String end() => c.read(proposalReviewProvider).proposal!.horizonEnd.toIso();

    test('the other kind while one is building wins', () async {
      final first = review.generate(thisWeek: false);
      await review.generate(thisWeek: true);
      await first;
      expect(end(), '2026-10-19');
      final second = review.generate(thisWeek: true);
      await review.generate(thisWeek: false);
      await second;
      expect(end(), '2026-10-30');
    });

    test('the same kind, or Regenerate, while building does nothing', () async {
      final first = review.generate(thisWeek: true);
      await review.generate(thisWeek: true);
      await review.generate();
      await first;
      expect(runs, 1);
      expect(end(), '2026-10-19');
    });

    test('after a week plan is accepted the next one is the default', () async {
      await review.generate(thisWeek: true);
      expect(await review.accept(), isTrue);
      await review.generate();
      expect(end(), '2026-10-30');
    });

    test('startPlanning asks for the default plan', () async {
      await review.generate(thisWeek: true);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            name: Routes.plan,
            builder: (_, _) => const SizedBox(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await startPlanning(router, c);
      await pumpEventQueue(times: 100);
      expect(end(), '2026-10-30');
    });
  });

  test('a deleted task no longer counts towards calibration', () async {
    final h = PlanHarness();
    final ids = <String>[];
    for (var i = 0; i < 3; i++) {
      final task = await h.addTask('q$i', type: TaskType.quiz, estimate: 80);
      await h.addSession(
        task.id,
        '2026-10-12',
        18,
        0,
        status: SessionStatus.completed,
        actualMinutes: 120,
      );
      await h.tasks.complete(task.id);
      ids.add(task.id);
    }
    final c = container(h);
    expect(
      (await settled(c, calibrationSuggestionsProvider)).requireValue,
      hasLength(1),
    );
    await h.tasks.delete(ids.first);
    await pumpEventQueue(times: 100);
    expect(c.read(calibrationSuggestionsProvider).requireValue, isEmpty);
  });
}
