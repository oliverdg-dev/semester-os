import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/reminders/application/reminder_service.dart';
import 'package:semester_os/features/reminders/data/reminder_scheduler.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/builders.dart';
import '../../support/fake_reminder_scheduler.dart';
import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';

/// The service on the real repositories, with the harness's clock and a zone
/// the test can move.
class _Rig {
  _Rig({bool allowed = true}) : fake = FakeReminderScheduler(allowed: allowed) {
    service = ReminderService(
      scheduler: fake,
      readPrefs: () {
        reads++;
        return h.settings.reminderPrefs();
      },
      readSessions: h.sessions.listAll,
      readOpenTaskTitles: () async => {
        for (final i in await h.tasks.listAll())
          if (!i.task.isCompleted) i.task.id: i.task.title,
      },
      clock: h.clock,
      zone: OffsetZoneConverter((utcMs) => zone.offsetAt(utcMs)),
      log: log,
    );
    addTearDown(service.dispose);
  }

  final h = PlanHarness();
  final FakeReminderScheduler fake;
  final log = ErrorLog(clock: const Clock());
  ZoneConverter zone = manila();
  late final ReminderService service;
  int reads = 0;

  Future<void> on({bool names = true}) =>
      h.settings.saveReminderPrefs(enabled: true, showTaskNames: names);

  /// A task with a session tomorrow at 18:00.
  Future<StudySession> one([String title = 'Essay']) async {
    final task = await h.addTask(title);
    return h.addSession(task.id, '2026-10-14', 18, 0);
  }

  Future<void> run() => service.replan();

  List<String> get titles => [for (final r in fake.list) r.title];
  List<String> get bodies => [for (final r in fake.list) r.body];
}

