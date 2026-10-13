@Tags(['benchmark'])
library;

import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';

import 'support/benchmark_input.dart';
import 'support/fixtures.dart';
import 'support/invariants.dart';

/// SCHEDULING_ALGORITHM §9: 200 tasks over a 16-week term in under 500 ms.
///
/// Run on its own with `dart test -t benchmark`; it also runs in the default
/// `dart test`. The scenario is deterministic (seeded), so a slow run points at
/// the code, not at the data. The first call in the process is measured, which
/// includes JIT warm-up and is the strictest reading; the app runs the engine
/// ahead-of-time compiled.
void main() {
  test('200 tasks over a 16-week term plan in under 500 ms', () {
    final data = benchmarkInput();
    expect(data.tasks, hasLength(200));
    final watch = Stopwatch()..start();
    final result = plan(data);
    watch.stop();
    final ms = watch.elapsedMilliseconds;
    // ignore: avoid_print
    print(
      'benchmark: 200 tasks, 16 weeks: $ms ms, '
      '${result.sessions.length} sessions, '
      '${result.unscheduled.length} unscheduled, '
      '${result.warnings.length} warnings',
    );
    expect(ms, lessThan(500));

    // The work must be real, not an empty plan that is fast for free.
    expect(result.sessions.length, greaterThan(250));
    expect(result.horizonEnd.daysSince(result.horizonStart), 55);
  });

  test('the benchmark plan is valid and deterministic', () {
    final data = benchmarkInput();
    final first = plan(data);
    expectValidPlan(data, first, 'benchmark');
    expect(plan(benchmarkInput()), first);
  });

  test('the whole 16 weeks as an explicit horizon stays fast too', () {
    final data = benchmarkInput(horizonDays: 112);
    final watch = Stopwatch()..start();
    final result = plan(data);
    watch.stop();
    // ignore: avoid_print
    print(
      'benchmark: explicit 16-week horizon: ${watch.elapsedMilliseconds} ms, '
      '${result.sessions.length} sessions',
    );
    expect(watch.elapsedMilliseconds, lessThan(500));
    expect(result.horizonEnd, date(2026, 10, 12).addDays(111));
  });
}
