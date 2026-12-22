import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/planner/domain/stored_reasons.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/session_state_machine.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show
        DeadlineSoonReason,
        ExamRevisionWindowReason,
        FitsBeforeDeadlineReason,
        HighImportanceReason,
        HighPriorityReason,
        HighestScoreReason,
        OverdueReason,
        RevisionWindowExtendedReason,
        SessionReason,
        SplitLargeTaskReason,
        TaskPriority,
        TaskType;

import '../../support/fake_zones.dart';
import '../../support/plan_harness.dart';

/// "Why here?" after Accept: codes and values, read later.
void main() {
  Task task({
    String date = '2026-10-16',
    int minute = 1439,
    TaskPriority priority = TaskPriority.high,
    TaskType type = TaskType.exam,
    int? weight = 40,
    int estimate = 120,
    String title = 'Essay',
  }) => Task(
    id: 't',
    subjectId: null,
    title: title,
    description: null,
    type: type,
    deadline: CivilDateTime(CivilDate.parse(date), minute),
    estimatedMinutes: estimate,
    priority: priority,
    gradeWeightPct: weight,
    status: TaskStatus.incomplete,
    completedAt: null,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  CivilDateTime at(String date, [int minute = 600]) =>
      CivilDateTime(CivilDate.parse(date), minute);

  String why(
    String? stored, {
    Task? of,
    String session = '2026-10-14',
    CivilDateTime? now,
  }) {
    final reasons = decodeReasons(
      stored,
      task: of ?? task(),
      sessionDate: CivilDate.parse(session),
      now: now ?? at('2026-10-13'),
    );
    return reasons.isEmpty ? '' : PlanCopy.why(reasons);
  }

  /// What is stored: about the session and its own task.
  const own = <SessionReason>[
    OverdueReason(),
    DeadlineSoonReason(2),
    HighPriorityReason(),
    HighImportanceReason(0.8),
    ExamRevisionWindowReason(2),
    RevisionWindowExtendedReason(),
  ];

  const all = <SessionReason>[
    HighestScoreReason(),
    OverdueReason(),
    DeadlineSoonReason(2),
    HighPriorityReason(),
    HighImportanceReason(0.8),
    ExamRevisionWindowReason(2),
    RevisionWindowExtendedReason(),
    FitsBeforeDeadlineReason(),
    SplitLargeTaskReason(2, 3),
  ];

  group('what is stored', () {
    test('every reason comes back as the same words', () {
      for (final reason in own) {
        final stored = encodeReasons([reason], task())!;
        final read = decodeReasons(
          stored,
          task: task(),
          sessionDate: CivilDate.parse('2026-10-14'),
          // "Overdue" is read once the deadline (16 Oct) has passed.
          now: at(reason is OverdueReason ? '2026-10-17' : '2026-10-14'),
        );
        expect(PlanCopy.why(read), PlanCopy.why([reason]));
      }
    });

    test('codes and values, no sentences', () {
      final stored = encodeReasons(all, task())!;
      for (final reason in all) {
        expect(stored, isNot(contains(PlanCopy.why([reason]))));
      }
    });

    test('nothing about other sessions or tasks, written or read', () {
      for (final reason in all.where((r) => !own.contains(r))) {
        expect(encodeReasons([reason], task()), isNull, reason: '$reason');
      }
      expect(encodeReasons(all, task()), encodeReasons(own, task()));
      final facts = encodeReasons(own, task())!.split('"r"').first;
      expect(
        why(
          '$facts"r": [{"c": "highestScore"}, {"c": "split", "p": 1, "n": 2}, '
          '{"c": "fits"}, {"c": "highPriority"}]}',
        ),
        'High priority',
      );
    });

    test('nothing for no reasons', () {
      expect(encodeReasons(const [], task()), isNull);
    });
  });

  group('read days later', () {
    final soon = encodeReasons(const [DeadlineSoonReason(2)], task())!;

    test('"Due in" counts from the day it is read', () {
      expect(why(soon, now: at('2026-10-13')), 'Due in 3 days');
      expect(why(soon, now: at('2026-10-14')), 'Due in 2 days');
      expect(why(soon, now: at('2026-10-15')), 'Due tomorrow');
      expect(why(soon, now: at('2026-10-16')), 'Due today');
    });

    test('at midnight the count moves', () {
      expect(why(soon, now: at('2026-10-14', 1439)), 'Due in 2 days');
      expect(why(soon, now: at('2026-10-15', 0)), 'Due tomorrow');
    });

    test('it goes once the deadline passes, the minute after', () {
      final morning = task(minute: 600);
      final stored = encodeReasons(const [
        DeadlineSoonReason(2),
        HighPriorityReason(),
      ], morning)!;
      expect(
        why(stored, of: morning, now: at('2026-10-16', 600)),
        'Due today · High priority',
      );
      expect(
        why(stored, of: morning, now: at('2026-10-16', 601)),
        'High priority',
      );
    });

    test('"Overdue" shows only while the deadline has passed, the same minute '
        'as the deadline reason goes', () {
      final morning = task(date: '2026-10-13', minute: 360);
      final stored = encodeReasons(const [OverdueReason()], morning)!;
      String read(CivilDateTime now) => why(stored, of: morning, now: now);
      expect(read(at('2026-10-13', 360)), '');
      expect(read(at('2026-10-13', 361)), 'Overdue, so it goes first');
      // The clock set back a day.
      expect(read(at('2026-10-12', 420)), '');
    });

    test('a westward zone change can make it not overdue', () {
      // 07:00 on 13 Oct in Manila is 19:00 on the 12th in New York.
      final instant = DateTime.utc(2026, 10, 12, 23).millisecondsSinceEpoch;
      final due = task(date: '2026-10-13', minute: 360);
      final stored = encodeReasons(const [OverdueReason()], due)!;
      expect(
        why(stored, of: due, now: manila().fromInstant(instant)),
        isNotEmpty,
      );
      expect(why(stored, of: due, now: newYork().fromInstant(instant)), '');
    });

    test('exam days are counted from the day of the session', () {
      final exam = encodeReasons(const [ExamRevisionWindowReason(9)], task())!;
      expect(
        why(exam, session: '2026-10-14', now: at('2026-10-20')),
        'Revision, 2 days before the exam',
      );
      expect(why(exam, session: '2026-10-16'), 'Exam day');
      expect(why(exam, session: '2026-10-17'), '');
    });

    test('a daylight-saving change does not change the day count', () {
      // New York springs forward on 8 March 2026: that day has 23 hours.
      final zone = newYork();
      final of = task(date: '2026-03-10');
      final stored = encodeReasons(const [DeadlineSoonReason(1)], of)!;
      for (final (instant, expected) in [
        (DateTime.utc(2026, 3, 7, 12), 'Due in 3 days'),
        (DateTime.utc(2026, 3, 8, 12), 'Due in 2 days'),
        // 23:30 local on the 8th, already the 9th in UTC.
        (DateTime.utc(2026, 3, 9, 3, 30), 'Due in 2 days'),
        (DateTime.utc(2026, 3, 9, 4, 30), 'Due tomorrow'),
      ]) {
        expect(
          why(
            stored,
            of: of,
            now: zone.fromInstant(instant.millisecondsSinceEpoch),
          ),
          expected,
          reason: '$instant',
        );
      }
    });
  });

  group('no longer true, or unreadable: nothing', () {
    final stored = encodeReasons(all, task())!;

    test('a task fact the plan used changed', () {
      for (final changed in [
        task(date: '2026-10-17'),
        task(minute: 600),
        task(priority: TaskPriority.low),
        task(type: TaskType.quiz),
        task(weight: null),
        task(estimate: 121),
      ]) {
        expect(why(stored, of: changed), '');
      }
      expect(why(stored, of: task(title: 'Renamed')), isNot(''));
    });

    test('damaged and unknown values, never a crash', () {
      final facts = encodeReasons(const [
        OverdueReason(),
      ], task())!.split('"r"').first;
      for (final bad in [
        null,
        '',
        'not json',
        '{',
        '[]',
        '7',
        '{"r": []}',
        '$facts"r": []}',
        '$facts"r": 5}',
        '$facts"r": [5]}',
        '$facts"r": [{"c": "fromTheFuture"}]}',
        '$facts"r": [{"c": "overdue"}, {"c": "fromTheFuture"}]}',
      ]) {
        expect(why(bad, now: at('2026-10-17')), '', reason: '$bad');
      }
      expect(
        why('$facts"r": [{"c": "overdue"}]}', now: at('2026-10-17')),
        isNotEmpty,
      );
    });
  });

  group('the stored column', () {
    late Directory dir;
    late PlanHarness h;
    late Task essay;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('semesteros_reasons');
      addTearDown(() => dir.deleteSync(recursive: true));
      h = PlanHarness(
        database: AppDatabase(NativeDatabase(File('${dir.path}/app.db'))),
      );
      essay = await h.addTask('Essay', estimate: 150, date: '2026-10-15');
      await h.addDailyWindow(16 * 60, 20 * 60);
    });

    Future<List<StudySession>> accept() async {
      await h.service.accept(await h.service.generate());
      return h.sessions.listAll();
    }

    Future<String?> reasonsOf(String id) async =>
        (await h.sessions.find(id))!.reasons;

    test('Accept stores each session\'s reasons, as the review showed them, '
        'and they survive a restart', () async {
      final proposal = await h.service.generate();
      await h.service.accept(proposal);
      await h.db.close();

      final db = AppDatabase(NativeDatabase(File('${dir.path}/app.db')));
      addTearDown(db.close);
      final sessions = await StudySessionRepository(
        db,
        clock: h.clock,
      ).listAll();
      expect(sessions, hasLength(proposal.sessions.length));
      for (var i = 0; i < sessions.length; i++) {
        expect(
          sessions[i].reasons,
          encodeReasons(proposal.sessions[i].reasons, essay),
        );
      }
    });

    const siblingCodes = ['split', 'fits', 'highestScore'];
    const siblingWords = ['Part ', 'Fits before', 'Most urgent'];

    /// No stored value, and nothing session detail would read from it,
    /// mentions another session or task.
    Future<void> expectNoSiblings(String after) async {
      for (final s in await h.sessions.listAll()) {
        final stored = s.reasons;
        for (final code in siblingCodes) {
          expect(stored ?? '', isNot(contains(code)), reason: after);
        }
        final shown = why(
          stored,
          of: (await h.tasks.find(essay.id))!,
          session: '2026-10-13',
          now: h.zone.fromInstant(h.now.millisecondsSinceEpoch),
        );
        for (final words in siblingWords) {
          expect(shown, isNot(contains(words)), reason: after);
        }
      }
    }

    test('the review says "Part" and "Fits"; nothing stored does, whatever '
        'happens to a sibling', () async {
      final proposal = await h.service.generate();
      final review = [
        for (final s in proposal.result.sessions) PlanCopy.why(s.reasons),
      ].join();
      expect(
        proposal.result.sessions.expand((s) => s.reasons),
        containsAll([
          isA<SplitLargeTaskReason>(),
          isA<FitsBeforeDeadlineReason>(),
        ]),
        reason: review,
      );
      await h.service.accept(proposal);
      await expectNoSiblings('Accept');
    });

    final changes = <String, Future<void> Function(List<StudySession> all)>{
      'missed': (all) async => h.advance(const Duration(days: 1)),
      'parked': (all) async {
        await h.sessions.start(all[0].id);
        await h.sessions.start(all[1].id, switchMode: SwitchMode.park);
      },
      'skipped': (all) => h.sessions.skip(all[0].id),
      'removed': (all) => h.sessions.remove(all[0].id),
      'completed': (all) async {
        await h.sessions.start(all[0].id);
        await h.sessions.complete(all[0].id, actualMinutes: 10);
      },
      'moved': (all) => h.sessions.updateTime(
        all[0].id,
        start: all[0].plannedStart,
        end: all[0].plannedEnd.add(const Duration(minutes: 5)),
      ),
      'deleted with its task, then undone': (all) async {
        final undo = await h.tasks.delete(essay.id);
        await undo.undo();
      },
    };
    for (final MapEntry(key: what, value: change) in changes.entries) {
      test('a sibling $what', () async {
        final sessions = await accept();
        final others = {for (final s in sessions.skip(2)) s.id: s.reasons};
        expect(others, isNotEmpty);
        await change(sessions);
        await expectNoSiblings(what);
        for (final MapEntry(key: id, value: reasons) in others.entries) {
          expect(await reasonsOf(id), reasons, reason: 'not rewritten');
        }
      });
    }

    test(
      'pin, unpin and a later Accept leave a pinned one as it was',
      () async {
        final pinned = (await accept()).first;
        expect(pinned.reasons, isNotNull);
        await h.sessions.setPinned(pinned.id, true);
        await h.sessions.setPinned(pinned.id, false);
        expect(await reasonsOf(pinned.id), pinned.reasons);
        await h.sessions.setPinned(pinned.id, true);
        final second = await accept();
        expect(await reasonsOf(pinned.id), pinned.reasons);
        expect(second.where((s) => s.id != pinned.id), isNotEmpty);
        await expectNoSiblings('second Accept');
      },
    );

    test(
      'Edit time clears them when the slot moves, not when it stays',
      () async {
        final s = (await accept()).first;
        await h.sessions.updateTime(
          s.id,
          start: s.plannedStart,
          end: s.plannedEnd,
        );
        expect(await reasonsOf(s.id), s.reasons);
        await h.sessions.updateTime(
          s.id,
          start: s.plannedStart,
          end: s.plannedEnd.add(const Duration(minutes: 5)),
        );
        expect(await reasonsOf(s.id), isNull);
      },
    );

    test(
      '"Study now" inside a session clears the reasons of what it cut',
      () async {
        final s = (await accept()).first;
        await h.sessions.studyNow(
          taskId: essay.id,
          start: s.plannedStart.add(const Duration(minutes: 10)),
          end: s.plannedStart.add(const Duration(minutes: 20)),
        );
        // The head and the tail cut off it, and the ad-hoc session, have none.
        final pieces = (await h.sessions.listAll()).where(
          (x) => x.plannedStart.isBefore(s.plannedEnd),
        );
        expect(pieces, hasLength(3));
        expect(pieces.map((x) => x.reasons), everyElement(isNull));
      },
    );

    test(
      '"Study now" over the start of a session clears its reasons',
      () async {
        final s = (await accept()).first;
        await h.sessions.studyNow(
          taskId: essay.id,
          start: s.plannedStart.subtract(const Duration(minutes: 5)),
          end: s.plannedStart.add(const Duration(minutes: 10)),
        );
        final cut = (await h.sessions.find(s.id))!;
        expect(cut.plannedStart, isNot(s.plannedStart), reason: 'shortened');
        expect(cut.plannedEnd, s.plannedEnd);
        expect(cut.reasons, isNull);
      },
    );

    test('a skip keeps the stored value', () async {
      final s = (await accept()).first;
      await h.sessions.skip(s.id);
      expect(await reasonsOf(s.id), s.reasons);
    });

    test(
      'a session from before version 2 and an ad-hoc one have none',
      () async {
        final old = await h.addSession(essay.id, '2026-10-14', 16, 0);
        expect(old.reasons, isNull);
        final now = await h.sessions.studyNow(
          taskId: essay.id,
          start: h.now,
          end: h.now.add(const Duration(minutes: 30)),
        );
        expect(now.session.reasons, isNull);
      },
    );
  });
}
