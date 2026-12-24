import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_format.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/planner/domain/plan_days.dart';
import 'package:semester_os/features/planner/presentation/plan_agenda.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/fake_zones.dart';
import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

const _tue = '2026-10-13';
const _over = '4 h 1 m of study, over your 4 h limit';

/// Tuesday's study: [minutes] from 10:00, pinned, one task.
Future<PlanHarness> _day(WidgetTester tester, int minutes) async {
  final h = PlanHarness(now: '2026-10-12 01:00');
  await tester.runAsync(() async {
    await h.addDailyWindow(10 * 60, 22 * 60);
    final t = await h.addTask('Essay', estimate: 600, date: '2026-10-16');
    if (minutes > 0) {
      await h.addSession(t.id, _tue, 10, 0, minutes: minutes, pinned: true);
    } else {
      // Some session elsewhere, or there is no strip to read.
      await h.addSession(t.id, '2026-10-15', 10, 0);
    }
  });
  return h;
}

Future<void> _pickTuesday(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel(RegExp('^Tue 13 Oct')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  group('minutes on a day', () {
    Future<int> load(
      PlanHarness h,
      String date, {
      String now = '2026-10-12 09:00',
    }) async {
      final (d, t) = (now.split(' ')[0], now.split(' ')[1].split(':'));
      return dayLoadMinutes(
        await h.sessions.listAll(),
        CivilDate.parse(date),
        h.zone,
        nowUtcMs: h.ms(d, int.parse(t[0]), int.parse(t[1])),
      );
    }

    Future<(PlanHarness, String)> harness([ZoneConverter? zone]) async {
      final h = PlanHarness(zone: zone);
      final t = await h.addTask('Essay', date: '2026-12-01');
      return (h, t.id);
    }

    test('zero, under, exactly at and over the limit', () async {
      expect(isOverDailyLimit(0, 240), isFalse);
      expect(isOverDailyLimit(239, 240), isFalse);
      expect(isOverDailyLimit(240, 240), isFalse);
      expect(isOverDailyLimit(241, 240), isTrue);
    });

    test('across midnight it is split between the two days', () async {
      final (h, t) = await harness();
      await h.addSession(t, '2026-10-13', 22, 0, minutes: 300);
      expect(await load(h, '2026-10-13'), 120);
      expect(await load(h, '2026-10-14'), 180);
    });

    for (final (name, date, from, minutes, expected) in [
      // New York: 2027-03-14 has 23 hours, 2026-11-01 has 25.
      ('spring forward', '2027-03-14', '2027-03-13', 240, 210),
      ('fall back', '2026-11-01', '2026-10-31', 360, 330),
    ]) {
      test('$name keeps real minutes', () async {
        final (h, t) = await harness(newYork());
        await h.addSession(t, from, 23, 30, minutes: minutes);
        expect(await load(h, date, now: '2026-10-01 09:00'), expected);
        expect(await load(h, from, now: '2026-10-01 09:00'), 30);
      });
    }

    test(
      'completed counts its studied time, skipped and missed nothing, "Study '
      'now" counts',
      () async {
        final (h, t) = await harness();
        await h.addSession(
          t,
          '2026-10-13',
          8,
          0,
          status: SessionStatus.completed,
          startedAt: h.instant('2026-10-13', 8),
          endedAt: h.instant('2026-10-13', 8, 25),
          actualMinutes: 25,
        );
        await h.addSession(
          t,
          '2026-10-13',
          9,
          0,
          status: SessionStatus.skipped,
        );
        await h.addSession(t, '2026-10-13', 10, 0); // missed by 12:00
        await h.addSession(t, '2026-10-13', 14, 0, adHoc: true, pinned: true);
        await h.addSession(t, '2026-10-13', 16, 0);
        expect(await load(h, '2026-10-13', now: '2026-10-13 12:00'), 25 + 120);
      },
    );

    for (final status in [SessionStatus.active, SessionStatus.paused]) {
      test(
        'begun on an earlier day (${status.name}): nothing on today',
        () async {
          final (h, t) = await harness();
          await h.addSession(
            t,
            '2026-10-10',
            10,
            0,
            status: status,
            startedAt: h.instant('2026-10-10', 10),
            segmentStartedAt: status == SessionStatus.active
                ? h.instant('2026-10-10', 10)
                : null,
            accumulatedSeconds: status == SessionStatus.paused ? 600 : 0,
          );
          const now = '2026-10-12 09:00';
          // Running for two days: it all stays on the block's day.
          expect(
            await load(h, '2026-10-10', now: now),
            status == SessionStatus.active ? 47 * 60 : 60,
          );
          expect(await load(h, '2026-10-11', now: now), 0);
          expect(await load(h, '2026-10-12', now: now), 0);
        },
      );
    }

    test(
      'a running session counts the longer of planned and studied',
      () async {
        final (h, t) = await harness();
        await h.addSession(
          t,
          '2026-10-13',
          9,
          0,
          status: SessionStatus.active,
          startedAt: h.instant('2026-10-13', 9),
          segmentStartedAt: h.instant('2026-10-13', 9),
        );
        expect(await load(h, '2026-10-13', now: '2026-10-13 09:10'), 60);
        expect(await load(h, '2026-10-13', now: '2026-10-13 10:30'), 90);
      },
    );

    for (final (name, endDay, endHour) in [
      ('over two nights', '2026-10-15', 9),
      ('within the day', '2026-10-13', 23),
    ]) {
      test(
        'a completed session paused $name counts what was studied',
        () async {
          final (h, t) = await harness();
          await h.addSession(
            t,
            '2026-10-13',
            18,
            0,
            status: SessionStatus.completed,
            startedAt: h.instant('2026-10-13', 18),
            endedAt: h.instant(endDay, endHour),
            actualMinutes: 50,
          );
          const now = '2026-10-16 09:00';
          expect(await load(h, '2026-10-13', now: now), 50);
          expect(await load(h, '2026-10-14', now: now), 0);
          expect(await load(h, '2026-10-15', now: now), 0);
        },
      );
    }

    for (final (name, hour, planned, studied, first, second) in [
      // The block stays on one day: everything studied does too.
      ('a block ending before midnight', 23, 30, 120, 120, 0),
      ('1440 minutes on a 30 minute block', 18, 30, 1440, 1440, 0),
      ('a block ending at midnight', 23, 60, 90, 90, 0),
      // The block crosses: the next day gets what is left.
      ('a block across midnight', 23, 120, 300, 60, 240),
      ('less studied than the block', 23, 120, 90, 60, 30),
      ('stopped before midnight', 23, 120, 10, 10, 0),
    ]) {
      test('$name, $studied studied', () async {
        final (h, t) = await harness();
        await h.addSession(
          t,
          '2026-10-13',
          hour,
          0,
          minutes: planned,
          status: SessionStatus.completed,
          startedAt: h.instant('2026-10-13', hour),
          endedAt: h.instant('2026-10-15', 9),
          actualMinutes: studied,
        );
        const now = '2026-10-16 09:00';
        expect(await load(h, '2026-10-13', now: now), first);
        expect(await load(h, '2026-10-14', now: now), second);
        expect(await load(h, '2026-10-15', now: now), 0);
      });
    }

    /// Over days from Tue 13 on, with one pinned block.
    Future<List<String>> over(String date, int hour, int minutes) async {
      final (h, t) = await harness();
      await h.addSession(t, date, hour, 0, minutes: minutes, pinned: true);
      return [
        for (final d in overLimitDays(
          await h.sessions.listAll(),
          CivilDate.parse('2026-10-13'),
          h.zone,
          nowUtcMs: h.ms('2026-10-12', 1),
          dailyLimitMinutes: 240,
        ))
          '$d',
      ];
    }

    test('a block from the first day puts the next one over', () async {
      expect(await over('2026-10-13', 23, 360), ['2026-10-14']);
    });

    test('a block from the day before puts the first one over', () async {
      expect(await over('2026-10-12', 23, 360), ['2026-10-13']);
    });

    test('a day before the first one is left out, over or not', () async {
      // 360 minutes on Mon 12, 240 (exactly the limit) on Tue 13.
      expect(await over('2026-10-12', 18, 600), isEmpty);
    });

    test(
      'a parked session loads the day it began, not the planned one',
      () async {
        final (h, t) = await harness();
        await h.addSession(
          t,
          '2026-10-14',
          16,
          0,
          startedAt: h.instant('2026-10-13', 10),
          accumulatedSeconds: 600,
        );
        expect(await load(h, '2026-10-13', now: '2026-10-13 12:00'), 60);
        expect(await load(h, '2026-10-14', now: '2026-10-13 12:00'), 0);
      },
    );

    test('agrees with the scheduler\'s overloaded-day warning', () async {
      for (final minutes in [240, 241, 300]) {
        final (h, t) = await harness();
        await h.addDailyWindow(10 * 60, 22 * 60);
        await h.addSession(t, '2026-10-14', 10, 0, minutes: 200, pinned: true);
        await h.addSession(
          t,
          '2026-10-14',
          15,
          0,
          minutes: minutes - 200,
          pinned: true,
        );
        final proposal = await h.service.generate();
        final over = proposal.result.warnings
            .whereType<sched.OverloadedDay>()
            .where((w) => w.date == sched.CivilDate(2026, 10, 14))
            .map((w) => w.minutesOver);
        final app = await load(h, '2026-10-14');
        expect(app, minutes);
        expect(over, isOverDailyLimit(app, 240) ? [app - 240] : isEmpty);
      }
    });
  });

  group('said in words', () {
    for (final (minutes, said, over) in [
      (0, null, false),
      (239, '3 h 59 m of study', false),
      (240, '4 h of study', false),
      (241, _over, true),
    ]) {
      testWidgets('day strip at $minutes minutes', (tester) async {
        final h = await _day(tester, minutes);
        await pumpPlan(tester, h);
        final handle = tester.ensureSemantics();
        expect(
          find.bySemanticsLabel(
            said == null
                ? 'Tue 13 Oct, nothing planned'
                : 'Tue 13 Oct, 1 session, ${spokenDurations(said)}',
          ),
          findsOneWidget,
        );
        await _pickTuesday(tester);
        if (said != null) expect(find.text(said), findsOneWidget);
        expect(
          find.textContaining('over your'),
          over ? findsOneWidget : findsNothing,
        );
        handle.dispose();
      }, variant: bothPlatforms);
    }

    for (final width in [700.0, 1024.0]) {
      for (final (minutes, over) in [(240, false), (241, true)]) {
        testWidgets('grid header at $width, $minutes minutes', (tester) async {
          final h = await _day(tester, minutes);
          await pumpPlan(tester, h, width: width, height: 1800);
          final handle = tester.ensureSemantics();
          expect(
            find.text(over ? '4 h 1 m' : '4 h'),
            findsOneWidget,
            reason: 'planned time under the date',
          );
          expect(
            find.text(PlanCopy.overLimitShort),
            over ? findsOneWidget : findsNothing,
          );
          expect(
            find.bySemanticsLabel(
              spokenDurations(
                over ? 'Tue 13 Oct, $_over' : 'Tue 13 Oct, 4 h of study',
              ),
            ),
            findsOneWidget,
          );
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }

    testWidgets('large text: the agenda says it only when over', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPlan(tester, await _day(tester, 241), height: 2000);
      expect(find.text(_over), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('large text: nothing beside the heading at the limit', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPlan(tester, await _day(tester, 240), height: 2000);
      expect(find.textContaining('planned,'), findsNothing);
      expect(find.text('4 h of study'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('a day holding only the end of a session says so', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await tester.runAsync(() async {
        final t = await h.addTask('Essay', date: '2026-10-16');
        await h.addSession(t.id, _tue, 23, 0, minutes: 120, pinned: true);
      });
      await pumpPlan(tester, h);
      await tester.tap(find.bySemanticsLabel('Wed 14 Oct, 1 hour of study'));
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.carriedOver), findsOneWidget);
      expect(find.text(PlanCopy.nothingPlannedDay), findsNothing);
    }, variant: bothPlatforms);

    for (final status in [SessionStatus.active, SessionStatus.paused]) {
      for (final width in [390.0, 700.0, 1024.0]) {
        testWidgets('$width: nothing on today for a ${status.name} session '
            'begun on Saturday', (tester) async {
          final h = PlanHarness(now: '2026-10-12 01:00');
          await tester.runAsync(() async {
            final t = await h.addTask('Essay', date: '2026-10-16');
            await h.addSession(
              t.id,
              '2026-10-10',
              10,
              0,
              status: status,
              startedAt: h.instant('2026-10-10', 10),
              segmentStartedAt: status == SessionStatus.active
                  // Resumed ten minutes ago: no long-session question.
                  ? h.instant('2026-10-12', 8, 50)
                  : null,
              accumulatedSeconds: 600,
            );
          });
          await pumpPlan(tester, h, width: width, height: 1800);
          final handle = tester.ensureSemantics();
          expect(find.text(PlanCopy.carriedOver), findsNothing);
          expect(find.textContaining('planned,'), findsNothing);
          expect(
            find.bySemanticsLabel(RegExp(r'^(Today, )?Mon 12 Oct.*h of study')),
            findsNothing,
          );
          if (width < 600) {
            expect(find.textContaining('1 h of study'), findsNothing);
            expect(find.text(PlanCopy.nothingPlannedDay), findsOneWidget);
          }
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }

    testWidgets('a session finished two days later says nothing about the day '
        'between', (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await tester.runAsync(() async {
        final t = await h.addTask('Essay', date: '2026-10-16');
        await h.addSession(
          t.id,
          _tue,
          18,
          0,
          status: SessionStatus.completed,
          startedAt: h.instant(_tue, 18),
          endedAt: h.instant('2026-10-15', 9),
          actualMinutes: 50,
        );
      });
      await pumpPlan(tester, h);
      await tester.tap(find.bySemanticsLabel('Wed 14 Oct, nothing planned'));
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.nothingPlannedDay), findsOneWidget);
      expect(find.textContaining('over your'), findsNothing);
    }, variant: bothPlatforms);

    /// Monday 16:00; 300 minutes done today unless [done] is false.
    Future<PlanHarness> monday(
      WidgetTester tester, {
      required bool done,
      bool upcoming = true,
    }) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = PlanHarness(now: '2026-10-12 08:00');
      await tester.runAsync(() async {
        final t = await h.addTask('Essay', date: '2026-10-16');
        if (done) {
          await h.addSession(
            t.id,
            '2026-10-12',
            9,
            0,
            minutes: 300,
            status: SessionStatus.completed,
            startedAt: h.instant('2026-10-12', 9),
            endedAt: h.instant('2026-10-12', 14),
            actualMinutes: 300,
          );
        }
        if (upcoming) await h.addSession(t.id, _tue, 16, 0);
      });
      return h;
    }

    for (final upcoming in [true, false]) {
      testWidgets('large text: today over the limit is said with nothing left '
          'today${upcoming ? '' : ' or later'}', (tester) async {
        final h = await monday(tester, done: true, upcoming: upcoming);
        await pumpPlan(tester, h, height: 2400);
        expect(find.text('Today, Mon 12 Oct'), findsOneWidget);
        expect(find.text('5 h of study, over your 4 h limit'), findsOneWidget);
        expect(find.text(PlanCopy.sessionsHeader), findsOneWidget);
        expect(find.text(PlanCopy.carriedOver), findsNothing);
      }, variant: bothPlatforms);
    }

    testWidgets('large text: today under the limit with nothing left is not '
        'listed', (tester) async {
      final h = await monday(tester, done: false);
      await pumpPlan(tester, h, height: 2400);
      expect(find.text('Today, Mon 12 Oct'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('large text: a day holding only the end of a session is said '
        'when over', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = PlanHarness(now: '2026-10-12 01:00');
      await tester.runAsync(() async {
        final t = await h.addTask('Essay', date: '2026-10-20');
        await h.addSession(t.id, _tue, 20, 0, minutes: 600, pinned: true);
      });
      await pumpPlan(tester, h, height: 2400);
      expect(find.text('Wed 14 Oct'), findsOneWidget);
      expect(find.text('6 h of study, over your 4 h limit'), findsOneWidget);
      // Listed under both days, and under the second it says where from.
      expect(find.byType(PlanSessionRow), findsNWidgets(2));
      expect(find.textContaining('Tue 13 Oct, 20:00'), findsOneWidget);
      expect(find.text(PlanCopy.upcomingHeader), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('large text: an over day lists everything in its load, in time '
        'order; other days stay upcoming only', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = PlanHarness(now: '2026-10-12 08:00');
      await tester.runAsync(() async {
        final t = await h.addTask('Essay', date: '2026-10-16');
        Future<void> done(String date) => h.addSession(
          t.id,
          date,
          9,
          0,
          minutes: 300,
          status: SessionStatus.completed,
          startedAt: h.instant(date, 9),
          endedAt: h.instant(date, 14),
          actualMinutes: 300,
        );
        await h.addSession(t.id, '2026-10-12', 17, 0);
        await done('2026-10-12');
        // Skipped and missed (ended 15:00, now 16:00) make up no load.
        await h.addSession(
          t.id,
          '2026-10-12',
          8,
          0,
          status: SessionStatus.skipped,
        );
        await h.addSession(t.id, '2026-10-12', 14, 0);
        await h.addSession(t.id, _tue, 16, 0);
      });
      await pumpPlan(tester, h, height: 3000);
      expect(find.text('6 h of study, over your 4 h limit'), findsOneWidget);
      expect(find.text(PlanCopy.sessionsHeader), findsOneWidget);
      expect(find.text(PlanCopy.upcomingHeader), findsNothing);
      int hour(DateTime at) =>
          h.zone.fromInstant(at.millisecondsSinceEpoch).minuteOfDay ~/ 60;
      final rows = [
        for (final r in tester.widgetList<PlanSessionRow>(
          find.byType(PlanSessionRow),
        ))
          '${hour(r.session.plannedStart)} ${r.session.status.name}',
      ];
      expect(rows, ['9 completed', '17 planned', '16 planned']);
    }, variant: bothPlatforms);

    for (final dark in [false, true]) {
      for (final width in [360.0, 700.0, 1024.0]) {
        testWidgets('guidelines over the limit, $width '
            '${dark ? 'dark' : 'light'}', (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          await pumpPlan(
            tester,
            await _day(tester, 300),
            width: width,
            height: 1800,
          );
          if (width < 600) await _pickTuesday(tester);
          final handle = tester.ensureSemantics();
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        }, variant: bothPlatforms);
      }
    }
  });
}
