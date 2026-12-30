# semester_scheduler

Pure Dart scheduling engine for SemesterOS. It must never import Flutter, Drift or any platform code.
The specification lives in `../../docs/SCHEDULING_ALGORITHM.md`.

Entry point: `plan(SchedulerInput) -> ScheduleResult`. Inputs reference tasks and sessions by the caller's
opaque keys, instants are UTC epoch milliseconds, and the result holds structured reason codes only (no
user-facing text, no ids). Tests that need a time zone build an `OffsetZoneConverter` from
`package:timezone` offsets, so they pass with any host `TZ`.

```bash
dart test
TZ=Asia/Manila dart test
```