void main() {
  test('off by default: nothing is planned and nothing asked', () async {
    final r = _Rig();
    await r.one();
    await r.run();
    expect(r.fake.pending, isEmpty);
    expect(r.fake.cancels, 1);
    expect(r.fake.requests, 0);
    expect(r.fake.allowedReads, 0);
  });

  test('on without permission: nothing pending, never asked', () async {
    final r = _Rig(allowed: false);
    await r.on();
    await r.one();
    await r.run();
    expect(r.fake.pending, isEmpty);
    expect(r.fake.requests, 0);
  });

  test('permission granted later plans, revoked cancels', () async {
    final r = _Rig(allowed: false);
    await r.on();
    await r.one();
    await r.run();
    r.fake.allowed = true;
    await r.run();
    expect(r.titles, ['Essay']);
    r.fake.allowed = false;
    await r.run();
    expect(r.fake.pending, isEmpty);
  });

  test('200 stored candidates leave 50 pending in slots 0 to 49', () async {
    final r = _Rig();
    await r.on();
    final task = await r.h.addTask('Essay');
    await r.h.db.transaction(() async {
      for (var i = 0; i < 200; i++) {
        final start = r.h.now.add(Duration(hours: 1 + 2 * i));
        await r.h.sessions.create(
          NewStudySession(
            taskId: task.id,
            plannedStart: start,
            plannedEnd: start.add(const Duration(hours: 1)),
          ),
        );
      }
    });
    await r.run();
    expect(r.fake.pending.keys, [for (var i = 0; i < 50; i++) i]);
    expect(
      r.fake.list.last.fireAt,
      r.h.now.add(const Duration(minutes: 50 + 98 * 60)),
    );
  });

  test('nothing changed: nothing is touched', () async {
    final r = _Rig();
    await r.on();
    await r.one();
    await r.run();
    final cancels = r.fake.cancels;
    await r.run();
    await r.run();
    expect(r.fake.cancels, cancels);
    expect(r.titles, ['Essay']);
  });

  test('every change of the data is followed', () async {
    final r = _Rig();
    await r.on();
    final session = await r.one();
    await r.run();
    expect(r.bodies, ['Starts at 18:00']);

    await r.h.tasks.update(session.taskId, taskInput('Renamed'));
    await r.run();
    expect(r.titles, ['Renamed']);

    await r.h.sessions.setPinned(session.id, true);
    final other = await r.h.addSession(session.taskId, '2026-10-15', 9, 30);
    await r.run();
    expect(r.bodies, ['Starts at 18:00', 'Starts at 09:30']);

    await r.h.db.customStatement(
      "UPDATE study_sessions SET status = 'skipped' WHERE id = '${other.id}'",
    );
    await r.run();
    expect(r.bodies, ['Starts at 18:00']);

    final token = await r.h.tasks.delete(session.taskId);
    await r.run();
    expect(r.fake.pending, isEmpty);

    await token.undo();
    await r.run();
    expect(r.titles, ['Renamed']);

    await r.h.tasks.complete(session.taskId);
    await r.run();
    expect(r.fake.pending, isEmpty);
  });

  test('a session that is started or parked gets no reminder', () async {
    final r = _Rig();
    await r.on();
    final session = await r.one();
    await r.run();
    await r.h.db.customStatement(
      'UPDATE study_sessions SET accumulated_seconds = 60, started_at = 1 '
      "WHERE id = '${session.id}'",
    );
    await r.run();
    expect(r.fake.pending, isEmpty);
  });

  test('names off replaces the texts at once, on brings them back', () async {
    final r = _Rig();
    await r.on();
    await r.one('Secret essay');
    await r.run();
    await r.h.settings.saveReminderPrefs(showTaskNames: false);
    await r.run();
    expect(r.titles, ['Study session soon']);
    expect(r.bodies.join(), isNot(contains('Secret')));
    await r.h.settings.saveReminderPrefs(showTaskNames: true);
    await r.run();
    expect(r.titles, ['Secret essay']);
  });

  test('a zone change and the clock moving both ways re-plan', () async {
    final r = _Rig();
    await r.on();
    await r.one();
    await r.run();
    r.zone = london();
    await r.run();
    expect(r.bodies, ['Starts at 11:00']);
    final back = r.h.now;
    r.h.advance(const Duration(days: 2));
    await r.run();
    expect(r.fake.pending, isEmpty);
    r.h.advance(back.difference(r.h.now));
    await r.run();
    expect(r.fake.pending, hasLength(1));
  });

  test('a session further than 30 days enters as time passes', () async {
    final r = _Rig();
    await r.on();
    final task = await r.h.addTask('Essay', date: '2026-12-01');
    await r.h.addSession(task.id, '2026-11-13', 18, 0);
    await r.run();
    expect(r.fake.pending, isEmpty);
    r.h.advance(const Duration(days: 2));
    await r.run();
    expect(r.fake.pending, hasLength(1));
  });

  test('a burst of calls is one run', () async {
    final r = _Rig();
    await r.on();
    await r.one();
    await Future.wait([for (var i = 0; i < 20; i++) r.run()]);
    expect(r.reads, 1);
    expect(r.fake.cancels, 1);
  });

  test(
    'a change during a run: one more run, never two at once, last wins',
    () async {
      final r = _Rig();
      await r.on();
      final session = await r.one('First');
      final hold = r.fake.hold = Completer<void>();
      final first = r.run();
      await pumpEventQueue();
      expect(r.fake.pending, isEmpty, reason: 'still held');
      await r.h.tasks.update(session.taskId, taskInput('Second'));
      final second = r.run();
      await r.h.tasks.update(session.taskId, taskInput('Third'));
      final third = r.run();
      await pumpEventQueue();
      hold.complete();
      await Future.wait([first, second, third]);
      expect(r.titles, ['Third']);
      expect(r.reads, 2);
      expect(r.fake.mostAtOnce, 1);
    },
  );

  test('toggled off, on, off quickly: the last one stands', () async {
    final r = _Rig();
    await r.on();
    await r.one();
    await r.run();
    final hold = r.fake.hold = Completer<void>();
    await r.h.settings.saveReminderPrefs(enabled: false);
    final a = r.run();
    await pumpEventQueue();
    await r.h.settings.saveReminderPrefs(enabled: true);
    final b = r.run();
    await r.h.settings.saveReminderPrefs(enabled: false);
    final c = r.run();
    hold.complete();
    await Future.wait([a, b, c]);
    expect(r.fake.pending, isEmpty);
  });

  test(
    'a failure half way is recorded once per run and made good next time',
    () async {
      final r = _Rig();
      await r.on();
      final session = await r.one();
      await r.h.addSession(session.taskId, '2026-10-15', 18, 0);
      r.fake.failAtSlot = 1;
      await r.run();
      expect(r.service.failed.value, isTrue);
      expect(r.fake.pending, hasLength(1));
      expect(r.log.entries.map((e) => e.code), ['SEM-NOTIF-002']);
      // Unchanged data, but what is pending is unknown: it is redone.
      r.fake.failAtSlot = null;
      await r.run();
      expect(r.fake.pending, hasLength(2));
      expect(r.service.failed.value, isFalse);
    },
  );

  test('after a failure, going back to what was pending is redone', () async {
    final r = _Rig();
    await r.on();
    final session = await r.one('First');
    await r.run();
    r.fake.failAtSlot = 0;
    await r.h.tasks.update(session.taskId, taskInput('Second'));
    await r.run();
    expect(r.fake.pending, isEmpty);
    r.fake.failAtSlot = null;
    await r.h.tasks.update(session.taskId, taskInput('First'));
    await r.run();
    expect(r.titles, ['First']);
  });

  test('a failing cancel or permission check is the same failure', () async {
    final r = _Rig();
    await r.on();
    await r.one();
    r.fake.failAllowed = true;
    await r.run();
    expect(r.service.failed.value, isTrue);
    r.fake
      ..failAllowed = false
      ..failCancel = true;
    await r.run();
    expect(r.service.failed.value, isTrue);
    r.fake.failCancel = false;
    await r.run();
    expect(r.service.failed.value, isFalse);
    expect(r.fake.pending, hasLength(1));
  });

  test('a failure log holds no title', () async {
    final r = _Rig();
    await r.on();
    await r.one('Secret essay');
    r.fake.failAtSlot = 0;
    await r.run();
    expect(
      r.log.entries.map((e) => e.format()).join(),
      isNot(contains('Secret')),
    );
  });

  test('a disposed service schedules nothing', () async {
    final r = _Rig();
    await r.on();
    await r.one();
    final running = r.run();
    r.service.dispose();
    await running;
    await r.run();
    expect(r.fake.pending, isEmpty);
    expect(r.fake.cancels, 0);
  });

  test('where there are no notifications nothing is even read', () async {
    var reads = 0;
    final service = ReminderService(
      scheduler: NoReminderScheduler(),
      readPrefs: () async {
        reads++;
        return (enabled: true, showTaskNames: true);
      },
      readSessions: () async => [],
      readOpenTaskTitles: () async => {},
      clock: const Clock(),
      zone: manila(),
      log: ErrorLog(),
    );
    await service.replan();
    expect(reads, 0);
  });

  test(
    'two calls into the scheduler never overlap, and it caps at 50',
    () async {
      final fake = FakeReminderScheduler(allowed: true);
      final r = _Rig();
      await r.on();
      await r.one();
      await r.run();
      final many = [for (var i = 0; i < 60; i++) r.fake.list.single];
      final hold = fake.hold = Completer<void>();
      final a = fake.replaceAll(many);
      final b = fake.cancelAll();
      hold.complete();
      await Future.wait([a, b]);
      expect(fake.mostAtOnce, 1);
      expect(fake.pending, isEmpty);
      await fake.replaceAll(many);
      expect(fake.pending, hasLength(50));
    },
  );

  test('the launch tap is read once per process', () async {
    final fake = FakeReminderScheduler()..launch = 'x';
    expect(await fake.takeLaunchPayload(), 'x');
    expect(await fake.takeLaunchPayload(), isNull);
    expect(fake.launchReads, 1);
  });

  test('saving the switches leaves DataVersion alone', () async {
    final r = _Rig();
    final before = await dataVersionOf(r.h.db);
    expect(await r.h.settings.reminderPrefs(), (
      enabled: false,
      showTaskNames: true,
    ));
    await r.h.settings.saveReminderPrefs(enabled: true);
    await r.h.settings.saveReminderPrefs(showTaskNames: false);
    expect(await r.h.settings.reminderPrefs(), (
      enabled: true,
      showTaskNames: false,
    ));
    expect(await dataVersionOf(r.h.db), before);
    expect(SessionStatus.planned.name, 'planned');
  });
}
