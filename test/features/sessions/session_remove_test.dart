import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/application/session_service.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/plan_harness.dart';
import '../../support/session_support.dart';

const _day = '2026-10-14';

/// Does the soft delete, then fails: the surrounding transaction must undo it.
class _FailingRemove extends StudySessionRepository {
  _FailingRemove(super.db, {required super.clock, required super.ids});

  @override
  Future<void> softDeleteInTransaction(List<String> ids, int now) async {
    await super.softDeleteInTransaction(ids, now);
    throw const DatabaseWriteFailure();
  }
}

void main() {
  late PlanHarness h;
  late RecordingAttention attention;
  late SessionService service;
  late String task;

  setUp(() async {
    h = PlanHarness();
    attention = RecordingAttention();
    service = sessionServiceFor(h, attention);
    task = (await h.addTask('Essay', estimate: 600)).id;
    h.setLocalNow(_day, 9);
  });

  Future<StudySession> planned({bool pinned = false}) =>
      h.addSession(task, _day, 18, 0, pinned: pinned);

  group('Remove session', () {
    test(
      'removes a planned session, pinned or not, and raises the banner once',
      () async {
        for (final pinned in [false, true]) {
          final s = await h.addSession(
            task,
            _day,
            pinned ? 20 : 18,
            0,
            pinned: pinned,
          );
          final removed = await service.remove(s.id);
          expect(removed.id, s.id);
          expect(await h.sessions.find(s.id), isNull);
        }
        expect(attention.kinds, [
          AttentionKind.sessionRemoved,
          AttentionKind.sessionRemoved,
        ]);
        expect(attention.calls.length, 2, reason: 'one raise per removal');
      },
    );

    test(
      'a second remove of the same session is refused and raises nothing',
      () async {
        final s = await planned();
        await service.remove(s.id);
        await expectLater(
          service.remove(s.id),
          throwsA(isA<NotFoundFailure>()),
        );
        expect(attention.calls.length, 1);
      },
    );

    test('every state that holds studied time or history is refused '
        'with SEM-SESSION-005 and nothing changes', () async {
      final started = h.now.subtract(const Duration(minutes: 20));
      final cases = <String, Future<StudySession>>{
        'active': h.addSession(
          task,
          _day,
          8,
          0,
          status: SessionStatus.active,
          startedAt: started,
          segmentStartedAt: started,
        ),
      };
      // One live session at a time: build the others on their own.
      final active = await cases['active']!;
      await h.sessions.pause(active.id);
      final paused = await h.sessions.find(active.id);
      expect(paused!.status, SessionStatus.paused);
      final done = await h.addSession(
        task,
        _day,
        10,
        0,
        status: SessionStatus.completed,
        startedAt: started,
        endedAt: h.now,
        actualMinutes: 30,
      );
      final skipped = await h.addSession(
        task,
        _day,
        11,
        0,
        status: SessionStatus.skipped,
        actualMinutes: 0,
      );
      for (final s in [paused, done, skipped]) {
        await expectLater(
          service.remove(s.id),
          throwsA(
            isA<SessionTransitionFailure>().having(
              (f) => f.code,
              'code',
              'SEM-SESSION-005',
            ),
          ),
          reason: s.status.name,
        );
        expect(await h.sessions.find(s.id), isNotNull);
      }
      expect(attention.calls, isEmpty);
    });

    test('a parked session keeps its studied time: refused', () async {
      final started = h.now.subtract(const Duration(minutes: 20));
      final s = await h.addSession(
        task,
        _day,
        18,
        0,
        startedAt: started,
        accumulatedSeconds: 600,
      );
      expect(s.isParked, isTrue);
      await expectLater(
        service.remove(s.id),
        throwsA(isA<SessionTransitionFailure>()),
      );
      expect(await h.sessions.find(s.id), isNotNull);
      expect(attention.calls, isEmpty);
    });

    test('a removal bumps the data version once', () async {
      final s = await planned();
      Future<int> version() async =>
          (await h.db
                      .customSelect('SELECT value FROM data_version')
                      .getSingle())
                  .data['value']!
              as int;
      final before = await version();
      await service.remove(s.id);
      expect(await version(), greaterThan(before));
      final mid = await version();
      await expectLater(service.remove(s.id), throwsA(isA<NotFoundFailure>()));
      expect(await version(), mid, reason: 'a refused remove writes nothing');
    });

    test('a write that fails midway rolls back: the session is unchanged, '
        'the version too, and the banner stays down', () async {
      final failing = PlanHarness(
        sessionRepository: (db, clock, ids) =>
            _FailingRemove(db, clock: clock, ids: ids),
      );
      final attention2 = RecordingAttention();
      final service2 = sessionServiceFor(failing, attention2);
      final t = (await failing.addTask('Essay', estimate: 600)).id;
      failing.setLocalNow(_day, 9);
      final s = await failing.addSession(t, _day, 18, 0);
      Future<int> version() async =>
          (await failing.db
                      .customSelect('SELECT value FROM data_version')
                      .getSingle())
                  .data['value']!
              as int;
      final before = await version();
      await expectLater(
        service2.remove(s.id),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      final row = await failing.sessions.find(s.id);
      expect(row, isNotNull);
      expect(row!.updatedAt, s.updatedAt);
      expect(await version(), before);
      expect(attention2.calls, isEmpty);
    });

    test('Pin, Unpin and Edit time raise nothing (ARCHITECTURE §7)', () async {
      await h.addDailyWindow(17 * 60, 21 * 60);
      final s = await planned();
      await service.setPinned(s.id, true);
      await service.setPinned(s.id, false);
      await service.editTime(
        s.id,
        start: h.instant(_day, 19),
        end: h.instant(_day, 20),
      );
      expect(attention.calls, isEmpty);
    });
  });
}
