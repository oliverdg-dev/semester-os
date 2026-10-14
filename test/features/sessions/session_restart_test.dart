import 'dart:io';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/sessions/application/session_providers.dart';
import 'package:semester_os/features/sessions/application/session_service.dart';
import 'package:semester_os/features/sessions/domain/session_timing.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/application/task_providers.dart';

import '../../support/builders.dart';
import '../../support/fake_zones.dart';

/// One run of the app on a database file: a ProviderContainer over it. A
/// restart disposes the container, closes the file and opens it again, which is
/// everything an OS kill leaves: only the stored columns survive.
class _Run {
  _Run._(this.db, this.container);

  final AppDatabase db;
  final ProviderContainer container;

  static Future<_Run> open(File file, DateTime Function() now) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = AppDatabase.file(file);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(Clock(now)),
        zoneConverterProvider.overrideWithValue(manila()),
      ],
    );
    return _Run._(db, container);
  }

  SessionService get service => container.read(sessionServiceProvider);

  Future<void> close() async {
    container.dispose();
    await db.close();
  }

  /// The session the mini bar would show, read through the provider. The file
  /// database answers from a background isolate, so this waits for the first
  /// value instead of pumping once.
  Future<StudySession?> liveFromProvider() async {
    final seen = <AsyncValue<StudySession?>>[];
    final sub = container.listen(
      liveSessionProvider,
      (_, next) => seen.add(next),
      fireImmediately: true,
    );
    for (var i = 0; i < 200 && !seen.any((v) => v.hasValue); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    sub.close();
    return seen.lastWhere((v) => v.hasValue).value;
  }
}

