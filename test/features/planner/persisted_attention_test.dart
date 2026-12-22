import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/tasks/domain/task.dart';

import '../../support/builders.dart';
import '../../support/plan_harness.dart';

/// "Your plan needs attention" on a database file: the reasons are stored with
/// the change, survive a restart and go only with an Accept.
void main() {
  late Directory dir;
  late PlanHarness h;
  late Task task;
  late StudySession ahead;

  File file() => File('${dir.path}/app.db');

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('semesteros_attention');
    addTearDown(() => dir.deleteSync(recursive: true));
    h = PlanHarness(
      now: '2026-10-14 02:00', // 10:00 Manila
      database: AppDatabase(NativeDatabase(file())),
    );
    task = await h.addTask('Essay', estimate: 600);
    await h.addDailyWindow(9 * 60, 21 * 60);
    ahead = await h.addSession(task.id, '2026-10-15', 11, 0);
    // As after an Accept: nothing outstanding.
    await clearAttention(h.db);
  });

  /// The app opened on the same file: its banner state once it has settled.
  Future<
    ({ProviderContainer container, List<AttentionKind> kinds, ErrorLog log})
  >
  restart({AppDatabase? database}) async {
    final db = database ?? AppDatabase(NativeDatabase(file()));
    if (database == null) addTearDown(db.close);
    final log = ErrorLog();
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(h.clock),
        zoneConverterProvider.overrideWithValue(h.zone),
        errorLogProvider.overrideWithValue(log),
      ],
    );
    addTearDown(container.dispose);
    container.listen(planAttentionProvider, (_, _) {});
    await pumpEventQueue(times: 80);
    return (
      container: container,
      kinds: [
        for (final r in container.read(planAttentionProvider).reasons) r.kind,
      ],
      log: log,
    );
  }

  Future<List<String>> storedKinds() async => [
    for (final r in await readAttention(h.db)) r.kind.name,
  ];

  TaskInput input({int estimate = 600, String date = '2026-10-20'}) =>
      taskInput('Essay', estimate: estimate, date: date);

  const window = StudyWindowInput(
    dayOfWeek: 1,
    startMinute: 60,
    endMinute: 120,
  );
  final busy = BusyTimeInput(
    date: CivilDate.parse('2026-10-18'),
    startMinute: 600,
    endMinute: 660,
  );

  group('each kind is stored by the write itself and survives a restart', () {
    // Nothing is listening while the change is made: only the transaction of
    // the change can have stored the reason.
    final cases = <AttentionKind, Future<void> Function()>{
      AttentionKind.taskCreated: () => h.addTask('Quiz'),
      AttentionKind.taskEdited: () =>
          h.tasks.update(task.id, input(estimate: 90)),
      AttentionKind.deadlineChanged: () =>
          h.tasks.update(task.id, input(date: '2026-10-22')),
      AttentionKind.taskCompleted: () => h.tasks.complete(task.id),
      AttentionKind.taskDeleted: () => h.tasks.delete(task.id),
      AttentionKind.availabilityChanged: () => h.availability.addWindow(window),
      AttentionKind.busyTimeChanged: () => h.availability.addBusyTime(busy),
      AttentionKind.sessionSkipped: () => h.sessions.skip(ahead.id),
      AttentionKind.sessionRemoved: () => h.sessions.remove(ahead.id),
      AttentionKind.studyNow: () => h.sessions.studyNow(
        taskId: task.id,
        start: ahead.plannedStart,
        end: ahead.plannedEnd,
      ),
      AttentionKind.effortDifference: () async {
        await h.sessions.start(ahead.id);
        await h.sessions.complete(ahead.id, actualMinutes: 0);
      },
    };
    for (final MapEntry(key: kind, value: change) in cases.entries) {
      test(kind.name, () async {
        await change();
        expect(await storedKinds(), [kind.name]);
        await h.db.close();
        expect((await restart()).kinds, [kind]);
      });
    }

    test('sessionMissed: it slipped while the app was closed', () async {
      h.setLocalNow('2026-10-15', 13);
      await h.db.close();
      final app = await restart();
      expect(app.kinds, [AttentionKind.sessionMissed]);
      // And it is stored from then on.
      final again = AppDatabase(NativeDatabase(file()));
      addTearDown(again.close);
      expect((await readAttention(again)).single.subjectId, ahead.id);
    });

    test('"Finish and switch" records the effort difference too', () async {
      final other = await h.addSession(task.id, '2026-10-16', 11, 0);
      await h.sessions.start(ahead.id);
      await h.sessions.start(
        other.id,
        switchMode: SwitchMode.finish,
        finishedMinutes: 0,
      );
      expect(await storedKinds(), ['effortDifference']);
    });

    test('a skip with "Studied some" far from the plan records both', () async {
      await h.sessions.skip(ahead.id, actualMinutes: 5);
      expect(await storedKinds(), ['effortDifference', 'sessionSkipped']);
    });

    test('the Undo of a delete and of a study-time edit record too', () async {
      final undo = await h.tasks.delete(task.id);
      await clearAttention(h.db);
      await undo.undo();
      expect(await storedKinds(), ['taskCreated']);

      final w = await h.availability.addWindow(window);
      final back = await h.availability.deleteWindow(w.id);
      await h.addSession(task.id, '2026-10-16', 11, 0);
      await clearAttention(h.db);
      await back.undo();
      expect(await storedKinds(), ['availabilityChanged']);
    });
  });

  group('the other writes that record', () {
    test('deleting a subject with its tasks', () async {
      final subject = await h.subjects.create(
        const SubjectInput(name: 'Bio', colorIndex: 0),
      );
      await h.addTask('Lab', subjectId: subject.id);
      await clearAttention(h.db);
      await h.subjects.delete(subject.id, tasks: SubjectTasksFate.deleteToo);
      expect(await storedKinds(), ['taskDeleted']);
    });

    test('reopening a task', () async {
      await h.tasks.complete(task.id);
      await clearAttention(h.db);
      await h.tasks.reopen(task.id);
      expect(await storedKinds(), ['taskEdited']);
    });

    test('copying a day onto others while a plan exists', () async {
      await h.availability.addWindow(window);
      await clearAttention(h.db);
      await h.availability.copyDay(from: 1, to: [2]);
      expect(await storedKinds(), ['availabilityChanged']);
    });

    test('editing, deleting and restoring a busy time', () async {
      final added = await h.availability.addBusyTime(busy);
      await clearAttention(h.db);
      await h.availability.updateBusyTime(
        added.id,
        BusyTimeInput(date: busy.date, startMinute: 600, endMinute: 700),
      );
      expect(await storedKinds(), ['busyTimeChanged']);
      await clearAttention(h.db);
      final undo = await h.availability.deleteBusyTime(added.id);
      expect(await storedKinds(), ['busyTimeChanged']);
      await clearAttention(h.db);
      await undo.undo();
      expect(await storedKinds(), ['busyTimeChanged']);
    });

    test('"Study now" clear of the plan records nothing', () async {
      await h.sessions.studyNow(
        taskId: task.id,
        start: h.now,
        end: h.now.add(const Duration(minutes: 30)),
      );
      expect(await storedKinds(), isEmpty);
    });
  });

  group('misses a plan has answered stay answered', () {
    /// A session at 07:00-08:00 today, gone by at 10:00.
    Future<StudySession> miss() => h.addSession(task.id, '2026-10-14', 7, 0);

    Future<void> removeOnlyPlan() async {
      for (final w in await h.availability.windows()) {
        await h.availability.deleteWindow(w.id);
      }
      await h.service.accept(await h.service.generate());
    }

    test('also once the sessions of that plan are removed', () async {
      await miss();
      h.advance(const Duration(minutes: 1));
      await h.service.accept(await h.service.generate());
      await removeOnlyPlan();
      expect(await h.sessions.listAll(), hasLength(1), reason: 'the miss');
      await h.db.close();
      expect((await restart()).kinds, isEmpty);
    });

    test('by a plan that only removes', () async {
      await miss();
      await removeOnlyPlan();
      await h.db.close();
      expect((await restart()).kinds, isEmpty);
    });

    test(
      'the mark is exact: ending at it is answered, after it is not',
      () async {
        await h.addSession(task.id, '2026-10-14', 9, 0); // ends 10:00
        await markAnswered(h.db, h.now.millisecondsSinceEpoch);
        h.advance(const Duration(hours: 1));
        expect((await restart(database: h.db)).kinds, isEmpty);
        await markAnswered(h.db, h.ms('2026-10-14', 9, 59));
        expect((await restart(database: h.db)).kinds, [
          AttentionKind.sessionMissed,
        ]);
      },
    );

    test('a mark from a clock that was ahead silences nothing, and one '
        'acknowledgement ends it', () async {
      await miss();
      await markAnswered(h.db, DateTime.utc(2030).millisecondsSinceEpoch);
      expect((await restart(database: h.db)).kinds, [
        AttentionKind.sessionMissed,
      ]);
      await h.service.accept(await h.service.generate());
      expect((await restart(database: h.db)).kinds, isEmpty);
    });

    test('after the upgrade (no mark): a miss a removed plan covered is not '
        'raised, an uncovered one is until one Accept', () async {
      await miss();
      h.advance(const Duration(minutes: 1));
      await h.service.accept(await h.service.generate());
      await removeOnlyPlan();
      await clearAttention(h.db); // version 1 left no mark
      expect((await restart(database: h.db)).kinds, isEmpty);

      await h.addSession(task.id, '2026-10-14', 10, 30, minutes: 1);
      h.advance(const Duration(hours: 1));
      expect((await restart(database: h.db)).kinds, [
        AttentionKind.sessionMissed,
      ]);
      await h.service.accept(await h.service.generate());
      expect((await restart(database: h.db)).kinds, isEmpty);
    });
  });

  group('what is not stored', () {
    test('a change that is no trigger', () async {
      await h.tasks.update(task.id, input()); // the same values
      final w = (await h.availability.windows()).first;
      await h.availability.updateWindow(
        w.id,
        StudyWindowInput(
          dayOfWeek: w.dayOfWeek,
          startMinute: w.startMinute,
          endMinute: w.endMinute,
        ),
      );
      await h.sessions.setPinned(ahead.id, true);
      await h.sessions.start(ahead.id);
      await h.sessions.pause(ahead.id);
      await h.sessions.resume(ahead.id);
      await h.sessions.complete(ahead.id, actualMinutes: 60);
      expect(await storedKinds(), isEmpty);
    });

    test('study times and busy times while there is no plan', () async {
      await h.sessions.remove(ahead.id);
      await clearAttention(h.db);
      await h.availability.addWindow(window);
      await h.availability.addBusyTime(busy);
      expect(await storedKinds(), isEmpty);
      expect((await restart()).kinds, isEmpty);
    });

    test('a reason is stored once however often it is raised', () async {
      await h.tasks.update(task.id, input(estimate: 90));
      await h.tasks.update(task.id, input(estimate: 100));
      final app = await restart(database: h.db);
      app.container
          .read(planAttentionProvider.notifier)
          .raise(AttentionKind.taskEdited, task.id);
      await h.tasks.update(task.id, input(estimate: 110));
      await pumpEventQueue(times: 80);
      expect(await storedKinds(), ['taskEdited']);
    });
  });

  test('storing a reason bumps no DataVersion: an open proposal still '
      'accepts', () async {
    final proposal = await h.service.generate();
    final version = await dataVersionOf(h.db);
    await recordAttention(h.db, [
      const AttentionReason(AttentionKind.studyNow, 'x'),
    ]);
    expect(await dataVersionOf(h.db), version);
    await h.service.accept(proposal);
    expect(await storedKinds(), isEmpty);
  });

  group('a reason that cannot be stored', () {
    Future<void> breakStore() => h.db.customStatement(
      'CREATE TRIGGER no_reasons BEFORE INSERT ON attention_reasons '
      "BEGIN SELECT RAISE(ABORT, 'disk'); END",
    );

    test('keeps the write and logs the failure', () async {
      await breakStore();
      final failures = <Object>[];
      h.db.onReasonNotStored = (error, _) => failures.add(error);
      final quiz = await h.addTask('Quiz');
      await h.sessions.skip(ahead.id);
      await h.availability.addBusyTime(busy);
      expect((await h.tasks.find(quiz.id))?.title, 'Quiz');
      expect((await h.sessions.find(ahead.id))?.status, SessionStatus.skipped);
      expect(await h.availability.busyTimes(), hasLength(1));
      expect(await storedKinds(), isEmpty);
      // The busy time raised nothing: the skip left no plan.
      expect(failures, hasLength(2));
    });

    test('still shows the banner in this run', () async {
      await breakStore();
      final app = await restart(database: h.db);
      await h.addTask('Quiz');
      await pumpEventQueue(times: 80);
      expect(app.container.read(planAttentionProvider).needsAttention, isTrue);
      expect(app.log.entries, isNotEmpty);
      expect(await storedKinds(), isEmpty);
    });
  });

  group('Accept', () {
    Future<void> dirty() => h.tasks.update(task.id, input(estimate: 90));

    test('clears them, and they stay cleared after a restart', () async {
      // A session that had slipped by before this plan stays answered.
      await h.addSession(task.id, '2026-10-14', 7, 0);
      h.advance(const Duration(minutes: 1));
      await dirty();
      await h.service.accept(await h.service.generate());
      expect(await storedKinds(), isEmpty);
      await h.db.close();
      expect((await restart()).kinds, isEmpty);
    });

    test('refused because the plan changed: kept', () async {
      final proposal = await h.service.generate();
      await dirty();
      await expectLater(
        h.service.accept(proposal),
        throwsA(isA<PlanChangedFailure>()),
      );
      expect(await storedKinds(), ['taskEdited']);
    });

    test('refused because time passed: kept', () async {
      await dirty();
      final proposal = await h.service.generate();
      h.advance(const Duration(days: 2));
      await expectLater(
        h.service.accept(proposal),
        throwsA(isA<PlanTimePassedFailure>()),
      );
      expect(await storedKinds(), ['taskEdited']);
    });

    test('failing part-way: nothing is cleared', () async {
      await dirty();
      final proposal = await h.service.generate();
      await h.db.customStatement(
        'CREATE TRIGGER keep_reasons BEFORE DELETE ON attention_reasons '
        "BEGIN SELECT RAISE(ABORT, 'disk'); END",
      );
      final before = await fullDump(h.db);
      await expectLater(
        h.service.accept(proposal),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await fullDump(h.db), before, reason: 'one transaction');
    });

    test('a failed insert keeps the reasons', () async {
      await dirty();
      final proposal = await h.service.generate();
      await h.db.customStatement(
        'CREATE TRIGGER no_sessions BEFORE INSERT ON study_sessions '
        "BEGIN SELECT RAISE(ABORT, 'disk'); END",
      );
      await expectLater(
        h.service.accept(proposal),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await storedKinds(), ['taskEdited']);
    });
  });

  test('a skipped session of a task deleted since is harmless', () async {
    await h.sessions.skip(ahead.id);
    await h.tasks.delete(task.id);
    final app = await restart();
    expect(app.kinds, [
      AttentionKind.sessionSkipped,
      AttentionKind.taskDeleted,
    ]);
    expect(app.log.entries, isEmpty);
  });

  test('a kind from a later build reads as unknown, never a crash', () async {
    await h.db.customStatement(
      "INSERT INTO attention_reasons VALUES ('fromTheFuture', ''), "
      "(x'00ff', x'01')",
    );
    final app = await restart();
    expect(app.kinds, [AttentionKind.unknown]);
    expect(app.log.entries, isEmpty);
  });

  test('the store that reads them throws nothing at the banner when the table '
      'is unreadable', () async {
    await h.db.customStatement('DROP TABLE attention_reasons');
    final app = await restart(database: h.db);
    expect(app.kinds, isEmpty);
    expect(app.log.entries, isNotEmpty);
  });
}
