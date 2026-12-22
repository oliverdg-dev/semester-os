import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/features/onboarding/application/onboarding_providers.dart';
import 'package:semester_os/features/onboarding/data/onboarding_repository.dart';
import 'package:semester_os/features/onboarding/domain/onboarding.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

class _Slow extends OnboardingRepository {
  _Slow(
    super.db, {
    required super.clock,
    required super.availability,
    this.gate,
  });

  final Completer<void>? gate;

  @override
  Future<OnboardingMark> mark() async {
    await gate?.future;
    return super.mark();
  }
}

/// The docs define no launch screen (launch assets are Phase 9): until the
/// first-run question is answered, which takes milliseconds, the app shows an
/// empty page in the app's own background. This pins that choice: no
/// controls, no text, no spinner, no exception, then the real first page.
void main() {
  testWidgets('before the first-run answer: a bare themed page, then Welcome', (
    tester,
  ) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    final gate = Completer<void>();
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
    });
    final Override slow = onboardingRepositoryProvider.overrideWith(
      (ref) => _Slow(
        ref.watch(appDatabaseProvider),
        clock: ref.watch(clockProvider),
        availability: ref.watch(availabilityRepositoryProvider),
        gate: gate,
      ),
    );
    await pumpApp(
      tester,
      database: h.db,
      clock: h.clock,
      onboarding: true,
      settle: false,
      overrides: [...planOverrides(h), slow],
    );
    expect(find.byType(Text), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.takeException(), isNull);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.body, isNull);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Get started'), findsOneWidget);
  }, variant: bothPlatforms);
}
