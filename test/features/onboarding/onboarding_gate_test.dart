import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/features/dashboard/presentation/today_copy.dart';
import 'package:semester_os/features/onboarding/application/onboarding_providers.dart';
import 'package:semester_os/features/onboarding/data/onboarding_repository.dart';
import 'package:semester_os/features/onboarding/domain/onboarding.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// A repository whose first-run questions fail like a damaged file.
class _Unreadable extends OnboardingRepository {
  _Unreadable(
    super.db, {
    required super.clock,
    required super.availability,
    this.markFails = false,
    this.dataFails = false,
  });

  final bool markFails;
  final bool dataFails;

  @override
  Future<OnboardingMark> mark() async =>
      markFails ? throw StateError('mark unreadable') : super.mark();

  @override
  Future<bool> hasData() async =>
      dataFails ? throw StateError('data unreadable') : super.hasData();
}

Override unreadable({bool markFails = false, bool dataFails = false}) =>
    onboardingRepositoryProvider.overrideWith(
      (ref) => _Unreadable(
        ref.watch(appDatabaseProvider),
        clock: ref.watch(clockProvider),
        availability: ref.watch(availabilityRepositoryProvider),
        markFails: markFails,
        dataFails: dataFails,
      ),
    );

/// If the first-run question cannot be answered the app opens on Today (never
/// a blank page) and the failure is logged.
void main() {
  for (final (name, markFails, dataFails) in [
    ('the stored mark cannot be read', true, false),
    ('the data check cannot be read', false, true),
  ]) {
    testWidgets('$name: Today opens, no Welcome, the error is logged', (
      tester,
    ) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      final log = await pumpApp(
        tester,
        database: h.db,
        clock: h.clock,
        onboarding: true,
        overrides: [
          ...planOverrides(h),
          unreadable(markFails: markFails, dataFails: dataFails),
        ],
      );
      expect(find.text(OnboardingCopy.welcomeHeadline), findsNothing);
      expect(find.text(TodayCopy.noTasksHeadline), findsOneWidget);
      expect(log.entries, hasLength(1));
      expect(log.entries.single.type, 'StateError');
    }, variant: bothPlatforms);
  }
}
