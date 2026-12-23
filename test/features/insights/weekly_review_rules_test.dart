import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/insights/application/insights_providers.dart';
import 'package:semester_os/features/insights/domain/insights_figures.dart';
import 'package:semester_os/features/insights/presentation/insights_copy.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';

import '../../support/insights_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/review_ui.dart';

Future<List<String>> _marks(AppDatabase db) async => [
  for (final r
      in await db
          .customSelect(
            'SELECT subject_id FROM attention_reasons '
            "WHERE kind = '$reviewHiddenKind'",
          )
          .get())
    r.read<String>('subject_id'),
];

ProviderContainer _app(PlanHarness h) {
  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(h.db),
      clockProvider.overrideWithValue(h.clock),
      zoneConverterProvider.overrideWithValue(h.zone),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Future<WeeklyReview?> _card(ProviderContainer c) async {
  c.listen(todayReviewProvider, (_, _) {});
  await pumpEventQueue(times: 100);
  return c.read(todayReviewProvider);
}

final _day = CivilDate(2026, 10, 13);

void main() {
  group('wording under the "Last 7 days" heading', () {
    for (final (planned, studied, headed, full) in [
      (
        60,
        45,
        '45 m studied of 1 h planned.',
        'You studied 45 m of 1 h planned in the last 7 days.',
      ),
      (
        60,
        60,
        '1 h studied of 1 h planned.',
        'You studied 1 h of 1 h planned in the last 7 days.',
      ),
      (
        60,
        90,
        '1 h 30 m studied. 1 h was planned.',
        'You studied 1 h 30 m in the last 7 days. 1 h was planned.',
      ),
      (
        60,
        0,
        'Nothing was studied. 1 h was planned.',
        'Nothing was studied in the last 7 days. 1 h was planned.',
      ),
      (
        0,
        45,
        '45 m studied. Nothing was planned.',
        'You studied 45 m in the last 7 days. Nothing was planned.',
      ),
      (
        0,
        0,
        'Nothing was planned or studied.',
        'Nothing was planned or studied in the last 7 days.',
      ),
    ]) {
      test('planned $planned, studied $studied', () {
        final week = LastSevenDays([
          DayMinutes(_day, planned: planned, studied: studied),
        ]);
        expect(InsightsCopy.lastSevenSummary(week, headed: true), nb(headed));
        expect(InsightsCopy.lastSevenSummary(week), nb(full));
      });
    }
  });

  group('the mark', () {
    test('replaces itself, is no reason, and outlives clearing and '
        'answering the plan reasons', () async {
      final h = PlanHarness();
      final version = await dataVersionOf(h.db);
      await recordAttention(h.db, [
        const AttentionReason(AttentionKind.availabilityChanged),
      ]);
      await hideReviewCard(h.db, _day.addDays(-7));
      await hideReviewCard(h.db, _day);
      expect(await _marks(h.db), ['2026-10-13']);
      expect(await readAttention(h.db), [
        const AttentionReason(AttentionKind.availabilityChanged),
      ]);
      expect(await dataVersionOf(h.db), version);

      await markAnswered(h.db, h.now.millisecondsSinceEpoch);
      expect(await _marks(h.db), ['2026-10-13']);
      expect(await readAttention(h.db), isEmpty);
      await clearAttention(h.db);
      expect(await _marks(h.db), ['2026-10-13']);
      expect(await readAnswered(h.db, h.now.millisecondsSinceEpoch), isNull);
    });

    test('a failed write is coded and leaves the earlier mark', () async {
      final h = PlanHarness();
      await hideReviewCard(h.db, _day.addDays(-7));
      await h.db.customStatement(
        'CREATE TRIGGER boom BEFORE INSERT ON attention_reasons '
        "BEGIN SELECT RAISE(ABORT, 'no'); END",
      );
      final before = await fullDump(h.db);
      await expectLater(
        hideReviewCard(h.db, _day),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await fullDump(h.db), before);
    });
  });

  group('Accept', () {
    Future<PlanHarness> planned() async {
      final h = PlanHarness();
      await h.addDailyWindow(18 * 60, 20 * 60);
      await h.addTask('Essay', date: '2026-10-30');
      return h;
    }

    test('of a week plan puts the card away for the local day, today..today+6, '
        'and leaves later sessions alone', () async {
      // 23:59 in Manila on Monday, accepted on Tuesday.
      final h = await planned();
      h.setLocalNow('2026-10-12', 23, 59);
      final task = (await h.plans.snapshot()).tasks.single;
      final later = await h.addSession(task.id, '2026-10-20', 18, 0);
      final proposal = await h.service.generate(
        horizonStart: CivilDate(2026, 10, 12),
        horizonEnd: CivilDate(2026, 10, 18),
      );
      expect(proposal.weekPlan, isTrue);
      h.setLocalNow('2026-10-13', 0, 1);
      await h.service.accept(proposal);
      expect(await _marks(h.db), ['2026-10-13']);
      expect((await h.sessions.listAll()).map((s) => s.id), contains(later.id));
    });

    test('of an ordinary plan neither sets nor removes it', () async {
      final h = await planned();
      var proposal = await h.service.generate();
      expect(proposal.weekPlan, isFalse);
      await h.service.accept(proposal);
      expect(await _marks(h.db), isEmpty);

      await hideReviewCard(h.db, _day);
      proposal = await h.service.generate();
      await h.service.accept(proposal);
      expect(await _marks(h.db), ['2026-10-13']);
    });

    test(
      '"Close" on a week plan with nothing to write is not an accept',
      () async {
        final h = PlanHarness();
        final proposal = await h.service.generate(
          horizonStart: _day,
          horizonEnd: _day.addDays(6),
        );
        expect(proposal.sessions, isEmpty);
        await h.service.accept(proposal);
        expect(await _marks(h.db), isEmpty);
      },
    );

    test('rolls back whole when the mark cannot be written', () async {
      final h = await planned();
      final proposal = await h.service.generate(
        horizonStart: _day,
        horizonEnd: _day.addDays(6),
      );
      await h.db.customStatement(
        'CREATE TRIGGER boom BEFORE INSERT ON attention_reasons '
        "WHEN new.kind = '$reviewHiddenKind' "
        "BEGIN SELECT RAISE(ABORT, 'no'); END",
      );
      final before = await fullDump(h.db);
      await expectLater(
        h.service.accept(proposal),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await fullDump(h.db), before);
    });
  });

  group('the card', () {
    test('shows on the week start day only, whichever day that is', () async {
      final h = PlanHarness();
      await seedBasic(h);
      for (var day = 1; day <= 7; day++) {
        await setWeekStart(h, day);
        expect(
          await _card(_app(h)) != null,
          day == tuesday,
          reason: 'week starts on $day, today is Tuesday',
        );
      }
    });

    test(
      'a new install has none; one task or one finished task is enough',
      () async {
        final h = PlanHarness();
        await setWeekStart(h, tuesday);
        expect(await _card(_app(h)), isNull);
        final task = await h.addTask('Essay');
        expect(await _card(_app(h)), isNotNull);
        await h.tasks.complete(task.id);
        expect(await _card(_app(h)), isNotNull);
      },
    );

    for (final (mark, hidden) in [
      ('2026-10-13', true),
      ('2026-10-06', false),
      ('2026-10-12', false),
      ('2027-01-05', false),
      ('not a date', false),
      ('2026-10-13T00:00', false),
      ('', false),
    ]) {
      test('mark "$mark" ${hidden ? 'hides' : 'does not hide'} it', () async {
        final h = PlanHarness();
        await seedReview(h);
        await h.db.customStatement(
          "INSERT INTO attention_reasons VALUES ('$reviewHiddenKind', '$mark')",
        );
        expect(await _card(_app(h)) == null, hidden);
      });
    }

    test('hidden after a restart, back the next week start day', () async {
      final dir = Directory.systemTemp.createTempSync('review');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/app.sqlite');
      final h = PlanHarness(database: AppDatabase.file(file));
      await seedReview(h);
      await hideReviewCard(h.db, _day);
      await h.db.close();

      final again = PlanHarness(database: AppDatabase.file(file));
      final c = _app(again);
      c.listen(todayReviewProvider, (_, _) {});
      // A file database answers from another isolate.
      while (!c.read(reviewHiddenProvider).hasValue ||
          !c.read(weeklyReviewProvider).hasValue) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(c.read(reviewHiddenProvider).value, '2026-10-13');
      expect(c.read(todayReviewProvider), isNull);

      again.setLocalNow('2026-10-20', 0, 0);
      c.invalidate(figuresTickProvider);
      c.read(figuresTickProvider.notifier).bump();
      await pumpEventQueue();
      expect(c.read(todayReviewProvider), isNotNull);
    });
  });
}
