import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/features/insights/application/insights_providers.dart';
import 'package:semester_os/features/insights/data/calibration_repository.dart';
import 'package:semester_os/features/insights/domain/estimate_calibration.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/settings/data/settings_repository.dart';
import 'package:semester_os/features/settings/domain/planning_defaults.dart';
import 'package:semester_os/features/tasks/data/task_repository.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../support/plan_harness.dart';

const _quiz = TaskType.quiz;

TaskListItem item(
  String id, {
  int estimate = 80,
  int tracked = 120,
  DateTime? completedAt,
  bool open = false,
  TaskType type = _quiz,
}) => TaskListItem(
  task: Task(
    id: id,
    subjectId: null,
    title: id,
    description: null,
    type: type,
    deadline: CivilDateTime(CivilDate.parse('2026-10-30'), 1439),
    estimatedMinutes: estimate,
    priority: TaskPriority.medium,
    gradeWeightPct: null,
    status: open ? TaskStatus.incomplete : TaskStatus.completed,
    completedAt: open ? null : completedAt ?? DateTime.utc(2026, 10, 10),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  ),
  subject: null,
  trackedMinutes: tracked,
);

/// [n] completed quizzes, estimate 80, tracked 120 (ratio 1.5).
List<TaskListItem> quizzes(int n) => [for (var i = 0; i < n; i++) item('q$i')];

CalibrationSuggestion? suggest(
  List<TaskListItem> items, {
  int current = 90,
  CalibrationState state = const CalibrationState(),
}) => calibrationSuggestion(
  _quiz,
  items,
  defaults: PlanningDefaults.standard.copyWith(
    estimates: {...PlanningDefaults.standard.estimates, _quiz: current},
  ),
  state: state,
);

