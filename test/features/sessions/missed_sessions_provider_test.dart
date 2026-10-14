import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/recompute_service.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/sessions/application/session_providers.dart';

import '../../support/plan_harness.dart';

void main() {
  late PlanHarness h;
  late ProviderContainer container;

  Future<void> settle() => pumpEventQueue(times: 80);

  setUp(() {
    h = PlanHarness(now: '2026-10-14 02:00'); // 10:00 Manila
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(h.db),
        clockProvider.overrideWithValue(h.clock),
        zoneConverterProvider.overrideWithValue(h.zone),
        // The zone never changes in these tests.
        timeZoneProbeProvider.overrideWithValue(
          (_) => (offset: const Duration(hours: 8), name: 'Manila'),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  List<String> missedIds() => [
    for (final s in container.read(missedSessionsProvider)) s.id,
  ];

  test('derived from the clock: a minute before the end nothing, a minute after it shows', () async {
    final task = (await h.addTask('Essay')).id;
    final s = await h.addSession(task, '2026-10-14', 9, 0); // ends 10:00
    container.listen(studySessionsProvider, (_, _) {});
    await settle();

    h.setLocalNow('2026-10-14', 9, 59);
    container.read(recomputeServiceProvider).check(tick: true);
    await settle();
    expect(missedIds(), isEmpty);

    h.setLocalNow('2026-10-14', 10, 1);
    container.read(recomputeServiceProvider).check(tick: true);
    await settle();
    expect(missedIds(), [s.id]);

    // Time moves back: nothing was stored, so it is not missed any more.
    h.setLocalNow('2026-10-14', 9, 30);
    container.read(recomputeServiceProvider).check(tick: true);
    await settle();
    expect(missedIds(), isEmpty);
  });

  test('a resume and a local date change recompute it', () async {
    final task = (await h.addTask('Essay')).id;
    final s = await h.addSession(task, '2026-10-14', 20, 0); // ends 21:00
    h.setLocalNow('2026-10-14', 20, 30);
    container.listen(studySessionsProvider, (_, _) {});
    container.read(recomputeServiceProvider);
    await settle();
    expect(missedIds(), isEmpty);

    // The phone slept past midnight; the app comes back.
    h.setLocalNow('2026-10-15', 7, 0);
    container.read(recomputeServiceProvider).check(resumed: true);
    await settle();
    expect(missedIds(), [s.id]);
  });

  test(
    'a started, finished or deleted session never shows as missed',
    () async {
      final task = (await h.addTask('Essay')).id;
      final started = await h.addSession(task, '2026-10-14', 8, 0);
      final skipped = await h.addSession(task, '2026-10-14', 8, 0);
      final gone = await h.addSession(task, '2026-10-14', 8, 0);
      final missed = await h.addSession(task, '2026-10-14', 8, 0);
      h.setLocalNow('2026-10-14', 8, 5);
      await h.sessions.start(started.id);
      await h.sessions.skip(skipped.id);
      await h.db.customStatement(
        "UPDATE study_sessions SET deleted_at = 1 WHERE id = '${gone.id}'",
      );
      await h.sessions.complete(started.id, actualMinutes: 5);
      container.listen(studySessionsProvider, (_, _) {});
      await settle();
      h.setLocalNow('2026-10-14', 12, 0);
      container.read(recomputeServiceProvider).check(tick: true);
      await settle();
      expect(missedIds(), [missed.id]);
      expect(
        (await h.sessions.find(missed.id))!.status,
        SessionStatus.planned,
        reason: 'still planned in the database',
      );
    },
  );

  test('three sessions missed together are all listed, oldest first', () async {
    final task = (await h.addTask('Essay')).id;
    final c = await h.addSession(task, '2026-10-14', 9, 0);
    final a = await h.addSession(task, '2026-10-13', 9, 0);
    final b = await h.addSession(task, '2026-10-13', 15, 0);
    container.listen(studySessionsProvider, (_, _) {});
    await settle();
    container.read(recomputeServiceProvider).check(tick: true);
    await settle();
    h.setLocalNow('2026-10-14', 12, 0);
    container.read(recomputeServiceProvider).check(tick: true);
    await settle();
    expect(missedIds(), [a.id, b.id, c.id]);
  });
}
