import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';
import 'package:semester_os/features/planner/domain/proposal.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/plan_harness.dart';

/// The rows of the SCHEDULING_ALGORITHM §7 table: key -> default cell.
Map<String, String> _documentedDefaults() {
  final lines = File('docs/SCHEDULING_ALGORITHM.md').readAsLinesSync();
  final start = lines.indexWhere((l) => l.startsWith('## 7. Configuration'));
  expect(start, isNonNegative, reason: 'section 7 exists');
  final rows = <String, String>{};
  for (final line in lines.skip(start + 1)) {
    if (line.startsWith('## ')) break;
    final cells = line.split('|').map((c) => c.trim()).toList();
    if (cells.length >= 4 && cells[1].startsWith('`')) {
      rows[cells[1].replaceAll('`', '')] = cells[2];
    }
  }
  return rows;
}

/// "low 0.25, medium 0.5, high 1.0" -> {low: 0.25, ...}
Map<String, double> _pairs(String cell) => {
  for (final part in cell.split(','))
    part.trim().split(' ').first: double.parse(part.trim().split(' ').last),
};

/// Names of the `final` fields declared in [className] of a Dart source file.
List<String> _fieldNames(String path, String className) {
  final source = File(path).readAsStringSync();
  final start = source.indexOf('class $className');
  final body = source.substring(start);
  final end = body.indexOf('\n}\n');
  return [
    for (final m in RegExp(
      r'^  final [\w<>, ?]+ (\w+);',
      multiLine: true,
    ).allMatches(body.substring(0, end)))
      m.group(1)!,
  ];
}

