import 'dart:isolate';

import 'package:semester_scheduler/semester_scheduler.dart' as sched;

/// Runs the scheduling engine. [PlanService] takes one so a test can swap it;
/// production uses [runSchedulerInIsolate].
typedef SchedulerRunner = Future<sched.ScheduleResult> Function(
  sched.SchedulerInput input,
);

/// Runs `plan()` in a short-lived isolate (`Isolate.run`), so a large term
/// never blocks the UI isolate and navigation stays usable while a plan is
/// generated (ARCHITECTURE §9). The input is plain immutable data and its zone
/// converter is built from a sendable offset function (SCHEDULING_ALGORITHM §1).
Future<sched.ScheduleResult> runSchedulerInIsolate(
  sched.SchedulerInput input,
) => Isolate.run(() => sched.plan(input));
