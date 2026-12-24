import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/backup/data/backup_repository.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../fixtures/seed_semester.dart';
import '../../support/backup_reads.dart';
import '../../support/backup_support.dart';
import '../../support/plan_harness.dart';

// What the app itself can write must always be exportable. Sessions overlap in
// ordinary use, which is why the file has no overlap rule for them
// (ARCHITECTURE §11).

/// Exports, restores into an empty database and compares what each shows,
/// view by view. A running session is paused first: it is restored paused.
Future<void> _exports(PlanHarness h) async {
  final live = await h.sessions.live();
  if (live?.status == SessionStatus.active) await h.sessions.pause(live!.id);
  final backup = BackupRepository(h.db, clock: h.clock);
  final read = await backup.read();
  expect(decodeBackup(await backup.export()), read);

  final restored = readsHarness(h.zone);
  restored.advance(h.now.difference(restored.now));
  await importBackup(restored.db, read);
  final want = await appViews(h);
  final got = await appViews(restored);
  for (final view in want.keys) {
    expect(got[view], want[view], reason: view);
  }
}

/// Pairs of live sessions whose planned times overlap, by their two statuses.
Future<List<String>> _overlaps(PlanHarness h) async {
  final all = await h.sessions.listAll();
  String kind(int i) => all[i].isParked ? 'parked' : all[i].status.name;
  return [
    for (var i = 0; i < all.length; i++)
      for (var j = i + 1; j < all.length; j++)
        if (all[i].plannedStart.isBefore(all[j].plannedEnd) &&
            all[j].plannedStart.isBefore(all[i].plannedEnd))
          ([kind(i), kind(j)]..sort()).join('+'),
  ];
}

PlanHarness _harness() =>
    PlanHarness(runner: (input) async => sched.plan(input));

Future<void> _planNow(PlanHarness h) async =>
    h.service.accept(await h.service.generate());