void main() {
  late PlanHarness h;
  late ProviderContainer container;
  late List<sched.SchedulerInput> inputs;

  setUp(() {
    h = PlanHarness();
    inputs = [];
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(h.db),
        clockProvider.overrideWithValue(h.clock),
        zoneConverterProvider.overrideWithValue(h.zone),
        schedulerRunnerProvider.overrideWithValue((input) async {
          inputs.add(input);
          return sched.plan(input);
        }),
      ],
    );
    addTearDown(container.dispose);
  });

  group('SchedulerConfig handed to the engine', () {
    test('every documented default (SCHEDULING_ALGORITHM §7) is what the planner passes', () async {
      await h.addDailyWindow(16 * 60, 20 * 60);
      await h.addTask('Essay');
      await container.read(planServiceProvider).generate();
      final config = inputs.single.config;
      final doc = _documentedDefaults();

      expect(config.weights.urgency, double.parse(doc['weights.urgency']!));
      expect(config.weights.priority, double.parse(doc['weights.priority']!));
      expect(
        config.weights.importance,
        double.parse(doc['weights.importance']!),
      );
      expect(config.weights.pressure, double.parse(doc['weights.pressure']!));

      final priorities = _pairs(doc['priorityValues']!);
      for (final p in sched.TaskPriority.values) {
        expect(config.priorityValue(p), priorities[p.name], reason: p.name);
      }
      expect(config.priorityValues, hasLength(priorities.length));

      final importance = _pairs(doc['typeImportance']!);
      for (final t in sched.TaskType.values) {
        expect(
          config.typeImportanceValue(t),
          importance[t.name],
          reason: t.name,
        );
      }
      expect(config.typeImportance, hasLength(importance.length));

      expect(config.minSessionMinutes, int.parse(doc['minSessionMinutes']!));
      expect(
        config.maxSessionsPerTaskPerDay,
        int.parse(doc['maxSessionsPerTaskPerDay']!),
      );
      expect(
        config.defaultHorizonCapDays,
        int.parse(doc['defaultHorizonCapDays']!),
      );
      expect(
        config.startRoundingMinutes,
        int.parse(doc['startRoundingMinutes']!),
      );
      expect(
        config.overloadLookaheadDays,
        int.parse(doc['overloadLookaheadDays']!),
      );
      expect(config.deadlineSoonDays, int.parse(doc['deadlineSoonDays']!));
      expect(
        config.highImportanceThreshold,
        double.parse(doc['highImportanceThreshold']!),
      );
      expect(
        config.termCapacityCapDays,
        int.parse(doc['termCapacityCapDays']!),
      );
    });

    test(
      'every SchedulerConfig field has a row in §7, and every row a field',
      () {
        final doc = _documentedDefaults().keys
            .map((k) => k.split('.').first)
            .toSet();
        final fields = _fieldNames(
          'packages/semester_scheduler/lib/src/scheduler_config.dart',
          'SchedulerConfig',
        );
        expect(fields, isNotEmpty);
        expect(doc, fields.toSet());
      },
    );

    test('the provider holds a default SchedulerConfig, and an override reaches the engine', () async {
      expect(
        container.read(schedulerConfigProvider).minSessionMinutes,
        const sched.SchedulerConfig().minSessionMinutes,
      );
      final custom = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(h.db),
          clockProvider.overrideWithValue(h.clock),
          zoneConverterProvider.overrideWithValue(h.zone),
          schedulerConfigProvider.overrideWithValue(
            const sched.SchedulerConfig(minSessionMinutes: 20),
          ),
          schedulerRunnerProvider.overrideWithValue((input) async {
            inputs.add(input);
            return sched.plan(input);
          }),
        ],
      );
      addTearDown(custom.dispose);
      await custom.read(planServiceProvider).generate();
      expect(inputs.single.config.minSessionMinutes, 20);
    });
  });

  group('scheduling settings handed to the engine', () {
    test('the factory settings row equals SchedulingSettings.standard and the engine input', () async {
      await h.addTask('Essay');
      await container.read(planServiceProvider).generate();
      final stored = await container
          .read(schedulingSettingsRepositoryProvider)
          .read();
      expect(stored, SchedulingSettings.standard);
      final s = inputs.single.settings;
      expect(s.preferredSessionMinutes, 50);
      expect(s.breakMinutes, 10);
      expect(s.dailyLimitMinutes, 240);
      expect(s.examRevisionDays, 7);
      expect(s, SchedulingSettings.standard.toEngine());
    });

    test('a saved setting is what the next generation passes', () async {
      const custom = SchedulingSettings(
        preferredSessionMinutes: 35,
        breakMinutes: 0,
        dailyLimitMinutes: 600,
        examRevisionDays: 21,
      );
      await container.read(schedulingSettingsRepositoryProvider).save(custom);
      await h.addTask('Essay');
      await container.read(planServiceProvider).generate();
      expect(inputs.single.settings, custom.toEngine());
      // The provider the Settings screen reads agrees.
      final seen = <SchedulingSettings>[];
      container.listen(
        schedulingSettingsProvider,
        (_, next) => next.whenData(seen.add),
        fireImmediately: true,
      );
      await pumpEventQueue();
      expect(seen, [custom]);
    });

    test(
      'the schedulingSettingsProvider emits again when a setting changes',
      () async {
        final seen = <SchedulingSettings>[];
        container.listen(
          schedulingSettingsProvider,
          (_, next) => next.whenData(seen.add),
          fireImmediately: true,
        );
        await container.read(schedulingSettingsProvider.future);
        await container
            .read(schedulingSettingsRepositoryProvider)
            .save(SchedulingSettings.standard.copyWith(breakMinutes: 20));
        await pumpEventQueue();
        expect(seen.map((s) => s.breakMinutes), [10, 20]);
      },
    );

    test(
      'values outside the AppLimits ranges are refused before any write',
      () async {
        final repo = container.read(schedulingSettingsRepositoryProvider);
        final before = await dataVersionOf(h.db);
        for (final bad in [
          SchedulingSettings.standard.copyWith(
            preferredSessionMinutes: AppLimits.sessionMinMinutes - 1,
          ),
          SchedulingSettings.standard.copyWith(
            preferredSessionMinutes: AppLimits.sessionMaxMinutes + 1,
          ),
          SchedulingSettings.standard.copyWith(breakMinutes: -1),
          SchedulingSettings.standard.copyWith(
            breakMinutes: AppLimits.breakMaxMinutes + 1,
          ),
          SchedulingSettings.standard.copyWith(
            dailyLimitMinutes: AppLimits.dailyLimitMinMinutes - 1,
          ),
          SchedulingSettings.standard.copyWith(
            dailyLimitMinutes: AppLimits.dailyLimitMaxMinutes + 1,
          ),
          SchedulingSettings.standard.copyWith(examRevisionDays: -1),
          SchedulingSettings.standard.copyWith(
            examRevisionDays: AppLimits.examRevisionMaxDays + 1,
          ),
        ]) {
          await expectLater(
            repo.save(bad),
            throwsA(isA<InvalidInputFailure>()),
            reason: '$bad',
          );
        }
        expect(await repo.read(), SchedulingSettings.standard);
        expect(await dataVersionOf(h.db), before);
      },
    );

    test(
      'every AppLimits boundary is saved, stored and accepted by the engine',
      () async {
        final repo = container.read(schedulingSettingsRepositoryProvider);
        for (final ok in [
          const SchedulingSettings(
            preferredSessionMinutes: AppLimits.sessionMinMinutes,
            breakMinutes: 0,
            dailyLimitMinutes: AppLimits.dailyLimitMinMinutes,
            examRevisionDays: 0,
          ),
          const SchedulingSettings(
            preferredSessionMinutes: AppLimits.sessionMaxMinutes,
            breakMinutes: AppLimits.breakMaxMinutes,
            dailyLimitMinutes: AppLimits.dailyLimitMaxMinutes,
            examRevisionDays: AppLimits.examRevisionMaxDays,
          ),
        ]) {
          expect(ok.validate(), isEmpty);
          await repo.save(ok);
          expect(await repo.read(), ok, reason: 'the schema CHECK agrees');
          expect(ok.toEngine().dailyLimitMinutes, ok.dailyLimitMinutes);
        }
      },
    );

    test(
      'the smallest preferred session is not below the engine minimum fragment',
      () {
        // A preferred length shorter than the engine's minimum session would
        // never be scheduled.
        expect(
          AppLimits.sessionMinMinutes,
          greaterThanOrEqualTo(const sched.SchedulerConfig().minSessionMinutes),
        );
      },
    );

    test('the factory defaults are inside the AppLimits ranges', () {
      expect(SchedulingSettings.standard.validate(), isEmpty);
    });
  });

  group('AppLimits is documented', () {
    test('every constant sits in a block that starts with a comment', () {
      final lines = File('lib/core/config/app_limits.dart').readAsLinesSync();
      final undocumented = <String>[];
      var blockHasComment = false;
      for (final raw in lines) {
        final line = raw.trim();
        if (line.isEmpty) {
          blockHasComment = false;
        } else if (line.startsWith('//')) {
          blockHasComment = true;
        } else if (line.startsWith('static const') && !blockHasComment) {
          undocumented.add(line);
        }
      }
      expect(
        undocumented,
        isEmpty,
        reason: 'add a comment above: $undocumented',
      );
    });
  });

  group('providers', () {
    test(
      'planCommittingProvider follows the service around an Accept',
      () async {
        await h.addDailyWindow(16 * 60, 20 * 60);
        await h.addTask('Essay', estimate: 60, date: '2026-10-16');
        final service = container.read(planServiceProvider);
        final proposal = await service.generate();

        final seen = <bool>[];
        container.listen(
          planCommittingProvider,
          (_, next) => seen.add(next),
          fireImmediately: true,
        );
        expect(container.read(planCommittingProvider), isFalse);
        final outcome = await service.accept(proposal);
        expect(outcome, isA<AcceptCommitted>());
        expect(seen, [false, true, false]);
      },
    );

    test(
      'planGeneratingProvider is true only while a plan is generated',
      () async {
        await h.addTask('Essay');
        final service = container.read(planServiceProvider);
        final seen = <bool>[];
        container.listen(
          planGeneratingProvider,
          (_, next) => seen.add(next),
          fireImmediately: true,
        );
        await service.generate();
        expect(seen, [false, true, false]);
      },
    );

    test('the default runner provider is the isolate runner', () {
      final fresh = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(h.db)],
      );
      addTearDown(fresh.dispose);
      expect(fresh.read(schedulerRunnerProvider), same(runSchedulerInIsolate));
    });

    test(
      'the plan service closes its streams when the container is disposed',
      () async {
        final local = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(h.db),
            clockProvider.overrideWithValue(h.clock),
            zoneConverterProvider.overrideWithValue(h.zone),
          ],
        );
        final service = local.read(planServiceProvider);
        var done = false;
        service.accepted.listen((_) {}, onDone: () => done = true);
        local.dispose();
        await pumpEventQueue();
        expect(done, isTrue);
      },
    );
  });
}
