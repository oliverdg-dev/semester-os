import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/sessions/application/session_placement.dart';
import 'package:semester_os/features/sessions/application/session_service.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';
import '../../support/session_support.dart';

const _day = '2026-10-14'; // a Wednesday

void main() {
  late PlanHarness h;
  late RecordingAttention attention;
  late SessionService service;
  late String task;

  Future<void> boot({PlanHarness? harness}) async {
    h = harness ?? PlanHarness();
    attention = RecordingAttention();
    service = sessionServiceFor(h, attention);
    task = (await h.addTask('Essay', estimate: 600)).id;
    h.setLocalNow(_day, 9);
  }

  setUp(() async {
    await boot();
    await h.addDailyWindow(18 * 60, 21 * 60); // 18:00-21:00 every day
  });

  DateTime at(int hour, [int minute = 0, String date = _day]) =>
      h.instant(date, hour, minute);

  Future<StudySession> planned(int hour, [int minute = 0, int minutes = 60]) =>
      h.addSession(task, _day, hour, minute, minutes: minutes);

  Future<StudySession> reload(String id) async => (await h.sessions.find(id))!;

  group('Edit time', () {
    test('moves the session inside the study times and pins it', () async {
      final s = await planned(19);
      expect(s.isPinned, isFalse);
      final result = await service.editTime(
        s.id,
        start: at(18, 30),
        end: at(19, 30),
      );
      expect(result.session.plannedStart, at(18, 30));
      expect(result.session.plannedEnd, at(19, 30));
      expect(result.session.isPinned, isTrue);
      expect(result.overDailyLimit, isFalse);
      expect(await reload(s.id), isA<StudySession>());
      expect((await reload(s.id)).isPinned, isTrue);
    });

    test(
      'exactly the window edges are fine, one minute outside is not',
      () async {
        final s = await planned(19);
        await service.editTime(s.id, start: at(18), end: at(21));
        await expectLater(
          service.editTime(s.id, start: at(17, 59), end: at(19)),
          throwsA(isA<SessionOutsideStudyTimesFailure>()),
        );
        await expectLater(
          service.editTime(s.id, start: at(20), end: at(21, 1)),
          throwsA(isA<SessionOutsideStudyTimesFailure>()),
        );
      },
    );

    test('outside study times is SEM-SESSION-004 and writes nothing', () async {
      final s = await planned(19);
      final before = await fullDump(h.db);
      await expectLater(
        service.editTime(s.id, start: at(10), end: at(11)),
        throwsA(
          isA<SessionOutsideStudyTimesFailure>().having(
            (f) => f.code,
            'code',
            'SEM-SESSION-004',
          ),
        ),
      );
      expect(await fullDump(h.db), before);
    });

    test('with no study times at all every time is outside', () async {
      await h.db.customStatement('UPDATE availability SET deleted_at = 1');
      final s = await planned(19);
      await expectLater(
        service.editTime(s.id, start: at(19), end: at(20)),
        throwsA(isA<SessionOutsideStudyTimesFailure>()),
      );
    });

    test('a switched-off window is not a study time', () async {
      await h.db.customStatement('UPDATE availability SET is_enabled = 0');
      final s = await planned(19);
      await expectLater(
        service.editTime(s.id, start: at(19), end: at(20)),
        throwsA(isA<SessionOutsideStudyTimesFailure>()),
      );
    });

    test(
      'overlapping another session is SEM-SESSION-003 and writes nothing',
      () async {
        await planned(19); // 19:00-20:00
        final mover = await planned(20, 30, 30); // 20:30-21:00
        final before = await fullDump(h.db);
        await expectLater(
          service.editTime(mover.id, start: at(19, 30), end: at(20, 30)),
          throwsA(
            isA<SessionOverlapFailure>().having(
              (f) => f.code,
              'code',
              'SEM-SESSION-003',
            ),
          ),
        );
        expect(await fullDump(h.db), before);
      },
    );

    test('touching another session is not overlapping', () async {
      await planned(19); // 19:00-20:00
      final mover = await planned(20, 30, 30);
      final out = await service.editTime(
        mover.id,
        start: at(20),
        end: at(20, 30),
      );
      expect(out.session.plannedStart, at(20));
      final out2 = await service.editTime(mover.id, start: at(18), end: at(19));
      expect(out2.session.plannedEnd, at(19));
    });

    test(
      'a finished session blocks the time it really ran, not its plan',
      () async {
        // Planned 18:00-19:00 but really 18:00-18:40.
        final done = await planned(18);
        h.setLocalNow(_day, 18);
        await service.start(done.id);
        h.setLocalNow(_day, 18, 40);
        await service.complete(done.id, actualMinutes: 40);
        final mover = await planned(20, 0, 30);
        // 18:45-19:15 only overlaps the unused part of the plan: fine.
        await service.editTime(mover.id, start: at(18, 45), end: at(19, 15));
        // 18:30-19:15 overlaps the 18:30-18:40 that was really studied.
        await expectLater(
          service.editTime(mover.id, start: at(18, 30), end: at(19, 15)),
          throwsA(isA<SessionOverlapFailure>()),
        );
      },
    );

    test('a running session blocks its planned time', () async {
      final running = await planned(19);
      h.setLocalNow(_day, 19);
      await service.start(running.id);
      final mover = await planned(20, 30, 30);
      await expectLater(
        service.editTime(mover.id, start: at(19, 30), end: at(20, 30)),
        throwsA(isA<SessionOverlapFailure>()),
      );
    });

    test('a deleted session blocks nothing', () async {
      final gone = await planned(19);
      await h.db.customUpdate(
        'UPDATE study_sessions SET deleted_at = 5 WHERE id = ?',
        variables: [Variable.withString(gone.id)],
      );
      final mover = await planned(20, 30, 30);
      await service.editTime(mover.id, start: at(19), end: at(20));
    });

    test(
      'a busy time blocks as outside study times (SEM-SESSION-004)',
      () async {
        await h.availability.addBusyTime(
          BusyTimeInput(
            date: CivilDate.parse(_day),
            startMinute: 19 * 60,
            endMinute: 19 * 60 + 30,
          ),
        );
        final s = await planned(20);
        await expectLater(
          service.editTime(s.id, start: at(18, 45), end: at(19, 15)),
          throwsA(isA<SessionOutsideStudyTimesFailure>()),
        );
        // Touching the busy time is fine.
        await service.editTime(s.id, start: at(19, 30), end: at(20, 30));
      },
    );

    test('a busy time on another date does not matter', () async {
      await h.availability.addBusyTime(
        BusyTimeInput(
          date: CivilDate.parse('2026-10-15'),
          startMinute: 19 * 60,
          endMinute: 20 * 60,
        ),
      );
      final s = await planned(20);
      await service.editTime(s.id, start: at(19), end: at(20));
    });

    test('a study time that ends at midnight joins the next day\'s (23:30 to 00:30)', () async {
      await h.db.customStatement('UPDATE availability SET deleted_at = 1');
      for (final (dow, from, to) in [(3, 22 * 60, 1440), (4, 0, 2 * 60)]) {
        await h.availability.addWindow(
          StudyWindowInput(dayOfWeek: dow, startMinute: from, endMinute: to),
        );
      }
      final s = await planned(23, 0, 30);
      final out = await service.editTime(
        s.id,
        start: at(23, 30),
        end: at(0, 30, '2026-10-15'),
      );
      expect(out.session.plannedEnd, at(0, 30, '2026-10-15'));
      await expectLater(
        service.editTime(s.id, start: at(23, 30), end: at(2, 30, '2026-10-15')),
        throwsA(isA<SessionOutsideStudyTimesFailure>()),
      );
    });

    test(
      'a started or finished session cannot be moved (SEM-SESSION-005)',
      () async {
        final s = await planned(19);
        h.setLocalNow(_day, 19);
        await service.start(s.id);
        await expectLater(
          service.editTime(s.id, start: at(19, 30), end: at(20, 30)),
          throwsA(isA<SessionTransitionFailure>()),
        );
      },
    );

    test('an end that is not after the start is invalid input', () async {
      final s = await planned(19);
      for (final end in [at(19), at(18, 30)]) {
        await expectLater(
          service.editTime(s.id, start: at(19), end: end),
          throwsA(isA<InvalidInputFailure>()),
        );
      }
    });

    test('a missing session is NotFound', () async {
      await expectLater(
        service.editTime('nope', start: at(19), end: at(20)),
        throwsA(isA<NotFoundFailure>()),
      );
    });

    test('moving to its own old time is not an overlap with itself', () async {
      final s = await planned(19);
      await service.editTime(s.id, start: at(19), end: at(20));
    });

    test('editing a time raises no banner (it is not a trigger)', () async {
      final s = await planned(19);
      await service.editTime(s.id, start: at(19, 30), end: at(20, 30));
      expect(attention.calls, isEmpty);
    });
  });

  group('over the daily limit', () {
    setUp(() async {
      await h.db.customStatement('UPDATE availability SET deleted_at = 1');
      await h.addDailyWindow(8 * 60, 1440);
      await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 4, startMinute: 0, endMinute: 480),
      );
      await h.scheduling.save(
        SchedulingSettings.standard.copyWith(dailyLimitMinutes: 60),
      );
    });

    test('exactly the limit is fine', () async {
      final s = await planned(10);
      final out = await service.editTime(s.id, start: at(11), end: at(12));
      expect(out.overDailyLimit, isFalse);
      expect(out.check.worstDayMinutes, 60);
    });

    test('past the limit warns but saves', () async {
      await h.addSession(task, _day, 8, 0, minutes: 30, pinned: true);
      final s = await planned(10);
      final out = await service.editTime(s.id, start: at(11), end: at(12));
      expect(out.overDailyLimit, isTrue);
      expect(out.check.worstDayMinutes, 90);
      expect(out.session.plannedStart, at(11), reason: 'saved anyway');
    });

    test('the warning is also available before saving', () async {
      await h.addSession(task, _day, 8, 0, minutes: 30, pinned: true);
      final s = await planned(10);
      final check = await service.checkEditTime(s.id, at(11), at(12));
      expect(check.overDailyLimit, isTrue);
      expect(
        (check.blockedByOverlap, check.blockedByStudyTimes),
        (false, false),
      );
      expect((await reload(s.id)).plannedStart, at(10), reason: 'reads only');
    });

    test('unpinned planned and skipped sessions do not count', () async {
      await h.addSession(task, _day, 8, 0, minutes: 120); // unpinned planned
      final skipped = await h.addSession(task, _day, 9, 0, minutes: 120);
      await service.skip(skipped.id);
      final s = await planned(13);
      final out = await service.editTime(s.id, start: at(14), end: at(15));
      expect(out.overDailyLimit, isFalse);
    });

    test('a completed session counts its studied minutes', () async {
      final done = await h.addSession(task, _day, 8, 0, minutes: 120);
      h.setLocalNow(_day, 8);
      await service.start(done.id);
      h.setLocalNow(_day, 8, 45);
      await service.complete(done.id, actualMinutes: 45);
      final s = await planned(13);
      // 45 studied minutes + 30 = 75 > 60.
      final out = await service.editTime(s.id, start: at(14), end: at(14, 30));
      expect(out.overDailyLimit, isTrue);
      expect(out.check.worstDayMinutes, 75);
    });

    test('a session over midnight counts on each day separately', () async {
      await h.addSession(task, _day, 20, 0, minutes: 60, pinned: true);
      final s = await planned(10);
      // 22:30-00:30 puts 90 minutes on the 14th (plus 60 pinned) and 30 on the
      // 15th: the busiest day has 150.
      final out = await service.editTime(
        s.id,
        start: at(22, 30),
        end: at(0, 30, '2026-10-15'),
      );
      expect(out.overDailyLimit, isTrue);
      expect(out.check.worstDayMinutes, 150);
    });
  });

  group('placement across a daylight-saving change', () {
    late PlanHarness ny;
    setUp(() async {
      await boot(harness: PlanHarness(zone: newYork()));
      ny = h;
      // 2026-03-08 is the spring-forward Sunday (dayOfWeek 7).
      await ny.availability.addWindow(
        const StudyWindowInput(
          dayOfWeek: 7,
          startMinute: 60,
          endMinute: 4 * 60,
        ),
      );
    });

    test('study times are converted with the zone rules of that day', () async {
      final s = await ny.addSession(task, '2026-03-08', 1, 0, minutes: 60);
      // 03:00-05:00 EDT: the window ends at 04:00 EDT, so this is outside.
      // (04:00 EDT is 08:00Z; a window wrongly built with the winter offset
      // would end at 09:00Z and let it through.)
      await expectLater(
        service.editTime(
          s.id,
          start: ny.instant('2026-03-08', 3),
          end: ny.instant('2026-03-08', 5),
        ),
        throwsA(isA<SessionOutsideStudyTimesFailure>()),
      );
      // 01:00 EST to 04:00 EDT is two real hours, all inside the window.
      final ok = await service.editTime(
        s.id,
        start: ny.instant('2026-03-08', 1),
        end: ny.instant('2026-03-08', 4),
      );
      expect(ok.session.plannedMinutes, 120);
    });
  });

  group('checkPlacement (pure)', () {
    test('an ad-hoc session is exempt from study times, but not from overlap or busy time', () async {
      final adHoc = await h.addSession(
        task,
        _day,
        3,
        0,
        adHoc: true,
        pinned: true,
      );
      final other = await planned(3, 30);
      final windows = await h.availability.windows();
      PlacementCheck run(List<StudySession> others, List<BusyTime> busy) =>
          checkPlacement(
            nowUtcMs: 0,
            session: adHoc,
            startUtcMs: at(3).millisecondsSinceEpoch,
            endUtcMs: at(4).millisecondsSinceEpoch,
            others: others,
            windows: windows,
            busyTimes: busy,
            dailyLimitMinutes: 240,
            zone: h.zone,
          );
      expect(run(const [], const []).outsideStudyTimes, isFalse);
      expect(run([other], const []).blockedByOverlap, isTrue);
      final busy = BusyTime(
        id: 'b',
        date: CivilDate.parse(_day),
        startMinute: 3 * 60,
        endMinute: 3 * 60 + 15,
        note: null,
        createdAt: h.now,
        updatedAt: h.now,
      );
      expect(run(const [], [busy]).blockedByStudyTimes, isTrue);
    });

    test('the same session is never its own overlap', () async {
      final s = await planned(19);
      final check = checkPlacement(
        nowUtcMs: 0,
        session: s,
        startUtcMs: s.plannedStart.millisecondsSinceEpoch,
        endUtcMs: s.plannedEnd.millisecondsSinceEpoch,
        others: [s],
        windows: await h.availability.windows(),
        busyTimes: const [],
        dailyLimitMinutes: 240,
        zone: h.zone,
      );
      expect(
        (check.blockedByOverlap, check.blockedByStudyTimes),
        (false, false),
      );
      expect(check.overlapping, isNull);
    });
  });

  test('status of the edited session stays planned', () async {
    final s = await planned(19);
    final out = await service.editTime(s.id, start: at(19, 30), end: at(20));
    expect(out.session.status, SessionStatus.planned);
  });
}