void main() {
  late Directory dir;
  late File file;
  var now = DateTime.utc(2026, 10, 14, 2); // 10:00 Manila
  DateTime clockNow() => now;
  final opened = <_Run>[];

  setUp(() {
    dir = Directory.systemTemp.createTempSync('session_restart');
    file = File('${dir.path}/semesteros.db');
    now = DateTime.utc(2026, 10, 14, 2);
    addTearDown(() async {
      for (final r in opened) {
        try {
          await r.close();
        } on Object {
          // Already closed by the test.
        }
      }
      opened.clear();
      dir.deleteSync(recursive: true);
    });
  });

  Future<_Run> open() async {
    final run = await _Run.open(file, clockNow);
    opened.add(run);
    return run;
  }

  Future<void> restart(_Run run) async {
    opened.remove(run);
    await run.close();
  }

  /// A task with one planned session of [minutes] starting now.
  Future<String> seed(_Run run, {int minutes = 60}) async {
    final task = await run.container
        .read(taskRepositoryProvider)
        .create(taskInput('Essay', estimate: 600));
    final session = await run.container
        .read(studySessionRepositoryProvider)
        .create(
          NewStudySession(
            taskId: task.id,
            plannedStart: now,
            plannedEnd: now.add(Duration(minutes: minutes)),
          ),
        );
    return session.id;
  }

  Future<StudySession> stored(_Run run, String id) async =>
      (await run.container.read(studySessionRepositoryProvider).find(id))!;

  test(
    'restart while active: still running, the elapsed time kept counting',
    () async {
      var run = await open();
      final id = await seed(run);
      await run.service.start(id);
      await restart(run);

      now = now.add(const Duration(minutes: 25));
      run = await open();
      final live = await run.liveFromProvider();
      expect(live?.id, id, reason: 'the mini bar finds it after a restart');
      expect(live!.status, SessionStatus.active);
      expect(elapsedSeconds(live, now.millisecondsSinceEpoch), 25 * 60);

      final out = await run.service.complete(id) as SessionFinished;
      expect(out.session.actualMinutes, 25);
    },
  );

  test(
    'restart while paused: the paused time is kept and resume continues it',
    () async {
      var run = await open();
      final id = await seed(run);
      await run.service.start(id);
      now = now.add(const Duration(minutes: 14, seconds: 20));
      await run.service.pause(id);
      await restart(run);

      now = now.add(const Duration(hours: 5)); // away for hours
      run = await open();
      final live = await run.liveFromProvider();
      expect(live?.id, id);
      expect(live!.status, SessionStatus.paused);
      expect(elapsedSeconds(live, now.millisecondsSinceEpoch), 14 * 60 + 20);

      await run.service.resume(id);
      now = now.add(const Duration(minutes: 5));
      final out = await run.service.complete(id) as SessionFinished;
      expect(out.session.accumulatedSeconds, 14 * 60 + 20 + 5 * 60);
    },
  );

  test(
    'there is no live session before one starts, and none after it ends',
    () async {
      var run = await open();
      expect(await run.liveFromProvider(), isNull);
      final id = await seed(run);
      await run.service.start(id);
      await run.service.complete(id, actualMinutes: 10);
      await restart(run);
      run = await open();
      expect(await run.liveFromProvider(), isNull);
    },
  );

  test('the live provider follows the database while the app runs', () async {
    final run = await open();
    final id = await seed(run);
    final seen = <SessionStatus?>[];
    run.container.listen(liveSessionProvider, (_, next) {
      if (next.hasValue) seen.add(next.value?.status);
    }, fireImmediately: true);
    // The file database answers from a background isolate: wait for each
    // emission instead of pumping a fixed number of times.
    Future<void> until(int count) async {
      for (var i = 0; i < 300 && seen.length < count; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    await until(1);
    await run.service.start(id);
    await until(2);
    await run.service.pause(id);
    await until(3);
    await run.service.complete(id, actualMinutes: 1);
    await until(4);
    expect(seen, [null, SessionStatus.active, SessionStatus.paused, null]);
  });

  group('long-running guard after a restart', () {
    test('planned + 59 minutes: no prompt, even across restarts', () async {
      var run = await open();
      final id = await seed(run);
      await run.service.start(id);
      await restart(run);
      now = now.add(const Duration(minutes: 60 + 59));
      run = await open();
      expect(await run.service.guardFor(id), isNull);
      expect(await run.service.complete(id), isA<SessionFinished>());
    });

    test('planned + 61 minutes: the prompt appears after a restart', () async {
      var run = await open();
      final id = await seed(run);
      await run.service.start(id);
      await restart(run);
      now = now.add(const Duration(minutes: 60 + 61));
      run = await open();
      final guard = await run.service.guardFor(id);
      expect(guard, isNotNull);
      expect(guard!.prefillMinutes, 60);
      final out = await run.service.complete(id);
      expect(out, isA<MinutesNeeded>());
      expect((await stored(run, id)).status, SessionStatus.active);

      final done =
          await run.service.complete(id, actualMinutes: 60) as SessionFinished;
      expect(done.session.actualMinutes, 60);
    });

    test('crossing the limit between two restarts', () async {
      var run = await open();
      final id = await seed(run);
      await run.service.start(id);
      await restart(run);
      now = now.add(const Duration(minutes: 60 + 59));
      run = await open();
      expect(await run.service.guardFor(id), isNull);
      await restart(run);
      now = now.add(const Duration(minutes: 2)); // 121 in total
      run = await open();
      expect(await run.service.guardFor(id), isNotNull);
    });
  });

  test(
    'clock moved back 10 minutes before a restart: elapsed 0, not negative',
    () async {
      var run = await open();
      final id = await seed(run);
      await run.service.start(id);
      now = now.add(const Duration(minutes: 3));
      await restart(run);
      now = now.subtract(const Duration(minutes: 13)); // 10 before the start
      run = await open();
      final live = (await run.liveFromProvider())!;
      expect(elapsedSeconds(live, now.millisecondsSinceEpoch), 0);
      final out = await run.service.complete(id) as SessionFinished;
      expect(out.session.actualMinutes, 0);
    },
  );

  test(
    'a session spanning midnight survives a restart in the middle',
    () async {
      now = DateTime.utc(2026, 10, 14, 15, 30); // 23:30 Manila
      var run = await open();
      final id = await seed(run);
      await run.service.start(id);
      await restart(run);
      now = now.add(const Duration(minutes: 50)); // 00:20 on the 15th
      run = await open();
      final out = await run.service.complete(id) as SessionFinished;
      expect(out.session.actualMinutes, 50);
    },
  );
}
