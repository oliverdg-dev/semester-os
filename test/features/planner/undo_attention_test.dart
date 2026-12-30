import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/tasks/domain/task.dart';

import '../../support/plan_harness.dart';

/// Undo of a task delete and "Your plan needs attention" (ARCHITECTURE §8):
/// the task counts as added again, whatever its sessions, so no restored
/// session can overlap a newer one without the banner.
void main() {
  late PlanHarness h;
  late Task task;

  setUp(() async {
    h = PlanHarness(now: '2026-10-14 02:00'); // 10:00 Manila
    addTearDown(h.db.close);
    task = await h.addTask('Essay', estimate: 600);
    await h.addDailyWindow(9 * 60, 21 * 60);
  });

  Future<List<AttentionReason>> reasons() => readAttention(h.db);

  Future<void> answered() => clearAttention(h.db);

  final added = isA<AttentionReason>().having(
    (r) => r.kind,
    'kind',
    AttentionKind.taskCreated,
  );

  test('planned sessions ahead: recorded once, also undone twice', () async {
    await h.addSession(task.id, '2026-10-15', 11, 0);
    await h.addSession(task.id, '2026-10-16', 11, 0);
    await answered();
    final token = await h.tasks.delete(task.id);
    await answered();
    await token.undo();
    await token.undo();
    expect(await reasons(), [added]);
  });

  for (final (name, date) in [
    ('no session', null),
    ('only a past one', '2026-10-13'),
  ]) {
    test('$name: still recorded, as for any task that appears', () async {
      if (date != null) await h.addSession(task.id, date, 11, 0);
      final token = await h.tasks.delete(task.id);
      await answered();
      await token.undo();
      expect(await reasons(), [added]);
    });
  }

  test('a session made in the freed time, a plan accepted since: Undo keeps '
      'both and records it', () async {
    final old = await h.addSession(task.id, '2026-10-15', 11, 0);
    final token = await h.tasks.delete(task.id);
    final other = await h.addTask('Lab', estimate: 60);
    final newer = await h.addSession(other.id, '2026-10-15', 11, 0);
    await answered(); // as after an Accept
    await token.undo();

    final all = await h.sessions.listAll();
    expect(
      {for (final StudySession s in all) s.id},
      {old.id, newer.id},
      reason: 'nothing is lost',
    );
    expect(await reasons(), [added]);
  });

  test('a subject with its tasks: Undo records each task again', () async {
    final subject = await h.subjects.create(
      const SubjectInput(name: 'Bio', colorIndex: 0),
    );
    final lab = await h.addTask('Lab', subjectId: subject.id);
    await h.addSession(lab.id, '2026-10-15', 11, 0);
    final token = await h.subjects.delete(
      subject.id,
      tasks: SubjectTasksFate.deleteToo,
    );
    await answered();
    await token.undo();
    expect(await reasons(), [added]);
  });

  test('a subject whose tasks were kept changes no plan', () async {
    final subject = await h.subjects.create(
      const SubjectInput(name: 'Bio', colorIndex: 0),
    );
    await h.addTask('Lab', subjectId: subject.id);
    await answered();
    final token = await h.subjects.delete(subject.id);
    await token.undo();
    expect(await reasons(), isEmpty);
  });
}
