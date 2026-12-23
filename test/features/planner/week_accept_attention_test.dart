import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/application/proposal_review.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/domain/proposal.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/builders.dart';
import '../../support/plan_harness.dart';

/// "Plan this week" leaves the sessions after its seven days, so Accept must
/// not hide the banner while one of them is past its deadline. "Now" is Tue
/// 2026-10-13, study time 18:00-20:00 every day, the week ends on the 19th.
void main() {
  late PlanHarness h;

  setUp(() async {
    h = PlanHarness();
    await h.addDailyWindow(18 * 60, 20 * 60);
  });

  ProviderContainer app() {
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

  Future<PlanAttention> attention(ProviderContainer c) async {
    c.listen(planAttentionProvider, (_, _) {});
    await pumpEventQueue(times: 100);
    return c.read(planAttentionProvider);
  }

  /// A task with two sessions on [sessions], its deadline then moved to
  /// [deadline].
  Future<Task> moved(
    String title, {
    required String sessions,
    required String deadline,
    bool pinned = false,
  }) async {
    final task = await h.addTask(title, date: '2026-10-30');
    await h.addSession(task.id, sessions, 18, 0, pinned: pinned);
    await h.addSession(task.id, sessions, 19, 0, pinned: pinned);
    await h.tasks.update(
      task.id,
      taskInput(title, date: deadline, estimate: 120),
    );
    return task;
  }

  Future<Proposal> review(ProviderContainer c, {required bool week}) async {
    await c.read(proposalReviewProvider.notifier).generate(thisWeek: week);
    return c.read(proposalReviewProvider).proposal!;
  }

  Future<void> accept(ProviderContainer c) async {
    expect(await c.read(proposalReviewProvider.notifier).accept(), isTrue);
    await pumpEventQueue(times: 100);
  }

  AttentionReason past(Task t) =>
      AttentionReason(AttentionKind.deadlineChanged, t.id);

  for (final (deadline, sessions) in [
    ('2026-10-16', '2026-10-22'),
    ('2026-10-21', '2026-10-25'),
  ]) {
    test(
      'sessions on $sessions past a deadline moved to $deadline keep the banner',
      () async {
        final task = await moved('a', sessions: sessions, deadline: deadline);
        final c = app();
        expect((await attention(c)).needsAttention, isTrue);

        final week = await review(c, week: true);
        expect(week.sessions, isEmpty);
        expect(
          week.result.warnings.whereType<sched.SessionAfterDeadline>(),
          hasLength(2),
        );
        await accept(c);

        expect(c.read(planAttentionProvider).reasons, [past(task)]);
        expect(await readAttention(h.db), [past(task)]);
        expect((await attention(app())).reasons, [past(task)]);

        final full = await review(c, week: false);
        expect(
          full.sessions.fold(
            0,
            (s, x) => s + (x.endUtcMs - x.startUtcMs) ~/ 60000,
          ),
          120,
        );
        expect(
          full.sessions.every((s) => s.endUtcMs <= h.ms(deadline, 23, 59)),
          isTrue,
        );
        await accept(c);
        expect(c.read(planAttentionProvider).needsAttention, isFalse);
        expect(await readAttention(h.db), isEmpty);
      },
    );
  }

  test('pinned sessions past the deadline do not keep it', () async {
    await moved(
      'a',
      sessions: '2026-10-22',
      deadline: '2026-10-16',
      pinned: true,
    );
    final c = app();
    await attention(c);
    await review(c, week: true);
    await accept(c);
    expect(c.read(planAttentionProvider).needsAttention, isFalse);
    expect(await readAttention(h.db), isEmpty);
  });

  test('only the affected one of two tasks is named', () async {
    final late = await moved(
      'late',
      sessions: '2026-10-22',
      deadline: '2026-10-16',
    );
    await moved('fine', sessions: '2026-10-25', deadline: '2026-10-28');
    final c = app();
    await attention(c);
    await review(c, week: true);
    await accept(c);
    expect(c.read(planAttentionProvider).reasons, [past(late)]);
    expect(await readAttention(h.db), [past(late)]);
  });

  test('with nothing past a deadline a week plan clears it', () async {
    await moved('a', sessions: '2026-10-22', deadline: '2026-10-28');
    final c = app();
    expect((await attention(c)).needsAttention, isTrue);
    await review(c, week: true);
    await accept(c);
    expect(c.read(planAttentionProvider).needsAttention, isFalse);
    expect(await readAttention(h.db), isEmpty);
  });

  test('a rolled back Accept leaves the reasons as they were', () async {
    await moved('a', sessions: '2026-10-22', deadline: '2026-10-16');
    final c = app();
    final before = await attention(c);
    await review(c, week: true);
    await h.db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON attention_reasons '
      "WHEN NEW.kind = 'deadlineChanged' "
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    final dump = await fullDump(h.db);
    await expectLater(
      c.read(proposalReviewProvider.notifier).accept(),
      throwsA(isA<DatabaseWriteFailure>()),
    );
    await pumpEventQueue(times: 100);
    expect(await fullDump(h.db), dump);
    expect(c.read(planAttentionProvider), before);
  });

  test('a reason raised while Accept is read back is not lost', () async {
    await moved('a', sessions: '2026-10-22', deadline: '2026-10-28');
    final c = app();
    await attention(c);
    // Subscribed after the notifier: runs while its read is pending.
    final sub = c.read(planServiceProvider).accepted.listen((_) {
      c
          .read(planAttentionProvider.notifier)
          .raise(AttentionKind.effortDifference, 'x');
    });
    addTearDown(sub.cancel);
    await review(c, week: true);
    await accept(c);
    expect(c.read(planAttentionProvider).reasons, [
      const AttentionReason(AttentionKind.effortDifference, 'x'),
    ]);
  });

  test('a failed read after Accept keeps the banner', () async {
    await moved('a', sessions: '2026-10-22', deadline: '2026-10-28');
    final c = app();
    // Subscribed before the notifier: breaks the table ahead of its read.
    final sub = c.read(planServiceProvider).accepted.listen((_) {
      h.db.customStatement('ALTER TABLE attention_reasons RENAME TO gone');
    });
    addTearDown(sub.cancel);
    final before = await attention(c);
    await review(c, week: true);
    await accept(c);
    expect(c.read(planAttentionProvider), before);
    expect(before.needsAttention, isTrue);
  });

  test(
    'an overdue task a shorter plan leaves behind raises no banner',
    () async {
      h = PlanHarness();
      await h.addDailyWindow(18 * 60, 19 * 60);
      await h.addTask('late', date: '2026-10-12', estimate: 900);
      await h.addTask('small', date: '2026-10-30', estimate: 60);
      final c = app();
      await attention(c);
      for (var i = 0; i < 2; i++) {
        await review(c, week: false);
        await accept(c);
        expect(c.read(planAttentionProvider).needsAttention, isFalse);
      }
      await review(c, week: true);
      await accept(c);
      expect(c.read(planAttentionProvider).needsAttention, isFalse);
      expect(await readAttention(h.db), isEmpty);
    },
  );

  test('a deadline moved to before now keeps the banner each week', () async {
    final task = await moved(
      'a',
      sessions: '2026-10-22',
      deadline: '2026-10-12',
    );
    final c = app();
    await attention(c);
    for (var i = 0; i < 2; i++) {
      await review(c, week: true);
      await accept(c);
      expect(c.read(planAttentionProvider).reasons, [past(task)]);
      expect(await readAttention(h.db), [past(task)]);
    }
  });

  test('the sessions an Accept just inserted do not keep it', () async {
    await moved('a', sessions: '2026-10-22', deadline: '2026-10-12');
    final c = app();
    await attention(c);
    // Overdue: every newly placed session is past the deadline.
    expect((await review(c, week: false)).sessions, isNotEmpty);
    await accept(c);
    expect(c.read(planAttentionProvider).needsAttention, isFalse);
    expect(await readAttention(h.db), isEmpty);
  });

  for (final (name, minute, kept) in [
    ('ending exactly at the deadline is not past it', 19 * 60, false),
    ('straddling the deadline is past it', 18 * 60 + 30, true),
  ]) {
    test('a session $name', () async {
      final task = await h.addTask('a', date: '2026-10-22', minute: minute);
      await h.addSession(task.id, '2026-10-22', 18, 0);
      final c = app();
      await attention(c);
      await review(c, week: true);
      await accept(c);
      expect(await readAttention(h.db), kept ? [past(task)] : isEmpty);
    });
  }

  test('a task due exactly now with a session after it keeps it', () async {
    // "Now" is 15:00 Manila on the 13th; the deadline was never moved.
    final task = await h.addTask('a', date: '2026-10-13', minute: 15 * 60);
    await h.addSession(task.id, '2026-10-22', 18, 0);
    final c = app();
    await attention(c);
    await review(c, week: true);
    await accept(c);
    expect(await readAttention(h.db), [past(task)]);
  });

  test('an overdue task with only "edited" stored ends with none', () async {
    final task = await h.addTask('a', date: '2026-10-12');
    await h.addSession(task.id, '2026-10-22', 18, 0);
    final edited = AttentionReason(AttentionKind.taskEdited, task.id);
    await clearAttention(h.db);
    await recordAttention(h.db, [edited]);
    final c = app();
    expect((await attention(c)).reasons, [edited]);
    expect(await readAttention(h.db), [edited]);
    await review(c, week: true);
    await accept(c);
    expect(await readAttention(h.db), isEmpty);
  });

  test('a completed task does not keep it', () async {
    final task = await moved(
      'a',
      sessions: '2026-10-22',
      deadline: '2026-10-16',
    );
    await h.tasks.complete(task.id);
    expect(await h.liveSessions(), hasLength(2));
    final c = app();
    await attention(c);
    await review(c, week: true);
    await accept(c);
    expect(await readAttention(h.db), isEmpty);
  });

  test('a session that began before the plan does not keep it', () async {
    // 14:30 to 15:30 around "now" (15:00 Manila), due 15:10: already begun by
    // the clock, so not something a new plan could have replaced.
    final task = await h.addTask('a', date: '2026-10-13', minute: 15 * 60 + 10);
    await h.addSession(task.id, '2026-10-13', 14, 30);
    final c = app();
    await attention(c);
    await review(c, week: true);
    await accept(c);
    expect(await readAttention(h.db), isEmpty);
  });

  test('a session that ended before Accept is not raised after it', () async {
    final task = await h.addTask('a', date: '2026-10-30');
    await h.addSession(task.id, '2026-10-13', 16, 0);
    final c = app();
    await attention(c);
    h.setLocalNow('2026-10-13', 17, 30); // no recompute noticed the end
    await review(c, week: false);
    await accept(c);
    await c.read(planAttentionProvider.notifier).evaluateMissed();
    expect(c.read(planAttentionProvider).needsAttention, isFalse);
  });
}