void main() {
  test('a missed session already answered stays answered', () async {
    final h = _harness();
    final a = await h.addTask('a');
    await h.addSession(a.id, '2026-10-13', 8, 0);
    h.advance(const Duration(hours: 3));
    expect((await appViews(h))['unanswered'], isNotEmpty);
    // No study times: the plan places nothing, and accepting it is the answer.
    await _planNow(h);
    expect((await appViews(h))['unanswered'], isEmpty);
    await _exports(h);
  });

  test('Study now over a parked session', () async {
    final h = _harness();
    final a = await h.addTask('a');
    final b = await h.addTask('b');
    final session = await h.addSession(a.id, '2026-10-13', 15, 0);
    await h.sessions.start(session.id);
    h.advance(const Duration(minutes: 5));
    await h.sessions.studyNow(
      taskId: b.id,
      start: h.now,
      end: h.now.add(const Duration(minutes: 50)),
      switchMode: SwitchMode.park,
    );
    expect(await _overlaps(h), isNotEmpty);
    await _exports(h);
  });

  test(
    'a session started early and finished, its slot planned again',
    () async {
      final h = _harness();
      await h.addDailyWindow(15 * 60, 18 * 60);
      final a = await h.addTask('a', estimate: 60);
      final session = await h.addSession(a.id, '2026-10-14', 15, 0);
      await h.sessions.start(session.id);
      h.advance(const Duration(minutes: 30));
      await h.sessions.complete(session.id);
      await h.addTask('b', estimate: 300, date: '2026-10-15');
      await _planNow(h);
      expect(await _overlaps(h), contains('completed+planned'));
      await _exports(h);
    },
  );

  test('a deleted task brought back after a new plan took its time', () async {
    final h = _harness();
    await h.addDailyWindow(16 * 60, 18 * 60);
    final a = await h.addTask('a', estimate: 100);
    await _planNow(h);
    final undo = await h.tasks.delete(a.id);
    await h.addTask('b', estimate: 100);
    await _planNow(h);
    await undo.undo();
    expect(await _overlaps(h), contains('planned+planned'));
    await _exports(h);
  });

  test('a new plan made after a planned start had passed', () async {
    final h = _harness();
    await h.addDailyWindow(15 * 60, 18 * 60);
    await h.addTask('a', estimate: 100);
    await _planNow(h);
    h.advance(const Duration(minutes: 20));
    await h.addTask('b', estimate: 100, date: '2026-10-13');
    await _planNow(h);
    expect(await _overlaps(h), contains('planned+planned'));
    await _exports(h);
  });

  test('completed tasks, pinned, ad-hoc and shortened pieces', () async {
    final h = _harness();
    await h.addDailyWindow(15 * 60, 21 * 60);
    final a = await h.addTask('a', estimate: 200);
    final b = await h.addTask('b', estimate: 100);
    await _planNow(h);
    final first = (await h.sessions.listAll()).first;
    await h.sessions.setPinned(first.id, true);
    h.advance(const Duration(minutes: 7));
    await h.sessions.studyNow(
      taskId: b.id,
      start: h.now,
      end: h.now.add(const Duration(minutes: 20)),
    );
    await h.tasks.complete(a.id);
    await _exports(h);
  });

  test('the seed semester after a plan', () async {
    final h = PlanHarness(
      now: '2026-10-12 01:00',
      runner: (input) async => sched.plan(input),
    );
    await SeedSemester.load(h.db);
    await h.addDailyWindow(18 * 60, 21 * 60);
    await _planNow(h);
    await _exports(h);
  });

  test('random use of the app is always exportable', () async {
    final seen = <String>{};
    for (var seed = 0; seed < 60; seed++) {
      final random = Random(seed);
      final h = _harness();
      await h.addDailyWindow(15 * 60, 22 * 60);
      final undos = <Future<void> Function()>[];
      T? any<T>(List<T> list) =>
          list.isEmpty ? null : list[random.nextInt(list.length)];

      Future<void> step() async {
        final tasks = await h.tasks.listAll();
        final task = any([for (final t in tasks) t.task]);
        final session = any(await h.sessions.listAll());
        final mode = any(SwitchMode.values)!;
        switch (random.nextInt(16)) {
          case 0 || 1:
            await h.addTask(
              'task',
              estimate: 30 + random.nextInt(200),
              date: '2026-10-${14 + random.nextInt(6)}',
            );
          case 2 || 3:
            await _planNow(h);
          case 4:
            await h.sessions.start(session!.id, switchMode: mode);
          case 5:
            await h.sessions.pause(session!.id);
          case 6:
            await h.sessions.complete(session!.id);
          case 7:
            await h.sessions.skip(session!.id);
          case 8:
            await h.sessions.studyNow(
              taskId: task!.id,
              start: h.now,
              end: h.now.add(Duration(minutes: 10 + random.nextInt(90))),
              switchMode: mode,
            );
          case 9:
            final at = h.now.add(Duration(minutes: random.nextInt(3000)));
            await h.sessions.updateTime(
              session!.id,
              start: at,
              end: at.add(const Duration(minutes: 50)),
            );
          case 10:
            undos.add((await h.tasks.delete(task!.id)).undo);
          case 11:
            if (undos.isNotEmpty) await undos.removeLast()();
          case 12:
            await h.tasks.complete(task!.id);
          case 13:
            final day = 1 + random.nextInt(7);
            final start = random.nextInt(20) * 60;
            random.nextBool()
                ? await h.availability.addWindow(
                    StudyWindowInput(
                      dayOfWeek: day,
                      startMinute: start,
                      endMinute: start + 60,
                    ),
                  )
                : undos.add(
                    (await h.availability.deleteWindow(
                      any(await h.availability.windows())!.id,
                    )).undo,
                  );
          case 14:
            await h.availability.copyDay(
              from: 1 + random.nextInt(7),
              to: [1 + random.nextInt(7)],
            );
          case 15:
            h.advance(Duration(minutes: random.nextInt(400)));
        }
      }

      for (var i = 0; i < 60; i++) {
        h.advance(Duration(minutes: random.nextInt(15)));
        try {
          await step();
        } on Failure {
          // The app refuses the action; nothing was written.
        } on TypeError {
          // Nothing to act on yet (a null pick).
        }
        if (i % 10 == 9) {
          seen.addAll(await _overlaps(h));
          try {
            await _exports(h);
          } on Failure catch (f) {
            fail('seed $seed step $i: ${f.code}');
          }
        }
      }
    }
    // The walk really reached overlapping states.
    expect(seen.length, greaterThan(3), reason: '$seen');
  });
}
