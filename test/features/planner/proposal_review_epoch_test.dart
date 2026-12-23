import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/application/proposal_review.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';

import '../../support/plan_harness.dart';

/// Asking for the other horizon while a plan is being built drops the running
/// one, even when the dropped one finishes last.
void main() {
  for (final fails in [false, true]) {
    test('a dropped generation that ${fails ? 'fails' : 'succeeds'} late '
        'changes nothing', () async {
      final entered = Completer<void>();
      final gate = Completer<void>();
      var runs = 0;
      final h = PlanHarness(
        runner: (input) async {
          if (runs++ == 0) {
            entered.complete();
            await gate.future;
          }
          return runSchedulerInIsolate(input);
        },
      );
      await h.addDailyWindow(18 * 60, 20 * 60);
      await h.addTask('a', date: '2026-10-30');
      final c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(h.db),
          clockProvider.overrideWithValue(h.clock),
          zoneConverterProvider.overrideWithValue(h.zone),
          planServiceProvider.overrideWithValue(h.service),
        ],
      );
      addTearDown(c.dispose);
      final review = c.read(proposalReviewProvider.notifier);

      final old = review.generate(thisWeek: false);
      await entered.future;
      await review.generate(thisWeek: true);
      final week = c.read(proposalReviewProvider).proposal!;
      expect(week.horizonEnd, week.horizonStart.addDays(6));

      if (fails) {
        gate.completeError(StateError('boom'));
      } else {
        gate.complete();
      }
      await old;

      final state = c.read(proposalReviewProvider);
      expect(state.proposal, same(week));
      expect(state.generationFailure, isNull);
    });
  }
}
