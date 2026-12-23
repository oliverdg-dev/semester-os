import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/application/session_service.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';

import '../../support/plan_harness.dart';
import '../../support/session_support.dart';

/// The significant-difference rule reads Settings inside the save's
/// transaction and never again, so nothing can report an error for a session
/// that is already saved.
class _SettingsReadsFailAfterSave extends QueryInterceptor {
  bool armed = false;
  int _open = 0;
  bool _saved = false;

  /// The next outermost COMMIT fails.
  bool failCommit = false;

  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    _open++;
    return super.beginTransaction(parent);
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    if (failCommit && _open == 1) throw StateError('commit failed');
    await super.commitTransaction(inner);
    // Savepoints commit too; only the outermost one is the save.
    if (--_open == 0 && armed) _saved = true;
  }

  @override
  Future<void> rollbackTransaction(TransactionExecutor inner) {
    _open--;
    return super.rollbackTransaction(inner);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (_saved && statement.contains('settings')) {
      throw StateError('settings read after the save');
    }
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  late _SettingsReadsFailAfterSave spy;
  late PlanHarness h;
  late RecordingAttention attention;
  late SessionService service;
  late String task;

  setUp(() async {
    spy = _SettingsReadsFailAfterSave();
    h = PlanHarness(
      database: AppDatabase(NativeDatabase.memory().interceptWith(spy)),
    );
    attention = RecordingAttention();
    service = sessionServiceFor(h, attention);
    task = (await h.addTask('Essay')).id;
  });

  Future<String> session(int hour) async =>
      (await h.addSession(task, '2026-10-13', hour, 0)).id;

  void expectJudged(SessionFinished? finished) {
    expect(finished!.significantDifference, isTrue);
    expect(
      attention.reasons,
      contains(
        AttentionReason(AttentionKind.effortDifference, finished.session.id),
      ),
    );
  }

  test('complete', () async {
    final id = await session(18);
    await service.start(id);
    spy.armed = true;
    final outcome = await service.complete(id, actualMinutes: 5);
    expectJudged(outcome as SessionFinished);
  });

  test('skip with "Studied some"', () async {
    final id = await session(18);
    spy.armed = true;
    expectJudged(await service.skip(id, studiedMinutes: 5));
  });

  test('Finish and switch', () async {
    final a = await session(18);
    final b = await session(20);
    await service.start(a);
    spy.armed = true;
    final outcome = await service.start(
      b,
      switchMode: SwitchMode.finish,
      finishedMinutes: 5,
    );
    expectJudged((outcome as SessionStarted).finished);
  });

  test('Finish and switch into "Study now"', () async {
    final a = await session(18);
    await service.start(a);
    spy.armed = true;
    final outcome = await service.studyNow(
      task,
      minutes: 30,
      switchMode: SwitchMode.finish,
      finishedMinutes: 5,
    );
    expectJudged((outcome as SessionStarted).finished);
  });

  // The rule is judged inside the transaction, before these fail.
  test('a write failing after the judgment in Finish and switch', () async {
    final a = await session(18);
    final b = await session(20);
    await service.start(a);
    await h.db.customStatement(
      'CREATE TRIGGER boom BEFORE UPDATE ON study_sessions '
      "WHEN NEW.id = '$b' BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    final before = await fullDump(h.db);
    await expectLater(
      service.start(b, switchMode: SwitchMode.finish, finishedMinutes: 5),
      throwsA(isA<DatabaseWriteFailure>()),
    );
    expect(attention.calls, isEmpty);
    expect(await fullDump(h.db), before);
  });

  test('a COMMIT failing after the judgment of complete', () async {
    final id = await session(18);
    await service.start(id);
    final before = await fullDump(h.db);
    spy.failCommit = true;
    await expectLater(
      service.complete(id, actualMinutes: 5),
      throwsA(isA<StateError>()),
    );
    spy.failCommit = false;
    expect(attention.calls, isEmpty);
    expect(await fullDump(h.db), before);
  });

  test('a failed save judges nothing', () async {
    await expectLater(
      service.complete('nope', actualMinutes: 5),
      throwsA(isA<NotFoundFailure>()),
    );
    expect(attention.reasons, isEmpty);
  });
}
