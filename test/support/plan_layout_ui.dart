import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/presentation/plan_grid.dart';
import 'package:semester_os/features/planner/presentation/plan_strip.dart';

import 'plan_harness.dart';
import 'plan_ui.dart';

/// "Now" for the layout tests: Monday 12 October 2026, 09:00 in Manila.
PlanHarness layoutHarness() => PlanHarness(now: '2026-10-12 01:00');

/// A week with every case the layouts must show. Today is Mon 12 Oct 09:00.
/// - Mon 06:00 Essay: missed.
/// - Mon 16:00 Reading, 45 min.
/// - Tue 16:00 Essay, and Tue 17:30 Reading, 45 min: Reading is covered
///   (45 + 45 >= 60).
/// - Wed 16:00 Essay, pinned: Essay is covered (60 + 60 = 120).
/// - Lab (90 min) has no session, so it is the tray's only entry.
/// Returns the task ids.
Future<({String essay, String reading, String lab})> seedWeek(
  WidgetTester tester,
  PlanHarness h,
) async {
  final ids = await seedStudent(tester, h);
  final lab = (await tester.runAsync(() async {
    final lab = await h.addTask('Lab', estimate: 90, date: '2026-10-30');
    // Missed (ended 07:00, now 09:00), and already answered: the rows below
    // were planned after it, so it raises no banner.
    h.advance(const Duration(milliseconds: -1));
    await h.addSession(ids.essay, '2026-10-12', 6, 0);
    h.advance(const Duration(milliseconds: 1));
    await h.addSession(ids.reading, '2026-10-12', 16, 0, minutes: 45);
    await h.addSession(ids.essay, '2026-10-13', 16, 0);
    await h.addSession(ids.reading, '2026-10-13', 17, 30, minutes: 45);
    await h.addSession(ids.essay, '2026-10-14', 16, 0, pinned: true);
    return lab;
  }))!;
  return (essay: ids.essay, reading: ids.reading, lab: lab.id);
}

/// A session across midnight (Tue 23:00 to Wed 01:00).
Future<void> addLateSession(
  WidgetTester tester,
  PlanHarness h,
  String taskId,
) => tester.runAsync(
  () => h.addSession(taskId, '2026-10-13', 23, 0, minutes: 120),
);

/// The grid and its parts, for assertions.
final gridFinder = find.byType(PlanTimeGrid);
final stripFinder = find.byType(DayStrip);
