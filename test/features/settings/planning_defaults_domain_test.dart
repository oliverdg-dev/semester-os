import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/settings/domain/planning_defaults.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../support/repo_harness.dart';

PlanningDefaults withEstimate(TaskType type, int minutes) =>
    PlanningDefaults.standard.copyWith(
      estimates: {...PlanningDefaults.standard.estimates, type: minutes},
    );

List<String> fieldsOf(PlanningDefaults d) => [
  for (final issue in d.validate()) issue.field,
];

void main() {
  group('PlanningDefaults ranges (AppLimits)', () {
    test('the standard values are valid and match the documented defaults', () {
      expect(PlanningDefaults.standard.validate(), isEmpty);
      expect(PlanningDefaults.standard.estimates, {
        TaskType.assignment: 120,
        TaskType.project: 360,
        TaskType.quiz: 90,
        TaskType.exam: 240,
        TaskType.reading: 60,
        TaskType.other: 60,
      });
      expect(PlanningDefaults.standard.weekStartDay, 1);
      expect(PlanningDefaults.standard.significantDiffPct, 25);
      expect(PlanningDefaults.standard.significantDiffMinutes, 30);
    });

    for (final type in TaskType.values) {
      test(
        '${type.name} estimate: 15 and 480 are valid, 14 and 481 are not',
        () {
          expect(
            withEstimate(type, AppLimits.defaultEstimateMinMinutes).validate(),
            isEmpty,
          );
          expect(
            withEstimate(type, AppLimits.defaultEstimateMaxMinutes).validate(),
            isEmpty,
          );
          final field = PlanningDefaults.estimateField(type);
          expect(
            fieldsOf(
              withEstimate(type, AppLimits.defaultEstimateMinMinutes - 1),
            ),
            [field],
          );
          expect(
            fieldsOf(
              withEstimate(type, AppLimits.defaultEstimateMaxMinutes + 1),
            ),
            [field],
          );
        },
      );
    }

    test('estimate field names are stable', () {
      expect(
        [for (final t in TaskType.values) PlanningDefaults.estimateField(t)],
        [
          'defaultEstimateAssignment',
          'defaultEstimateProject',
          'defaultEstimateQuiz',
          'defaultEstimateExam',
          'defaultEstimateReading',
          'defaultEstimateOther',
        ],
      );
    });

    test('significantDiffPct: 5 and 100 are valid, 4 and 101 are not', () {
      PlanningDefaults pct(int v) =>
          PlanningDefaults.standard.copyWith(significantDiffPct: v);
      expect(pct(5).validate(), isEmpty);
      expect(pct(100).validate(), isEmpty);
      expect(fieldsOf(pct(4)), [PlanningDefaults.significantDiffPctField]);
      expect(fieldsOf(pct(101)), [PlanningDefaults.significantDiffPctField]);
    });

    test('significantDiffMinutes: 5 and 240 are valid, 4 and 241 are not', () {
      PlanningDefaults min(int v) =>
          PlanningDefaults.standard.copyWith(significantDiffMinutes: v);
      expect(min(5).validate(), isEmpty);
      expect(min(240).validate(), isEmpty);
      expect(fieldsOf(min(4)), [PlanningDefaults.significantDiffMinutesField]);
      expect(fieldsOf(min(241)), [
        PlanningDefaults.significantDiffMinutesField,
      ]);
    });

    test('weekStartDay: all seven ISO weekdays are valid, 0 and 8 are not', () {
      for (var day = 1; day <= 7; day++) {
        expect(
          PlanningDefaults.standard.copyWith(weekStartDay: day).validate(),
          isEmpty,
          reason: 'weekday $day',
        );
      }
      for (final bad in [0, 8, -1]) {
        expect(
          fieldsOf(PlanningDefaults.standard.copyWith(weekStartDay: bad)),
          [PlanningDefaults.weekStartDayField],
          reason: 'weekday $bad',
        );
      }
    });

    test('every bad value is listed at once', () {
      final bad = PlanningDefaults.standard.copyWith(
        estimates: {
          ...PlanningDefaults.standard.estimates,
          TaskType.quiz: 14,
          TaskType.exam: 481,
        },
        weekStartDay: 9,
        significantDiffPct: 101,
        significantDiffMinutes: 4,
      );
      expect(fieldsOf(bad), [
        'defaultEstimateQuiz',
        'defaultEstimateExam',
        PlanningDefaults.weekStartDayField,
        PlanningDefaults.significantDiffPctField,
        PlanningDefaults.significantDiffMinutesField,
      ]);
    });

    test('a missing estimate is refused, not a crash', () {
      final partial = PlanningDefaults.standard.copyWith(
        estimates: {TaskType.assignment: 120},
      );
      expect(fieldsOf(partial), hasLength(5));
    });
  });

  group('SettingsRepository', () {
    test('a fresh database holds the standard defaults', () async {
      final h = RepoHarness();
      expect(await h.settings.planningDefaults(), PlanningDefaults.standard);
    });

    test('the standard values equal the settings column defaults', () async {
      final h = RepoHarness();
      final row = await h.db.customSelect('SELECT * FROM settings').getSingle();
      expect(row.read<int>('default_estimate_assignment'), 120);
      expect(row.read<int>('default_estimate_project'), 360);
      expect(row.read<int>('default_estimate_quiz'), 90);
      expect(row.read<int>('default_estimate_exam'), 240);
      expect(row.read<int>('default_estimate_reading'), 60);
      expect(row.read<int>('default_estimate_other'), 60);
      expect(row.read<int>('week_start_day'), 1);
      expect(row.read<int>('significant_diff_pct'), 25);
      expect(row.read<int>('significant_diff_minutes'), 30);
    });

    test('saved defaults round-trip, including the boundaries', () async {
      final h = RepoHarness();
      final lows = PlanningDefaults(
        estimates: {for (final t in TaskType.values) t: 15},
        weekStartDay: 7,
        significantDiffPct: 5,
        significantDiffMinutes: 5,
      );
      await h.settings.savePlanningDefaults(lows);
      expect(await h.settings.planningDefaults(), lows);
      final highs = PlanningDefaults(
        estimates: {for (final t in TaskType.values) t: 480},
        weekStartDay: 1,
        significantDiffPct: 100,
        significantDiffMinutes: 240,
      );
      await h.settings.savePlanningDefaults(highs);
      expect(await h.settings.planningDefaults(), highs);
    });

    test(
      'an out-of-range save is refused with every issue and writes nothing',
      () async {
        final h = RepoHarness();
        final bad = withEstimate(
          TaskType.exam,
          481,
        ).copyWith(significantDiffPct: 4);
        await expectLater(
          h.settings.savePlanningDefaults(bad),
          throwsA(
            isA<InvalidInputFailure>().having(
              (f) => [for (final i in f.issues) i.field],
              'fields',
              ['defaultEstimateExam', PlanningDefaults.significantDiffPctField],
            ),
          ),
        );
        expect(await h.settings.planningDefaults(), PlanningDefaults.standard);
      },
    );

    test('a planning-default write never bumps DataVersion', () async {
      final h = RepoHarness();
      Future<int> version() async =>
          (await h.db
                  .customSelect('SELECT value FROM data_version')
                  .getSingle())
              .read<int>('value');
      expect(await version(), 0);
      await h.settings.savePlanningDefaults(
        PlanningDefaults(
          estimates: {for (final t in TaskType.values) t: 200},
          weekStartDay: 3,
          significantDiffPct: 50,
          significantDiffMinutes: 60,
        ),
      );
      expect(await version(), 0, reason: 'no "plan needs attention"');
      // The control: a scheduling column does bump it, so the check can fail.
      await h.db.customStatement(
        'UPDATE settings SET daily_limit_minutes = 300',
      );
      expect(await version(), 1);
    });

    test('a failed write is SEM-DB-003 and leaves the old defaults', () async {
      final h = RepoHarness();
      await h.db.customStatement(
        'CREATE TRIGGER no_settings BEFORE UPDATE ON settings '
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );
      await expectLater(
        h.settings.savePlanningDefaults(withEstimate(TaskType.exam, 300)),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await h.settings.planningDefaults(), PlanningDefaults.standard);
    });

    test('watching emits the new defaults after a save', () async {
      final h = RepoHarness();
      final seen = <int>[];
      final sub = h.settings.watchPlanningDefaults().listen(
        (d) => seen.add(d.estimateFor(TaskType.assignment)),
      );
      await pumpEventQueue();
      await h.settings.savePlanningDefaults(
        withEstimate(TaskType.assignment, 200),
      );
      await pumpEventQueue();
      await sub.cancel();
      expect(seen, [120, 200]);
    });

    test(
      'a new task takes the saved default, existing tasks keep theirs',
      () async {
        final h = RepoHarness();
        final deadline = TaskInput.withDefaults(
          title: 'before',
          type: TaskType.assignment,
          deadline: _tomorrow,
        );
        final before = await h.tasks.create(deadline);
        expect(before.estimatedMinutes, 120);

        final saved = await h.settings.savePlanningDefaults(
          withEstimate(TaskType.assignment, 200),
        );
        final after = await h.tasks.create(
          TaskInput.withDefaults(
            title: 'after',
            type: TaskType.assignment,
            deadline: _tomorrow,
            defaults: saved,
          ),
        );
        expect(after.estimatedMinutes, 200);
        expect((await h.tasks.find(before.id))!.estimatedMinutes, 120);
      },
    );
  });
}

final _tomorrow = CivilDateTime.endOfDay(CivilDate.parse('2026-10-20'));
