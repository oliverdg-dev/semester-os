import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/plan_harness.dart';

void main() {
  late PlanHarness h;
  late String taskId;
  setUp(() async {
    h = PlanHarness();
    taskId = (await h.addTask('Essay')).id;
  });

  NewStudySession planned({
    int startHour = 10,
    int minutes = 60,
    SessionStatus status = SessionStatus.planned,
    DateTime? segment,
    DateTime? startedAt,
    DateTime? endedAt,
    int accumulated = 0,
    int? actual,
    bool pinned = false,
    bool adHoc = false,
  }) {
    final start = h.instant('2026-10-14', startHour);
    return NewStudySession(
      taskId: taskId,
      plannedStart: start,
      plannedEnd: start.add(Duration(minutes: minutes)),
      status: status,
      segmentStartedAt: segment,
      startedAt: startedAt,
      endedAt: endedAt,
      accumulatedSeconds: accumulated,
      actualMinutes: actual,
      isPinned: pinned,
      isAdHoc: adHoc,
    );
  }

  test('a session of every kind round-trips every column', () async {
    final start = h.instant('2026-10-14', 9);
    final seg = h.instant('2026-10-14', 9, 5);
    final created = await h.sessions.create(
      NewStudySession(
        taskId: taskId,
        plannedStart: start,
        plannedEnd: start.add(const Duration(minutes: 45)),
        status: SessionStatus.active,
        isPinned: true,
        isAdHoc: true,
        startedAt: start,
        segmentStartedAt: seg,
        accumulatedSeconds: 125,
      ),
    );
    final read = (await h.sessions.find(created.id))!;
    expect(read.taskId, taskId);
    expect(read.plannedStart, start);
    expect(read.plannedEnd, start.add(const Duration(minutes: 45)));
    expect(read.plannedMinutes, 45);
    expect(read.status, SessionStatus.active);
    expect(read.isLive, isTrue);
    expect(read.isPinned, isTrue);
    expect(read.isAdHoc, isTrue);
    expect(read.startedAt, start);
    expect(read.segmentStartedAt, seg);
    expect(read.accumulatedSeconds, 125);
    expect(read.endedAt, isNull);
    expect(read.actualMinutes, isNull);
    expect(read.createdAt, h.now);
  });

  test('paused, completed and skipped sessions keep their timing', () async {
    final paused = await h.sessions.create(
      planned(startHour: 8, status: SessionStatus.paused, accumulated: 600),
    );
    final done = await h.sessions.create(
      planned(
        startHour: 12,
        status: SessionStatus.completed,
        startedAt: h.instant('2026-10-14', 12, 2),
        endedAt: h.instant('2026-10-14', 12, 50),
        actual: 48,
      ),
    );
    final skipped = await h.sessions.create(
      planned(startHour: 14, status: SessionStatus.skipped, actual: 0),
    );
    expect(paused.isLive, isTrue);
    expect(paused.segmentStartedAt, isNull);
    expect(
      (done.actualMinutes, done.endedAt),
      (48, h.instant('2026-10-14', 12, 50)),
    );
    expect(skipped.actualMinutes, 0);
    expect(skipped.isLive, isFalse);
  });

  test('listAll is ordered by start then end then id', () async {
    final c = await h.sessions.create(planned(startHour: 12));
    final a = await h.sessions.create(planned(startHour: 8, minutes: 90));
    final b = await h.sessions.create(planned(startHour: 8, minutes: 30));
    expect(
      [for (final s in await h.sessions.listAll()) s.id],
      [b.id, a.id, c.id],
    );
  });

  test('refuses every invalid value, listing each field', () async {
    final start = h.instant('2026-10-14', 9);
    Future<List<String>> fieldsOf(NewStudySession s) async {
      try {
        await h.sessions.create(s);
      } on InvalidInputFailure catch (f) {
        return [for (final i in f.issues) i.field];
      }
      fail('expected InvalidInputFailure');
    }

    // end not after start (equal and earlier)
    expect(
      await fieldsOf(
        NewStudySession(taskId: taskId, plannedStart: start, plannedEnd: start),
      ),
      ['plannedEnd'],
    );
    expect(
      await fieldsOf(
        NewStudySession(
          taskId: taskId,
          plannedStart: start,
          plannedEnd: start.subtract(const Duration(minutes: 1)),
        ),
      ),
      ['plannedEnd'],
    );
    // only an active session has a running segment (both directions)
    expect(await fieldsOf(planned(status: SessionStatus.active)), [
      'segmentStartedAt',
    ]);
    expect(await fieldsOf(planned(segment: start)), ['segmentStartedAt']);
    expect(await fieldsOf(planned(accumulated: -1)), ['accumulatedSeconds']);
    expect(await fieldsOf(planned(actual: -5)), ['actualMinutes']);
    expect(
      await fieldsOf(
        planned(
          startedAt: start,
          endedAt: start.subtract(const Duration(minutes: 1)),
        ),
      ),
      ['endedAt'],
    );
    expect(await h.sessions.listAll(), isEmpty);
  });

  test('a missing or deleted task is NotFound', () async {
    await expectLater(
      h.sessions.create(
        NewStudySession(
          taskId: 'no-such-task',
          plannedStart: h.instant('2026-10-14', 9),
          plannedEnd: h.instant('2026-10-14', 10),
        ),
      ),
      throwsA(isA<NotFoundFailure>()),
    );
    await h.tasks.delete(taskId);
    await expectLater(
      h.sessions.create(planned()),
      throwsA(isA<NotFoundFailure>()),
    );
  });

  test(
    'a second live session is refused by the one_live_session index',
    () async {
      final seg = h.instant('2026-10-14', 9);
      await h.sessions.create(
        planned(startHour: 9, status: SessionStatus.active, segment: seg),
      );
      await expectLater(
        h.sessions.create(planned(startHour: 12, status: SessionStatus.paused)),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await h.sessions.listAll(), hasLength(1));
    },
  );

  test(
    'listAll hides deleted sessions and sessions of a deleted task',
    () async {
      final other = (await h.addTask('Other')).id;
      final keep = await h.sessions.create(planned(startHour: 9));
      await h.sessions.create(planned(startHour: 11));
      // A session row that is live while its task is deleted (a stray row).
      await h.db.customUpdate(
        'UPDATE tasks SET deleted_at = 1 WHERE id = ?',
        variables: [Variable.withString(taskId)],
        updates: {h.db.tasks},
      );
      final onOther = await h.sessions.create(
        NewStudySession(
          taskId: other,
          plannedStart: h.instant('2026-10-14', 15),
          plannedEnd: h.instant('2026-10-14', 16),
        ),
      );
      expect(
        [for (final s in await h.sessions.listAll()) s.id],
        [onOther.id],
        reason: 'the two sessions of the deleted task are hidden',
      );
      // find hides a soft-deleted session too
      await h.db.customUpdate(
        'UPDATE study_sessions SET deleted_at = 5 WHERE id = ?',
        variables: [Variable.withString(onOther.id)],
        updates: {h.db.studySessions},
      );
      expect(await h.sessions.find(onOther.id), isNull);
      expect(await h.sessions.find(keep.id), isNotNull);
      expect(await h.sessions.listAll(), isEmpty);
    },
  );

  test(
    'setPinned toggles, bumps updatedAt and refuses a deleted session',
    () async {
      final s = await h.sessions.create(planned());
      h.advance(const Duration(minutes: 3));
      final pinned = await h.sessions.setPinned(s.id, true);
      expect(pinned.isPinned, isTrue);
      expect(pinned.updatedAt, h.now);
      expect((await h.sessions.setPinned(s.id, false)).isPinned, isFalse);
      await h.tasks.delete(taskId);
      await expectLater(
        h.sessions.setPinned(s.id, true),
        throwsA(isA<NotFoundFailure>()),
      );
    },
  );

  test(
    'plannedFrom filters by status, start, window, pin and ad-hoc',
    () async {
      final window0 = h.ms('2026-10-14', 0);
      final window1 = h.ms('2026-10-15', 0);
      final from = h.ms('2026-10-14', 9);

      final before = await h.sessions.create(
        planned(startHour: 8),
      ); // before from
      final edge = await h.sessions.create(planned(startHour: 9)); // == from
      final inside = await h.sessions.create(planned(startHour: 13));
      final pinned = await h.sessions.create(
        planned(startHour: 15, pinned: true),
      );
      final adHoc = await h.sessions.create(
        planned(startHour: 17, adHoc: true),
      );
      final done = await h.sessions.create(
        planned(startHour: 19, status: SessionStatus.completed, actual: 30),
      );
      final nextDay = await h.sessions.create(
        NewStudySession(
          taskId: taskId,
          plannedStart: h.instant('2026-10-15', 0),
          plannedEnd: h.instant('2026-10-15', 1),
        ),
      ); // exactly at the (exclusive) window end

      final all = await h.sessions.plannedFrom(
        from,
        windowStartUtcMs: window0,
        windowEndUtcMs: window1,
      );
      expect(
        {for (final s in all) s.id},
        {edge.id, inside.id, pinned.id, adHoc.id},
      );
      expect(
        before.id != edge.id && done.id != edge.id && nextDay.id != edge.id,
        isTrue,
        reason: 'the excluded ids are real, distinct rows',
      );

      final replaceable = await h.sessions.plannedFrom(
        from,
        windowStartUtcMs: window0,
        windowEndUtcMs: window1,
        replaceableOnly: true,
      );
      expect({for (final s in replaceable) s.id}, {edge.id, inside.id});
    },
  );
}
