import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/error_log_observer.dart';
import 'package:semester_os/core/errors/retry_policy.dart';

/// The core journey on a device or simulator, with the real clock, the real
/// scheduler isolate and a database file: fresh install, onboarding with a
/// preset, a task, Generate plan, Accept, Start, Pause, a restart (the
/// ProviderScope is disposed and the file reopened), Resume, Complete with
/// minutes, a second restart, and every row checked in the database.
///
/// The widget-level twin, `test/journey/core_journey_test.dart`, runs in
/// `./tool/check.sh` with a fixed clock, midnight, Skip, Edit time and
/// Delete with Undo; this one proves the same path on a real platform.
///
/// Run: `flutter test integration_test/core_journey_test.dart -d <device id>`
/// (for example the iPhone 15 simulator from `flutter devices`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('install, plan, study, restart, finish, restart', (tester) async {
    final dir = Directory.systemTemp.createTempSync('journey');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/semesteros.db');
    late AppDatabase db;

    Future<void> launch() async {
      db = AppDatabase.file(file);
      await tester.pumpWidget(
        ProviderScope(
          retry: noRetry,
          observers: [ErrorLogObserver(ErrorLog())],
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: const SemesterOsApp(),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 1));
    }

    Future<void> kill() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await db.close();
    }

    Future<List<Map<String, Object?>>> rows(String sql) async => [
      for (final r in await db.customSelect(sql).get())
        Map<String, Object?>.of(r.data),
    ];

    Future<void> tapText(String label) async {
      await tester.ensureVisible(find.text(label).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    }

    /// Frames until [finder] shows (reads and the scheduler answer in real
    /// time on a device).
    Future<void> until(Finder finder) async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(finder, findsWidgets);
    }

    // Fresh install: Welcome.
    await launch();
    await until(find.text('Get started'));
    expect(await rows('SELECT id FROM tasks'), isEmpty);

    // Onboarding with the weekday-evenings preset and the defaults.
    await tapText('Get started');
    await tapText('Weekday evenings 18–21');
    await tapText('Continue');
    await tapText('Continue');
    await tapText('Continue');
    await until(find.text('Save and add another'));
    expect(await rows('SELECT id FROM availability'), hasLength(5));

    // One task, due tomorrow.
    await tester.enterText(find.byType(EditableText).first, 'Essay');
    await tester.pump();
    await tapText('Tomorrow');
    await tester.tap(find.text('Save').last);
    await until(find.text('Task added.'));
    expect(await rows('SELECT title FROM tasks'), [
      {'title': 'Essay'},
    ]);

    // Plan: generate and accept.
    await tapText('Plan');
    await tapText('Generate plan');
    await until(find.widgetWithText(FilledButton, 'Accept'));
    await tapText('Accept');
    await until(find.text('Plan updated'));
    final planned = await rows(
      "SELECT id, status FROM study_sessions WHERE status = 'planned'",
    );
    expect(planned, isNotEmpty);

    // Start, then pause: the paused session survives a restart.
    await tapText('Today');
    await tapText('Start now');
    await until(find.text('Pause'));
    await tester.pump(const Duration(seconds: 3));
    await tapText('Pause');
    final paused = await rows(
      'SELECT id, accumulated_seconds s FROM study_sessions '
      "WHERE status = 'paused'",
    );
    expect(paused, hasLength(1));
    final studied = paused.single['s']! as int;
    expect(studied, greaterThanOrEqualTo(3));

    await kill();
    await launch();
    await until(find.text('Paused: Essay'));
    final kept = await rows(
      'SELECT accumulated_seconds s FROM study_sessions '
      "WHERE status = 'paused'",
    );
    expect(kept.single['s'], studied, reason: 'elapsed time survives');

    // Resume and complete with minutes.
    await tapText('Resume');
    await tapText('Complete');
    await until(find.text('How long did you study?'));
    await tester.enterText(find.byType(EditableText).first, '25');
    await tester.pump();
    await tapText('Save');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    final done = await rows(
      "SELECT actual_minutes m FROM study_sessions WHERE status = 'completed'",
    );
    expect(done.single['m'], 25);

    // A second restart: everything is where it was left.
    final before = await rows('SELECT * FROM study_sessions ORDER BY id');
    final version = await rows('SELECT value FROM data_version');
    await kill();
    await launch();
    expect(await rows('SELECT * FROM study_sessions ORDER BY id'), before);
    expect(await rows('SELECT value FROM data_version'), version);
    expect(await rows('SELECT title, status FROM tasks'), [
      {'title': 'Essay', 'status': 'inProgress'},
    ]);
    await kill();
  });
}
