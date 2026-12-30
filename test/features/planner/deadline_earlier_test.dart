import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/domain/proposal.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/builders.dart';
import '../../support/plan_harness.dart';

/// A deadline moved earlier, end to end on a real (in-memory) database
/// (IMPLEMENTATION_PLAN Phase 5). "Now" is Tue 2026-10-13 07:00 Manila, study
/// time 18:00-20:00 every day.
void main() {
  late PlanHarness h;
  late Task task;

  Future<String> session(String date, {int hour = 18, bool pinned = false}) =>
      h.addSession(task.id, date, hour, 0, pinned: pinned).then((s) => s.id);

  setUp(() async {
    h = PlanHarness();
    await h.addDailyWindow(18 * 60, 20 * 60);
    task = await h.addTask('Essay', date: '2026-10-30', estimate: 120);
  });

  Future<Proposal> move(String date, [int minute = 1439]) async {
    await h.tasks.update(
      task.id,
      taskInput('Essay', date: date, minute: minute, estimate: 120),
    );
    return h.service.generate();
  }

  Set<String> afterDeadline(Proposal p) => {
    for (final w in p.result.warnings)
      if (w is sched.SessionAfterDeadline) w.sessionKey,
  };

  Set<(String, sched.PinnedConflictKind)> conflicts(Proposal p) => {
    for (final w in p.result.warnings)
      if (w is sched.PinnedConflict) (w.sessionKey, w.kind),
  };

  int proposedMinutes(Proposal p) => p.sessions.fold(
    0,
    (sum, s) => sum + (s.endUtcMs - s.startUtcMs) ~/ 60000,
  );

  int unscheduledMinutes(Proposal p) =>
      p.result.unscheduled.fold(0, (sum, u) => sum + u.minutes);

  bool noneEndsAfter(Proposal p, String date, int hour, int minute) =>
      p.sessions.every((s) => s.endUtcMs <= h.ms(date, hour, minute));

  test('sessions beyond the new, shorter horizon are replaced too', () async {
    // Nothing else holds the horizon open: it shrinks to today+6 (19 Oct),
    // and both old sessions lie beyond it.
    final a = await session('2026-10-22');
    final b = await session('2026-10-27');
    final before = await fullDump(h.db);

    final p = await move('2026-10-15');

    expect(
      await readAttention(h.db),
      contains(AttentionReason(AttentionKind.deadlineChanged, task.id)),
    );
    expect(afterDeadline(p), {a, b});
    expect(noneEndsAfter(p, '2026-10-15', 23, 59), isTrue);
    expect(proposedMinutes(p), 120);
    expect(unscheduledMinutes(p), 0);

    // Only the task edit wrote anything.
    final edited = await fullDump(h.db);
    expect(edited['study_sessions'], before['study_sessions']);

    await h.service.accept(p);
    final live = await h.liveSessions();
    expect(live.length, p.sessions.length);
    expect(live.every((s) => s.$3 <= h.ms('2026-10-15', 23, 59)), isTrue);
  });

  test('a pinned session after the new deadline is a conflict', () async {
    final pinned = await session('2026-10-22', pinned: true);
    final loose = await session('2026-10-16');

    final p = await move('2026-10-15');

    expect(conflicts(p), {(pinned, sched.PinnedConflictKind.afterDeadline)});
    expect(afterDeadline(p), {loose});
    // The pinned hour still counts as planned, so one hour is left to place.
    expect(proposedMinutes(p), 60);
    expect(noneEndsAfter(p, '2026-10-15', 23, 59), isTrue);
  });

  test(
    'moved to today: everything fits before midnight or is reported',
    () async {
      final s = await session('2026-10-20');
      final p = await move('2026-10-13');

      expect(afterDeadline(p), {s});
      expect(noneEndsAfter(p, '2026-10-13', 23, 59), isTrue);
      expect(proposedMinutes(p) + unscheduledMinutes(p), 120);
      // 50 min session, 10 min break, 50 min session fills 18:00-19:50; the
      // last 20 minutes go into 19:50-20:00 only if a piece that short is
      // allowed.
      expect(proposedMinutes(p), greaterThan(0));
    },
  );

  test(
    'moved before now: overdue, planned at once, no after-deadline flag',
    () async {
      await session('2026-10-20');
      final p = await move('2026-10-12');

      expect(
        p.result.warnings.whereType<sched.TaskOverdue>().map((w) => w.taskKey),
        [task.id],
      );
      // SCHEDULING_ALGORITHM §6: an overdue task has no deadline left to break.
      expect(afterDeadline(p), isEmpty);
      expect(proposedMinutes(p) + unscheduledMinutes(p), 120);
      expect(p.sessions.first.startUtcMs, h.ms('2026-10-13', 18));
    },
  );

  test(
    'one minute before a session ends flags it, at its end does not',
    () async {
      final s = await session('2026-10-15');

      expect(afterDeadline(await move('2026-10-15', 19 * 60)), isEmpty);
      expect(afterDeadline(await move('2026-10-15', 19 * 60 - 1)), {s});
    },
  );

  test('a time-of-day change alone regenerates before the new time', () async {
    await h.tasks.update(
      task.id,
      taskInput('Essay', date: '2026-10-13', estimate: 120),
    );
    await h.db.customStatement('DELETE FROM attention_reasons');
    final s = await session('2026-10-13', hour: 19);

    final p = await move('2026-10-13', 19 * 60);

    expect(await readAttention(h.db), [
      AttentionReason(AttentionKind.deadlineChanged, task.id),
    ]);
    expect(afterDeadline(p), {s});
    expect(noneEndsAfter(p, '2026-10-13', 19, 0), isTrue);
    expect(proposedMinutes(p) + unscheduledMinutes(p), 120);
    expect(unscheduledMinutes(p), greaterThan(0));
  });

  test('moved later: no flag and no conflict', () async {
    await session('2026-10-15');
    await session('2026-10-16', pinned: true);

    final p = await move('2026-11-05');

    expect(afterDeadline(p), isEmpty);
    expect(conflicts(p), isEmpty);
    expect(await readAttention(h.db), isNotEmpty);
  });
}