void main() {
  group('the rule', () {
    test('0 and 2 qualifying tasks suggest nothing; 3 and 10 do', () {
      expect(suggest(const []), isNull);
      expect(suggest(quizzes(2)), isNull);
      expect((suggest(quizzes(3))!.suggestedMinutes), 135);
      final ten = suggest(quizzes(10))!;
      expect(
        (ten.suggestedMinutes, ten.qualifyingCount, ten.currentMinutes),
        (135, 10, 90),
      );
    });

    test('zero-tracked, open, reopened and other types do not qualify', () {
      final others = [
        item('zero', tracked: 0),
        item('open', open: true, tracked: 500),
        item('exam', type: TaskType.exam, tracked: 500),
      ];
      expect(suggest([...quizzes(2), ...others]), isNull);
      expect(suggest([...quizzes(3), ...others])!.suggestedMinutes, 135);
    });

    test('completed before or exactly at the last apply is excluded', () {
      final applied = DateTime.utc(2026, 10, 10);
      final state = CalibrationState(
        lastAppliedAtMs: applied.millisecondsSinceEpoch,
      );
      List<TaskListItem> at(Duration offset) => [
        for (var i = 0; i < 3; i++)
          item('q$i', completedAt: applied.add(offset)),
      ];
      expect(
        suggest(at(const Duration(milliseconds: -1)), state: state),
        isNull,
      );
      expect(suggest(at(Duration.zero), state: state), isNull);
      expect(
        suggest(at(const Duration(milliseconds: 1)), state: state),
        isNotNull,
      );
    });

    test('nearest 5, halves up', () {
      // Estimates 240 in all; current 120 gives tracked / 2.
      CalibrationSuggestion? of(int tracked) => suggest([
        item('a', tracked: tracked - 160),
        item('b', tracked: 80),
        item('c', tracked: 80),
      ], current: 120);
      expect(of(245)!.suggestedMinutes, 125); // 122.5
      expect(of(244), isNull); // 122 is 120, the current default
      expect(of(234)!.suggestedMinutes, 115); // 117
      expect(of(235), isNull); // 117.5 is 120
      expect(of(255)!.suggestedMinutes, 130); // 127.5
    });

    test(
      'clamped to 15..480; a clamp onto the current default is no offer',
      () {
        final fast = [
          for (var i = 0; i < 3; i++) item('q$i', estimate: 1000, tracked: 1),
        ];
        final slow = [
          for (var i = 0; i < 3; i++) item('q$i', estimate: 1, tracked: 1000),
        ];
        expect(suggest(fast)!.suggestedMinutes, 15);
        expect(suggest(slow)!.suggestedMinutes, 480);
        expect(suggest(fast, current: 15), isNull);
        expect(suggest(slow, current: 480), isNull);
      },
    );

    test('dismissed at 3: hidden at 5, back at 6', () {
      const state = CalibrationState(dismissedAtCount: 3);
      expect(suggest(quizzes(3), state: state), isNull);
      expect(suggest(quizzes(5), state: state), isNull);
      expect(suggest(quizzes(6), state: state), isNotNull);
    });

    test('one suggestion per type, in type order', () {
      expect(
        calibrationSuggestions(
          [
            ...quizzes(3),
            for (var i = 0; i < 3; i++) item('a$i', type: TaskType.assignment),
          ],
          defaults: PlanningDefaults.standard,
          states: const {},
        ).map((s) => s.type),
        [TaskType.assignment, _quiz],
      );
    });
  });

  group('repository', () {
    late PlanHarness h;
    late CalibrationRepository repo;

    CalibrationRepository over(PlanHarness h) => CalibrationRepository(
      h.db,
      clock: h.clock,
      tasks: h.tasks,
      settings: h.settings,
    );

    Future<void> completed(
      PlanHarness h,
      String title, {
      int studied = 120,
    }) async {
      final task = await h.addTask(title, type: _quiz, estimate: 80);
      await h.addSession(
        task.id,
        '2026-10-12',
        18,
        0,
        status: SessionStatus.completed,
        actualMinutes: studied,
      );
      await h.tasks.complete(task.id);
    }

    Future<List<CalibrationSuggestion>> shown(PlanHarness h) async =>
        calibrationSuggestions(
          await h.tasks.listAll(),
          defaults: await h.settings.planningDefaults(),
          states: await over(h).watch().first,
        );

    setUp(() async {
      h = PlanHarness();
      repo = over(h);
      for (var i = 0; i < 3; i++) {
        await completed(h, 'q$i');
      }
      await h.db.customStatement('DELETE FROM attention_reasons');
    });

    test('apply sets the default, remembers it, clears the dismissal and touches nothing else', () async {
      final s = (await shown(h)).single;
      await repo.dismiss(s);
      expect(await shown(h), isEmpty);
      // An older dismissal that no longer hides it.
      await h.db.customStatement(
        'UPDATE estimate_calibration SET dismissed_at_qualifying_count = 0',
      );
      final before = await fullDump(h.db);

      expect(await repo.apply(s), isTrue);

      final after = await fullDump(h.db);
      expect((await h.settings.planningDefaults()).estimateFor(_quiz), 135);
      expect(after['estimate_calibration'], [
        {
          'task_type': 'quiz',
          'last_applied_at': h.now.millisecondsSinceEpoch,
          'dismissed_at_qualifying_count': null,
        },
      ]);
      expect(after['tasks'], before['tasks']);
      expect(after['study_sessions'], before['study_sessions']);
      expect(after['data_version'], before['data_version']);
      expect(await readAttention(h.db), isEmpty);
      // The three used tasks no longer qualify.
      expect(await shown(h), isEmpty);
    });

    test(
      'dismiss keeps lastAppliedAt, writes no version, returns at +3',
      () async {
        expect(await repo.apply((await shown(h)).single), isTrue);
        final applied = h.now.millisecondsSinceEpoch;
        h.advance(const Duration(minutes: 1));
        for (var i = 3; i < 6; i++) {
          await completed(h, 'q$i', studied: 200);
        }
        final s = (await shown(h)).single;
        final version = await dataVersionOf(h.db);
        await repo.dismiss(s);
        expect(await dataVersionOf(h.db), version);
        final row = (await repo.watch().first)[_quiz]!;
        expect((row.lastAppliedAtMs, row.dismissedAtCount), (applied, 3));
        for (var i = 6; i < 8; i++) {
          await completed(h, 'q$i', studied: 200);
        }
        expect(await shown(h), isEmpty);
        await completed(h, 'q8', studied: 200);
        expect((await shown(h)).single.qualifyingCount, 6);
      },
    );

    test('a stale apply writes nothing', () async {
      final s = (await shown(h)).single;
      await completed(h, 'q3', studied: 480);
      final before = await fullDump(h.db);
      expect(await repo.apply(s), isFalse);
      expect(await fullDump(h.db), before);
    });

    test('data that changed but gives the same number still applies', () async {
      final s = (await shown(h)).single;
      await completed(h, 'q3');
      expect(await repo.apply(s), isTrue);
    });

    test('a failure part way rolls back the default too', () async {
      final s = (await shown(h)).single;
      await h.db.customStatement(
        'CREATE TRIGGER boom BEFORE INSERT ON estimate_calibration '
        "BEGIN SELECT RAISE(ABORT, 'boom'); END",
      );
      final before = await fullDump(h.db);
      await expectLater(repo.apply(s), throwsA(isA<DatabaseWriteFailure>()));
      expect(await fullDump(h.db), before);
    });

    test('the provider follows apply and dismiss', () async {
      final c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(h.db),
          clockProvider.overrideWithValue(h.clock),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(calibrationSuggestionsProvider, (_, _) {});
      await pumpEventQueue(times: 100);
      expect(sub.read().requireValue.single.suggestedMinutes, 135);
      await c
          .read(calibrationRepositoryProvider)
          .dismiss(sub.read().requireValue.single);
      await pumpEventQueue(times: 100);
      expect(sub.read().requireValue, isEmpty);
    });
  });

  test('survives reopening a real file', () async {
    final dir = Directory.systemTemp.createTempSync('calib');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');
    final clock = Clock.fixed(DateTime.utc(2026, 10, 13));
    CalibrationRepository over(AppDatabase db) => CalibrationRepository(
      db,
      clock: clock,
      tasks: TaskRepository(db, clock: clock),
      settings: SettingsRepository(db, clock: clock),
    );

    final first = AppDatabase.file(file);
    await over(first).dismiss(
      const CalibrationSuggestion(
        type: _quiz,
        currentMinutes: 90,
        suggestedMinutes: 135,
        qualifyingCount: 4,
        tookLonger: true,
      ),
    );
    await first.close();

    final second = AppDatabase.file(file);
    addTearDown(second.close);
    final states = await over(second).watch().first;
    expect(states[_quiz]!.dismissedAtCount, 4);
    expect(states[_quiz]!.lastAppliedAtMs, isNull);
  });
}
