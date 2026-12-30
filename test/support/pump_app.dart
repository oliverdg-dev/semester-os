import 'dart:async';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/error_log_observer.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/features/onboarding/application/onboarding_providers.dart';

/// Sets the test window to [width] × [height] logical pixels.
void setWindowSize(WidgetTester tester, double width, [double height = 900]) {
  tester.view.devicePixelRatio = 1;
  tester.view.display.devicePixelRatio = 1;
  resizeWindow(tester, Size(width, height));
  addTearDown(tester.view.reset);
}

/// Resizes the window and its screen together, in physical pixels: a view
/// smaller than its screen reads as an iPad window.
void resizeWindow(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.display.size = size;
  addTearDown(tester.view.display.reset);
}

/// Monday 12 October 2026, 09:00 local: the fixed "now" for widget tests.
final testNow = DateTime(2026, 10, 12, 9);

/// Pumps the real app with an in-memory database, a fixed clock and the
/// production retry and error-logging configuration.
///
/// Pass [router] to run the app on a router of the test's own.
///
/// Pass [clock] for a clock the test moves (otherwise [now] is fixed).
///
/// Pass `onboarding: true` to run the first-run decision for real (an empty
/// database then opens onboarding). Every other test starts past it, on Today,
/// with a gate that never sends anyone to onboarding.
///
/// Pass `settle: false` when a session is running at the start: its elapsed
/// time ticks each second, so `pumpAndSettle` would never finish.
///
/// Pass [database] to use one the test prepared (for example seeded with
/// `SeedSemester.load` inside `tester.runAsync`); otherwise an empty one is
/// created. The database is closed when the app is disposed, before Riverpod
/// cancels its Drift streams: Drift keeps a timer for a cancelled stream unless
/// the database is already closing, and the test binding fails on pending
/// timers.
Future<ErrorLog> pumpApp(
  WidgetTester tester, {
  double width = 400,
  double height = 900,
  AppDatabase? database,
  List<Override> overrides = const [],
  DateTime? now,
  Clock? clock,
  GoRouter? router,
  bool settle = true,
  bool onboarding = false,
}) async {
  setWindowSize(tester, width, height);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final log = ErrorLog();
  final db = database ?? AppDatabase.memory();
  addTearDown(db.close);
  // A failed golden leaves the app mounted, and closing under live streams never
  // returns. Runs before the close above; the pump fires drift's zero timers.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  });
  await tester.pumpWidget(
    ProviderScope(
      retry: noRetry,
      observers: [ErrorLogObserver(log)],
      overrides: [
        errorLogProvider.overrideWithValue(log),
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(clock ?? Clock.fixed(now ?? testNow)),
        if (!onboarding)
          onboardingGateProvider.overrideWith((ref) => OnboardingGate.closed()),
        ...overrides,
      ],
      child: _CloseDatabaseOnDispose(
        db: db,
        child: SemesterOsApp(router: router),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // A running session ticks every second, so the frame loop never settles.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  return log;
}

/// Starts closing [db] when the app below it is disposed. Children dispose
/// before the ProviderScope above, so this runs before the providers cancel
/// their Drift streams.
class _CloseDatabaseOnDispose extends StatefulWidget {
  const _CloseDatabaseOnDispose({required this.db, required this.child});

  final AppDatabase db;
  final Widget child;

  @override
  State<_CloseDatabaseOnDispose> createState() =>
      _CloseDatabaseOnDisposeState();
}

class _CloseDatabaseOnDisposeState extends State<_CloseDatabaseOnDispose> {
  @override
  void dispose() {
    unawaited(widget.db.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
