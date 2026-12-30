import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../fixtures/seed_semester.dart';
import '../support/repo_harness.dart';

/// Everything a screen or insight can ask the repositories, gathered so one
/// assertion covers "deleted rows disappear from every list and query".
Future<Map<String, Object?>> everyQuery(RepoHarness h) async {
  final summaries = await h.subjects.summaries();
  final items = await h.tasks.listAll();
  return {
    'subjects': summaries.map((s) => s.subject.id).toList(),
    'tasks': items.map((i) => i.task.id).toList(),
    'taskCounts': {for (final s in summaries) s.subject.id: s.taskCount},
    'openCounts': {for (final s in summaries) s.subject.id: s.openTaskCount},
    'nextDeadlines': {
      for (final s in summaries) s.subject.id: s.nextDeadline?.toString(),
    },
    'findSubjects': [
      for (final s in summaries) (await h.subjects.find(s.subject.id)) != null,
    ],
    'findTasks': [
      for (final i in items) (await h.tasks.find(i.task.id)) != null,
    ],
    'subjectTaskCounts': [
      for (final s in summaries) await h.subjects.taskCount(s.subject.id),
    ],
    'impacts': [
      for (final i in items)
        (await h.tasks.deletionImpact(i.task.id)).sessionCount,
    ],
  };
}

void main() {
  test('tombstones in the seed are invisible to every query', () async {
    final h = RepoHarness();
    await SeedSemester.load(h.db);
    final all = await everyQuery(h);
    expect(all['tasks'], isNot(contains(SeedSemester.oldLabReport)));
    expect(all['tasks'], hasLength(SeedFacts.liveTasks));
    // Psychology owns the deleted "Old lab report"; its count excludes it.
    expect(
      (all['taskCounts']! as Map)[SeedSemester.psychology],
      SeedFacts.tasksBySubject['Intro to Psychology'],
    );
    expect(await h.tasks.find(SeedSemester.oldLabReport), isNull);
    expect(
      (await h.tasks.deletionImpact(SeedSemester.oldLabReport)).sessionCount,
      0,
    );
  });

  test('deleting a task removes it from every query; Undo puts every query '
      'back exactly', () async {
    final h = RepoHarness();
    await SeedSemester.load(h.db);
    final before = await everyQuery(h);

    final token = await h.tasks.delete(SeedSemester.midterm);
    final during = await everyQuery(h);
    expect(during['tasks'], isNot(contains(SeedSemester.midterm)));
    expect(during, isNot(before));
    // Calculus lost its exam: count 2, and the next deadline moved on.
    expect((during['taskCounts']! as Map)[SeedSemester.calculus], 2);
    expect(
      (during['nextDeadlines']! as Map)[SeedSemester.calculus],
      '2026-10-14T23:59',
    );

    await token.undo();
    expect(await everyQuery(h), before);
  });

  test('deleting a subject (both ways) removes it from every query; Undo '
      'puts every query back', () async {
    for (final fate in SubjectTasksFate.values) {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      final before = await everyQuery(h);
      final token = await h.subjects.delete(SeedSemester.software, tasks: fate);
      final during = await everyQuery(h);
      expect(during['subjects'], isNot(contains(SeedSemester.software)));
      expect(
        (during['tasks']! as List).contains(SeedSemester.teamProject),
        fate == SubjectTasksFate.keep,
        reason: fate.name,
      );
      await token.undo();
      expect(await everyQuery(h), before, reason: fate.name);
    }
  });

  test('deleting every subject and task leaves every list empty', () async {
    final h = RepoHarness();
    await SeedSemester.load(h.db);
    for (final s in await h.subjects.summaries()) {
      await h.subjects.delete(s.subject.id, tasks: SubjectTasksFate.deleteToo);
    }
    for (final item in await h.tasks.listAll()) {
      await h.tasks.delete(item.task.id);
    }
    final all = await everyQuery(h);
    for (final entry in all.entries) {
      expect(
        entry.value,
        anyOf(
          isEmpty,
          isA<Map<Object?, Object?>>().having((m) => m.isEmpty, 'empty', true),
        ),
        reason: entry.key,
      );
    }
    expect(await liveCount(h.db, 'milestones'), 0);
    expect(await liveCount(h.db, 'study_sessions'), 0);
    // Nothing was physically removed.
    expect(
      (await h.db.customSelect('SELECT COUNT(*) AS n FROM tasks').getSingle())
          .read<int>('n'),
      13,
    );
    expect(SessionStatus.values, isNotEmpty);
  });
}
