import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/dashboard/domain/next_action.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/domain/task.dart';

import '../../support/plan_harness.dart';

/// "Study now" in the middle of a planned session splits it. The tail is the
/// same plan, not a new one: earlier missed sessions must not be taken as
/// answered by it.
void main() {
  late PlanHarness h;
  late Task task;

  /// Planned on Monday morning: [missed] sessions that day, and one on Tuesday
  /// 14:00 to 16:00. Then, Tuesday 15:00, "Study now" for 30 minutes.
  Future<
    ({List<StudySession> missed, StudySession original, StudySession tail})
  >
  split({int missed = 1, bool pinned = false, PlanHarness? harness}) async {
    h = harness ?? PlanHarness();
    h.setLocalNow('2026-10-12', 8);
    task = await h.addTask('Essay', estimate: 600);
    final old = [
      for (var i = 0; i < missed; i++)
        await h.addSession(task.id, '2026-10-12', 9 + i * 2, 0),
    ];
    final original = await h.addSession(
      task.id,
      '2026-10-13',
      14,
      0,
      minutes: 120,
      pinned: pinned,
    );
    h.setLocalNow('2026-10-13', 15);
    final before = {for (final s in await h.sessions.listAll()) s.id};
    final out = await h.sessions.studyNow(
      taskId: task.id,
      start: h.now,
      end: h.now.add(const Duration(minutes: 30)),
    );
    final tail = (await h.sessions.listAll()).singleWhere(
      (s) => !before.contains(s.id) && s.id != out.session.id,
    );
    return (missed: old, original: original, tail: tail);
  }

  Future<List<String>> unresolved() async => [
    for (final s in unresolvedMissed(
      await h.sessions.listAll(),
      openTaskIds: {task.id},
      nowUtcMs: h.now.millisecondsSinceEpoch,
    ))
      s.id,
  ];

  Future<NextAction> nextAction() async => chooseNextAction(
    sessions: await h.sessions.listAll(),
    openTasks: [task],
    hasStudyTimes: true,
    nowUtcMs: h.now.millisecondsSinceEpoch,
    zone: h.zone,
  );

  /// Ends the "Study now" session, then moves past the head's end.
  Future<void> finishStudying() async {
    h.advance(const Duration(minutes: 1));
    await h.sessions.complete((await h.sessions.live())!.id);
  }

  test('the tail keeps the plan it came from; updatedAt is now', () async {
    final r = await split();
    expect(r.tail.createdAt, r.original.createdAt);
    expect(r.tail.updatedAt, h.now);
    expect(r.tail.isPinned, isFalse);
    expect(r.tail.plannedStart, h.instant('2026-10-13', 15, 30));
    expect(r.tail.plannedEnd, r.original.plannedEnd);
  });

  test('the split is all or nothing when the createdAt write fails', () async {
    h = PlanHarness(now: '2026-10-13 07:00'); // 15:00 Manila
    task = await h.addTask('Essay');
    await h.addSession(task.id, '2026-10-13', 14, 0, minutes: 120);
    await h.db.customStatement(
      'CREATE TRIGGER boom BEFORE UPDATE OF created_at ON study_sessions '
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    final before = await fullDump(h.db);
    await expectLater(
      h.sessions.studyNow(
        taskId: task.id,
        start: h.now,
        end: h.now.add(const Duration(minutes: 30)),
      ),
      throwsA(isA<DatabaseWriteFailure>()),
    );
    expect(await fullDump(h.db), before);
  });

  test('a pinned original: the tail is pinned and keeps createdAt', () async {
    final r = await split(pinned: true);
    expect(r.tail.isPinned, isTrue);
    expect(r.tail.createdAt, r.original.createdAt);
  });

  test('one earlier miss stays, and Today says it slipped', () async {
    final r = await split();
    expect(await unresolved(), [r.missed.single.id]);
    await finishStudying();
    // The head (14:00 to 15:00, never started) is now past too.
    expect(await unresolved(), [r.missed.single.id, r.original.id]);
    await h.sessions.skip(r.original.id);
    await h.sessions.skip(r.tail.id);
    expect(await unresolved(), [r.missed.single.id]);
    expect(await nextAction(), isA<SlippedNext>());
  });

  test('two earlier misses stay, and Today welcomes back', () async {
    final r = await split(missed: 2);
    final ids = [for (final s in r.missed) s.id];
    expect(await unresolved(), ids);
    await finishStudying();
    await h.sessions.skip(r.original.id);
    expect(await unresolved(), ids);
    expect(
      await nextAction(),
      isA<WelcomeBackNext>().having((n) => n.missed, 'missed', 2),
    );
  });

  test('a real Accept still resolves them', () async {
    await split(missed: 2);
    await finishStudying();
    expect(await unresolved(), hasLength(3));
    await h.addDailyWindow(9 * 60, 21 * 60);
    await h.service.accept(await h.service.generate());
    expect(await unresolved(), isEmpty);
  });

  test('Undo of a task delete brings the tail and the misses back', () async {
    final r = await split();
    await finishStudying(); // a task with a live session cannot be deleted
    final undo = await h.tasks.delete(task.id);
    await undo.undo();
    final tail = (await h.sessions.find(r.tail.id))!;
    expect(tail.createdAt, r.original.createdAt);
    expect(await unresolved(), [r.missed.single.id, r.original.id]);
  });

  test('a removed tail is not read as a later plan', () async {
    final r = await split();
    await h.sessions.remove(r.tail.id);
    // A file with no Accept mark takes the newest deleted session's createdAt.
    expect(
      await readAnswered(h.db, h.now.millisecondsSinceEpoch),
      r.original.createdAt.millisecondsSinceEpoch,
    );
  });

  test('the miss survives a restart', () async {
    final dir = Directory.systemTemp.createTempSync('split_restart');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/semesteros.db');
    final r = await split(
      harness: PlanHarness(database: AppDatabase.file(file)),
    );
    final now = h.now;
    await h.db.close();

    h = PlanHarness(database: AppDatabase.file(file));
    h.advance(now.difference(h.now));
    final tail = (await h.sessions.find(r.tail.id))!;
    expect(tail.createdAt, r.original.createdAt);
    expect(await unresolved(), [r.missed.single.id]);
  });
}
