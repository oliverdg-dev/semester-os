import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';

import 'support/generator.dart';
import 'support/invariants.dart';

/// Property-style sweep: many reproducible random scenarios across three
/// zones (including the days around DST changes), each checked against the
/// plan invariants and for determinism. A failing seed is named in the
/// message so it can be replayed with `randomInput(seed)`.
void main() {
  const seeds = 700;

  test('every generated plan obeys the invariants ($seeds scenarios)', () {
    var planned = 0;
    var unscheduled = 0;
    var warned = 0;
    for (var seed = 0; seed < seeds; seed++) {
      final input = randomInput(seed);
      final result = plan(input);
      expectValidPlan(input, result, 'seed $seed');
      planned += result.sessions.length;
      unscheduled += result.unscheduled.length;
      if (result.warnings.isNotEmpty) warned++;
    }
    // The sweep is only meaningful if it exercises placement, the unscheduled
    // list and the warnings.
    expect(planned, greaterThan(seeds));
    expect(unscheduled, greaterThan(seeds ~/ 10));
    expect(warned, greaterThan(seeds ~/ 10));
  });

  test('two runs and a shuffled copy of the input give equal results', () {
    for (var seed = 0; seed < seeds; seed++) {
      final input = randomInput(seed);
      final first = plan(input);
      expect(plan(input), first, reason: 'seed $seed: repeat');
      expect(
        plan(shuffled(input, seed)),
        first,
        reason: 'seed $seed: shuffled input',
      );
    }
  });

  test('the sweep covers both a missed and an upcoming mix of sessions', () {
    // Guards the generator: if it stopped producing these, the invariants
    // would pass trivially.
    var pinnedUpcoming = 0;
    var completed = 0;
    var overdue = 0;
    var gone = 0;
    for (var seed = 0; seed < seeds; seed++) {
      final input = randomInput(seed);
      for (final s in input.sessions) {
        if (s.isPinned && s.plannedStartUtcMs >= input.nowUtcMs) {
          pinnedUpcoming++;
        }
        if (s.status == SessionStatus.completed) completed++;
        if (s.taskKey == 'gone') gone++;
      }
      overdue += plan(input).warnings.whereType<TaskOverdue>().length;
    }
    expect(pinnedUpcoming, greaterThan(100));
    expect(completed, greaterThan(50));
    expect(overdue, greaterThan(50));
    expect(gone, greaterThan(20));
  });
}
