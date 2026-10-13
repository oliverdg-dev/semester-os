import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../support/repo_harness.dart';
import 'seed_semester.dart';

final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

Future<int> count(AppDatabase db, String sql) async =>
    (await db.customSelect(sql).getSingle()).read<int>('n');

void main() {
  test('the seed has the documented size and mix', () async {
    final h = RepoHarness();
    await SeedSemester.load(h.db);
    expect(await liveCount(h.db, 'subjects'), SeedFacts.subjects);
    expect(await liveCount(h.db, 'tasks'), SeedFacts.liveTasks);
    expect(await liveCount(h.db, 'milestones'), SeedFacts.liveMilestones);
    expect(await liveCount(h.db, 'study_sessions'), SeedFacts.liveSessions);
    expect(
      await count(
        h.db,
        'SELECT COUNT(*) AS n FROM tasks WHERE deleted_at IS NOT NULL',
      ),
      SeedFacts.deletedTasks,
    );
    expect(
      await count(
        h.db,
        'SELECT COUNT(*) AS n FROM milestones WHERE deleted_at IS NOT NULL',
      ),
      SeedFacts.deletedMilestones,
    );
    expect(
      await count(
        h.db,
        'SELECT COUNT(*) AS n FROM study_sessions WHERE deleted_at IS NOT NULL',
      ),
      SeedFacts.deletedSessions,
    );

    final live = await h.tasks.listAll();
    expect(
      live.where((i) => i.task.isCompleted),
      hasLength(SeedFacts.completedTasks),
    );
    expect(
      live.where((i) => !i.task.isCompleted),
      hasLength(SeedFacts.openTasks),
    );
    expect(live.map((i) => i.task.type).toSet(), TaskType.values.toSet());
    expect(
      live.map((i) => i.task.priority).toSet(),
      TaskPriority.values.toSet(),
    );
    expect(live.where((i) => i.subject == null).map((i) => i.task.title), [
      'Renew library card',
    ]);
    final statuses =
        (await h.db
                .customSelect('SELECT DISTINCT status FROM study_sessions')
                .get())
            .map((r) => r.read<String>('status'))
            .toSet();
    expect(statuses, {'planned', 'completed', 'skipped'});
  });

  test('ids are fixed UUID v4 values', () async {
    final h = RepoHarness();
    await SeedSemester.load(h.db);
    for (final table in ['subjects', 'tasks', 'milestones', 'study_sessions']) {
      final ids = (await h.db.customSelect('SELECT id FROM $table').get()).map(
        (r) => r.read<String>('id'),
      );
      for (final id in ids) {
        expect(id, matches(_uuidV4), reason: '$table $id');
      }
    }
  });

  test('loading is deterministic: two databases hold identical rows, '
      'timestamps included', () async {
    final a = RepoHarness();
    final b = RepoHarness(now: DateTime.utc(2030, 1, 1));
    await SeedSemester.load(a.db);
    await SeedSemester.load(b.db);
    // dumpData drops updated_at and deleted_at, so compare those too.
    Future<List<Object?>> stamps(AppDatabase db) async => [
      for (final table in ['subjects', 'tasks', 'milestones', 'study_sessions'])
        ...(await db
                .customSelect(
                  'SELECT id, created_at, updated_at, deleted_at '
                  'FROM $table ORDER BY id',
                )
                .get())
            .map((r) => r.data),
    ];
    expect(await dumpData(a.db), await dumpData(b.db));
    expect(
      await stamps(a.db),
      await stamps(b.db),
      reason: 'the seed uses its own now, not the clock',
    );
    expect(
      (await stamps(a.db)).whereType<Map<String, Object?>>().every(
        (m) => m['created_at'] == SeedSemester.now.millisecondsSinceEpoch,
      ),
      isTrue,
    );
  });

  test('loading twice fails and leaves the first load untouched', () async {
    final h = RepoHarness();
    await SeedSemester.load(h.db);
    final before = await dumpData(h.db);
    await expectLater(SeedSemester.load(h.db), throwsA(anything));
    expect(await dumpData(h.db), before);
  });

  test('the seed "now" is Monday 12 October 2026, 09:00 in Manila', () {
    expect(SeedSemester.now, DateTime.utc(2026, 10, 12, 1));
    expect(
      SeedSemester.now.add(const Duration(hours: 8)).weekday,
      DateTime.monday,
    );
  });

  test(
    'every seeded task satisfies the scheduling-relevant invariants',
    () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      for (final item in await h.tasks.listAll()) {
        final t = item.task;
        expect(t.isCompleted, t.completedAt != null, reason: t.title);
        expect(
          t.status,
          t.isCompleted ? TaskStatus.completed : TaskStatus.incomplete,
        );
      }
      final subjects = await h.subjects.summaries();
      expect(
        subjects.map((s) => s.subject.colorIndex).toSet(),
        hasLength(subjects.length),
        reason: 'each subject has its own color',
      );
      expect(
        subjects.map((s) => s.subject.courseCode),
        everyElement(isNotNull),
      );
      expect(nextColorIndex(subjects.map((s) => s.subject.colorIndex)), 4);
      expect(
        await count(
          h.db,
          'SELECT COUNT(*) AS n FROM tasks WHERE description IS NOT NULL',
        ),
        1,
      );
      expect(
        (await h.db
                .customSelect(
                  'SELECT COUNT(*) AS n FROM tasks WHERE id = ?',
                  variables: [Variable.withString(SeedSemester.midterm)],
                )
                .getSingle())
            .read<int>('n'),
        1,
      );
    },
  );
}
