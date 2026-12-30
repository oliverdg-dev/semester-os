import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/recompute_service.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/dashboard/domain/today_summary.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// A zone the test can change while the app runs: the phone moving to
/// another time zone.
class _MovableZone implements ZoneConverter {
  _MovableZone(this.current);

  ZoneConverter current;

  @override
  int toInstant(CivilDateTime civil) => current.toInstant(civil);

  @override
  CivilDateTime fromInstant(int utcMs) => current.fromInstant(utcMs);

  @override
  Duration offsetAt(int utcMs) => current.offsetAt(utcMs);
}

void main() {
  group('the plan is there: Today says so', () {
    testWidgets('two sessions this evening: "Next" and both listed, never "No '
        'sessions planned yet"', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () async {
        await h.addSession(task, '2026-10-13', 18, 0);
        await h.addSession(task, '2026-10-13', 19, 0);
      });
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('18:00 · 1 h · Biology'), findsOneWidget);
      expect(find.text('No sessions planned yet'), findsNothing);
      expect(find.text("Today's sessions"), findsOneWidget);
      expect(find.text('18:00\u2060–\u206019:00'), findsOneWidget);
      expect(find.text('19:00\u2060–\u206020:00'), findsOneWidget);
      expect(find.text('Planned'), findsNWidgets(2));
    }, variant: bothPlatforms);

    testWidgets('sessions only tomorrow: Next names tomorrow and today lists '
        'nothing', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-14', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('Tomorrow 18:00 · 1 h · Biology'), findsOneWidget);
      expect(find.text('No sessions planned yet'), findsNothing);
      expect(find.text('No sessions today.'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('sessions further out show their date', (tester) async {
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-15', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('Thu 15 Oct 18:00 · 1 h · Biology'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('the clock decides', () {
    testWidgets('the last session ended one minute ago: it slipped by', (
      tester,
    ) async {
      final h = todayHarness(now: '2026-10-13 09:01'); // 17:01 Manila
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-13', 16, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('A session slipped by'), findsOneWidget);
      expect(find.text('Next: Essay'), findsNothing);
      expect(find.text('Missed'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the session ends exactly now: not missed yet; a minute later '
        'it is', (tester) async {
      final h = todayHarness(now: '2026-10-13 09:00'); // 17:00 Manila
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-13', 16, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('A session slipped by'), findsNothing);
      // The screen wakes by itself the moment it becomes missed.
      await elapse(tester, h, const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('A session slipped by'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a session starting this minute leads', (tester) async {
      final h = todayHarness(now: '2026-10-13 10:00'); // 18:00 Manila
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-10-13', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('18:00 · 1 h · Biology'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('midnight passes while Today is open: the new day appears by '
        'itself', (tester) async {
      final h = todayHarness(now: '2026-10-13 15:59'); // 23:59 Manila
      h.advance(const Duration(seconds: 30));
      final task = await seedEssay(tester, h);
      final at = h.instant('2026-10-13', 20);
      await seed(
        tester,
        () => h.addSession(
          task,
          '2026-10-13',
          20,
          0,
          status: SessionStatus.completed,
          startedAt: at,
          endedAt: at.add(const Duration(minutes: 50)),
          actualMinutes: 50,
        ),
      );
      await pumpToday(tester, h, settle: true);
      expect(find.text('Tuesday 13 October'), findsOneWidget);
      expect(find.text('50 m studied today'), findsWidgets);
      expect(find.text("Today's plan is done"), findsOneWidget);

      h.advance(const Duration(seconds: 61)); // 00:00:31
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(find.text('Wednesday 14 October'), findsOneWidget);
      expect(find.text('Tuesday 13 October'), findsNothing);
      expect(find.text("Today's plan is done"), findsNothing);
      expect(find.textContaining('studied today'), findsNothing);
      expect(find.text('No sessions today.'), findsOneWidget);
      expect(find.text('No sessions planned yet'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a time-zone change moves "today": the session of the evening '
        'in New York is today after the phone lands there', (tester) async {
      final zone = _MovableZone(manila());
      var reading = (offset: const Duration(hours: 8), name: 'PST');
      // Tue 13 Oct 20:00 UTC: Wed 04:00 in Manila, Tue 16:00 in New York.
      final h = todayHarness(now: '2026-10-13 20:00');
      final task = await seedEssay(tester, h);
      final start = DateTime.utc(2026, 10, 13, 14); // Tue 22:00 Manila
      await seed(
        tester,
        () => h.sessions.create(
          NewStudySession(
            taskId: task,
            plannedStart: start,
            plannedEnd: start.add(const Duration(minutes: 50)),
            status: SessionStatus.completed,
            startedAt: start,
            endedAt: start.add(const Duration(minutes: 50)),
            accumulatedSeconds: 3000,
            actualMinutes: 50,
          ),
        ),
      );
      await pumpToday(
        tester,
        h,
        settle: true,
        zone: zone,
        overrides: [timeZoneProbeProvider.overrideWithValue((_) => reading)],
      );
      expect(find.text('Wednesday 14 October'), findsOneWidget);
      expect(
        find.text('22:00\u2060–\u206022:50'),
        findsNothing,
        reason: 'yesterday',
      );
      expect(find.textContaining('studied today'), findsNothing);

      zone.current = newYork();
      reading = (offset: const Duration(hours: -4), name: 'EDT');
      appContainer(tester).read(recomputeServiceProvider).check();
      await tester.pump();
      await tester.pump();
      expect(find.text('Tuesday 13 October'), findsOneWidget);
      // The instant is the same; its local clock is New York's.
      expect(find.text('10:00\u2060–\u206010:50'), findsOneWidget);
      expect(find.text('50 m studied today'), findsWidgets);
    }, variant: bothPlatforms);

    testWidgets('a daylight-saving day (25 hours in New York): times read as '
        'planned and the new day arrives at local midnight', (tester) async {
      // Sun 1 Nov 2026, 12:00 EST (after the clocks went back at 02:00).
      final h = PlanHarness(now: '2026-11-01 17:00', zone: newYork());
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-11-01', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('Sunday 1 November'), findsOneWidget);
      expect(find.text('Next: Essay'), findsOneWidget);
      expect(find.text('18:00\u2060–\u206019:00'), findsOneWidget);

      // 23:30 EST is still Sunday; 00:00:30 is Monday.
      h.advance(const Duration(hours: 11, minutes: 30)); // 04:30Z Nov 2
      await tester.pump(const Duration(hours: 11, minutes: 30));
      await tester.pump();
      expect(find.text('Sunday 1 November'), findsOneWidget);
      h.advance(const Duration(minutes: 31)); // 05:01Z = 00:01 EST
      await tester.pump(const Duration(minutes: 31));
      await tester.pump();
      expect(find.text('Monday 2 November'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the spring-forward day: a session after the gap reads 18:00', (
      tester,
    ) async {
      // Sun 8 Mar 2026: 02:00 EST jumps to 03:00 EDT; now 12:00 EDT.
      final h = PlanHarness(now: '2026-03-08 16:00', zone: newYork());
      final task = await seedEssay(tester, h);
      await seed(tester, () => h.addSession(task, '2026-03-08', 18, 0));
      await pumpToday(tester, h, settle: true);
      expect(find.text('Sunday 8 March'), findsOneWidget);
      expect(find.text('18:00\u2060–\u206019:00'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('when Today wakes (daylight saving)', () {
    test('the 25-hour day ends at the real local midnight', () {
      final zone = newYork();
      final noon = DateTime.utc(2026, 11, 1, 17).millisecondsSinceEpoch;
      // 00:00 Mon 2 Nov EST = 05:00 UTC, not 04:00 (24 hours after 00:00 EDT).
      expect(
        nextWakeUtcMs([], nowUtcMs: noon, zone: zone),
        DateTime.utc(2026, 11, 2, 5).millisecondsSinceEpoch,
      );
    });

    test('the 23-hour day ends an hour early', () {
      final zone = newYork();
      final noon = DateTime.utc(2026, 3, 8, 16).millisecondsSinceEpoch;
      // 00:00 Mon 9 Mar EDT = 04:00 UTC.
      expect(
        nextWakeUtcMs([], nowUtcMs: noon, zone: zone),
        DateTime.utc(2026, 3, 9, 4).millisecondsSinceEpoch,
      );
    });
  });
}
