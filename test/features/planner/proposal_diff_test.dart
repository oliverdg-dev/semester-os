import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/domain/proposal_diff.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show FitsBeforeDeadlineReason, ProposedSession;

const _min = 60 * 1000;
final _base = DateTime.utc(2026, 10, 14).millisecondsSinceEpoch;

/// A planned slot of [task] starting [startMin] minutes after the base day.
PlannedSlot _old(String id, String task, int startMin, [int length = 60]) =>
    PlannedSlot(
      sessionId: id,
      taskId: task,
      startUtcMs: _base + startMin * _min,
      endUtcMs: _base + (startMin + length) * _min,
    );

ProposedSession _new(String task, int startMin, [int length = 60]) =>
    ProposedSession(
      taskKey: task,
      startUtcMs: _base + startMin * _min,
      endUtcMs: _base + (startMin + length) * _min,
      reasons: const [FitsBeforeDeadlineReason()],
    );

List<String> _ids(Iterable<PlannedSlot> s) => [for (final x in s) x.sessionId];

void main() {
  group('identical and empty plans', () {
    test('identical plans: everything unchanged, no changes reported', () {
      final diff = diffProposal(
        existing: [_old('a', 'T', 600), _old('b', 'U', 700)],
        proposed: [_new('T', 600), _new('U', 700)],
      );
      expect(diff.hasChanges, isFalse);
      expect(diff.added, isEmpty);
      expect(diff.moved, isEmpty);
      expect(diff.removed, isEmpty);
      expect(diff.unchanged, hasLength(2));
    });

    test('two empty plans: nothing at all', () {
      final diff = diffProposal(existing: const [], proposed: const []);
      expect(diff.hasChanges, isFalse);
      expect(diff.unchanged, isEmpty);
      expect(diff.replacedSessionIds, isEmpty);
    });

    test('nothing planned yet: every proposed session is added', () {
      final diff = diffProposal(
        existing: const [],
        proposed: [_new('T', 600), _new('T', 300)],
      );
      expect(diff.added, hasLength(2));
      expect(
        [for (final a in diff.added) a.proposed.startUtcMs],
        [_base + 300 * _min, _base + 600 * _min],
        reason: 'added sessions come out in start order',
      );
      expect(diff.hasChanges, isTrue);
    });

    test('an empty proposal removes every existing session', () {
      final diff = diffProposal(
        existing: [_old('b', 'T', 700), _old('a', 'T', 600)],
        proposed: const [],
      );
      expect(_ids([for (final r in diff.removed) r.before]), ['a', 'b']);
      expect(diff.hasChanges, isTrue);
    });
  });

  group('moved', () {
    test('a session of the same task at another time is moved', () {
      final diff = diffProposal(
        existing: [_old('a', 'T', 600)],
        proposed: [_new('T', 660)],
      );
      expect(diff.moved, hasLength(1));
      expect(diff.moved.single.before.sessionId, 'a');
      expect(diff.moved.single.after.startUtcMs, _base + 660 * _min);
      expect(diff.added, isEmpty);
      expect(diff.removed, isEmpty);
    });

    test('same start but a different length counts as moved', () {
      final diff = diffProposal(
        existing: [_old('a', 'T', 600, 60)],
        proposed: [_new('T', 600, 45)],
      );
      expect(diff.moved, hasLength(1));
      expect(diff.unchanged, isEmpty);
    });

    test('matches the nearest start, not the first one', () {
      // Proposed 11:00 is 20 min from 10:40 and 100 min from 09:20.
      final diff = diffProposal(
        existing: [_old('early', 'T', 560), _old('near', 'T', 640)],
        proposed: [_new('T', 660)],
      );
      expect(diff.moved.single.before.sessionId, 'near');
      expect(_ids([for (final r in diff.removed) r.before]), ['early']);
    });

    test(
      'an exact match wins over a nearer-looking pair for another session',
      () {
        // Existing 10:00 and 10:05, proposed only 10:05: 10:05 is the exact match.
        final diff = diffProposal(
          existing: [_old('a', 'T', 600), _old('b', 'T', 605)],
          proposed: [_new('T', 605)],
        );
        expect(diff.unchanged.single.before.sessionId, 'b');
        expect(_ids([for (final r in diff.removed) r.before]), ['a']);
        expect(diff.moved, isEmpty);
      },
    );

    test('sessions of different tasks never match each other', () {
      final diff = diffProposal(
        existing: [_old('a', 'T', 600)],
        proposed: [_new('U', 600)],
      );
      expect(diff.moved, isEmpty);
      expect(diff.unchanged, isEmpty);
      expect(_ids([for (final r in diff.removed) r.before]), ['a']);
      expect(diff.added.single.proposed.taskKey, 'U');
    });
  });

  group('two sessions of the same task on the same day', () {
    test('pair up in order when both moved the same way', () {
      final diff = diffProposal(
        existing: [_old('am', 'T', 540), _old('pm', 'T', 900)],
        proposed: [_new('T', 600), _new('T', 960)],
      );
      expect(diff.moved, hasLength(2));
      expect(
        [
          for (final m in diff.moved)
            (m.before.sessionId, (m.after.startUtcMs - _base) ~/ _min),
        ],
        [('am', 600), ('pm', 960)],
      );
    });

    test('one kept, one dropped: the kept one is matched exactly', () {
      final diff = diffProposal(
        existing: [_old('am', 'T', 540), _old('pm', 'T', 900)],
        proposed: [_new('T', 900)],
      );
      expect(diff.unchanged.single.before.sessionId, 'pm');
      expect(_ids([for (final r in diff.removed) r.before]), ['am']);
    });

    test('one existing, two proposed: one match plus one addition', () {
      final diff = diffProposal(
        existing: [_old('a', 'T', 600)],
        proposed: [_new('T', 600), _new('T', 900)],
      );
      expect(diff.unchanged.single.before.sessionId, 'a');
      expect(diff.added.single.proposed.startUtcMs, _base + 900 * _min);
    });
  });

  group('removed and tasks leaving the plan', () {
    test('a task with no proposed sessions at all loses all of them', () {
      final diff = diffProposal(
        existing: [_old('a', 'GONE', 600), _old('b', 'GONE', 700)],
        proposed: [_new('T', 600)],
      );
      expect(_ids([for (final r in diff.removed) r.before]), ['a', 'b']);
      expect(diff.added.single.proposed.taskKey, 'T');
    });

    test('replacedSessionIds lists unchanged, moved and removed sessions', () {
      final diff = diffProposal(
        existing: [
          _old('same', 'T', 600),
          _old('moves', 'U', 700),
          _old('gone', 'V', 800),
        ],
        proposed: [_new('T', 600), _new('U', 760), _new('W', 900)],
      );
      expect(diff.replacedSessionIds, ['same', 'moves', 'gone']);
      expect(diff.added.single.proposed.taskKey, 'W');
    });
  });

  group('deterministic ties', () {
    test('equally distant existing sessions: the earlier one is matched', () {
      final diff = diffProposal(
        existing: [_old('late', 'T', 720), _old('early', 'T', 600)],
        proposed: [_new('T', 660)],
      );
      expect(diff.moved.single.before.sessionId, 'early');
      expect(_ids([for (final r in diff.removed) r.before]), ['late']);
    });

    test('equally distant proposed sessions: the earlier one is matched', () {
      final diff = diffProposal(
        existing: [_old('a', 'T', 660)],
        proposed: [_new('T', 720), _new('T', 600)],
      );
      expect((diff.moved.single.after.startUtcMs - _base) ~/ _min, 600);
      expect((diff.added.single.proposed.startUtcMs - _base) ~/ _min, 720);
    });

    test('identical slots of one task are told apart by id', () {
      final diff = diffProposal(
        existing: [_old('b', 'T', 600), _old('a', 'T', 600)],
        proposed: [_new('T', 600)],
      );
      expect(diff.unchanged.single.before.sessionId, 'a');
      expect(_ids([for (final r in diff.removed) r.before]), ['b']);
    });

    test('the result does not depend on input order', () {
      final existing = [
        _old('a', 'T', 540),
        _old('b', 'T', 620),
        _old('c', 'U', 600),
        _old('d', 'V', 100),
      ];
      final proposed = [
        _new('T', 600),
        _new('T', 700),
        _new('U', 600),
        _new('W', 50),
      ];
      final first = diffProposal(existing: existing, proposed: proposed);
      final second = diffProposal(
        existing: existing.reversed,
        proposed: proposed.reversed,
      );
      String show(ProposalDiff d) => [
        for (final u in d.unchanged) 'same ${u.before.sessionId}',
        for (final m in d.moved)
          'moved ${m.before.sessionId}->${m.after.startUtcMs}',
        for (final r in d.removed) 'removed ${r.before.sessionId}',
        for (final a in d.added)
          'added ${a.proposed.taskKey}@${a.proposed.startUtcMs}',
      ].join('|');
      expect(show(second), show(first));
    });
  });

  test('a larger plan diffs in well under a second', () {
    final existing = [
      for (var i = 0; i < 400; i++) _old('s$i', 'T${i % 40}', i * 90),
    ];
    final proposed = [
      for (var i = 0; i < 400; i++) _new('T${i % 40}', i * 90 + 15),
    ];
    final watch = Stopwatch()..start();
    final diff = diffProposal(existing: existing, proposed: proposed);
    expect(watch.elapsedMilliseconds, lessThan(1000));
    expect(diff.moved, hasLength(400));
  });
}
