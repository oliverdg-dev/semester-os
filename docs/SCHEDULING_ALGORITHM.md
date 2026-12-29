# SemesterOS Scheduling Algorithm

Status: specification written in Phase 0 (2026-10-12), implemented in Phase 3 in `packages/semester_scheduler` (pure Dart, no Flutter or database imports). Phase 3 batch 1 (2026-10-13) implemented the public API, time and DST handling, slot expansion, effort to schedule, horizon and scoring. Batch 2 (2026-10-13) implemented busy-time subtraction, greedy allocation, exam revision, pinned sessions and their conflicts, whole-term capacity and warnings, the §11 test list and the benchmark. Every rule below is implemented, and each is asserted by a test in `packages/semester_scheduler/test` (`required_tests_test.dart` maps every §11 item to a test; the reason codes' order and conditions are asserted in `allocation_test.dart`, group "reason codes"). Planted defects were used to confirm the allocation, busy-time, capacity, conflict and reason-code tests can fail. The app half (Phase 4, 2026-10-13): `test/features/planner/config_wiring_test.dart` parses §7 and checks that the `SchedulerConfig` and the four user settings `PlanService` hands to the engine equal the documented defaults and the stored settings row.

All weights and thresholds below are **heuristic defaults chosen by judgment, not scientifically validated**. They live in `SchedulerConfig` and are documented here; a test fails if the code defaults and this document disagree.

## 1. Contract

```
ScheduleResult plan(SchedulerInput input)
```

The function is pure and deterministic: identical input produces identical output, including order. It never generates ids, reads the clock or touches I/O; `now` and the time-zone converter are part of the input.

Conventions of the Dart API (`package:semester_scheduler`):

- Every instant is an `int` of UTC epoch milliseconds (`nowUtcMs`, `plannedStartUtcMs`, ...). Civil values are the package's own `CivilDate` and `CivilDateTime` (minute of day 0..1439); availability and exception bounds are minutes 0..1440 (1440 is the next midnight, so a window can run to midnight).
- Tasks and sessions are referenced by the caller's opaque string `key`s (unique within the input; duplicates throw `ArgumentError`). The output only echoes those keys. The app maps keys back to its ids and assigns new ids when a proposal is accepted.
- All input and output types are immutable plain data (collections are copied and unmodifiable) with value equality, so they can be sent to `Isolate.run` and two runs can be compared with `==`. The `ZoneConverter` passed in must be sendable too (an `OffsetZoneConverter` built from a top-level or static offset function is).
- `horizonStart` / `horizonEnd` are nullable: null means the default of §3. `settings` is required (no engine-side defaults for user settings).
- Constructors validate and throw `ArgumentError` with a developer message (negative effort, grade weight outside 0..100, `endMinute < startMinute`, a horizon that ends before it starts). These messages are the only English text in `lib/`; a test scans for any other string literal that contains letters.

### Input

| Field | Meaning |
|---|---|
| `now` | current instant (UTC) |
| `zone` | `ZoneConverter` for civil date/minute ↔ instant |
| `horizonStart`, `horizonEnd` | civil dates, inclusive |
| `tasks` | incomplete, non-deleted tasks: id, type, priority, gradeWeightPct?, deadline (civil date + minute), remainingEffortMinutes, createdAt |
| `sessions` | non-deleted existing sessions: taskId, plannedStart/End, status, isPinned, isAdHoc, segmentStartedAt?, accumulatedSeconds, startedAt?, endedAt? (the real interval of a completed or skipped session; when both are present they, not the planned times, are its busy interval), studiedMinutes? (minutes recorded as studied, ≥ 0; what a completed session counts toward its day) |
| `availability` | weekly windows (dayOfWeek, startMinute, endMinute, enabled) |
| `exceptions` | one-off busy windows (date, startMinute, endMinute) |
| `settings` | preferredSessionMinutes, breakMinutes, dailyLimitMinutes, examRevisionDays |
| `config` | `SchedulerConfig` (weights and limits, §7) |

### Output

| Field | Meaning |
|---|---|
| `sessions` | proposed sessions (taskId, start, end, reason codes); no ids |
| `unscheduled` | per task: minutes not placed + reason (`beyondPlanningWindow`, `notEnoughTime`, `noAvailability`) |
| `warnings` | `overdue(task)`, `deadlineAtRisk(task, minutesShort)`, `overloadedDay(date, minutesOver)`, `pinnedConflict(session, kind)`, `sessionAfterDeadline(session)`, `taskAlreadyComplete(session)`, `termOverload(minutesShort)` |
| `capacity` | whole-term capacity summary: available minutes vs required minutes |
| `explanations` | per proposed session: ordered reason codes with parameters for "Why here?". Implemented as `ProposedSession.reasons` rather than a separate list |

The result also carries `horizonStart`, `horizonEnd` (the horizon actually planned) and `earliestStartUtcMs` (now rounded up, §3).

Reason and warning names in code: reasons are `HighestScoreReason`, `OverdueReason`, `DeadlineSoonReason(daysLeft)`, `HighPriorityReason`, `HighImportanceReason(importance)`, `ExamRevisionWindowReason(daysBefore)`, `RevisionWindowExtendedReason`, `FitsBeforeDeadlineReason`, `SplitLargeTaskReason(part, total)`; warnings are `TaskOverdue(taskKey)`, `DeadlineAtRisk`, `OverloadedDay`, `PinnedConflict(sessionKey, kind)`, `SessionAfterDeadline`, `TaskAlreadyComplete`, `TermOverload`. Both are sealed classes, so the app's `switch` must be exhaustive. `PinnedConflictKind` is `outsideAvailability`, `overlapsBusyTime`, `overDailyLimit`, `afterDeadline`, `taskAlreadyComplete`.

### Pipeline

`plan()` runs six stages; each is a small function that is tested on its own.

1. Horizon (`resolveHorizon`, §3).
2. Slots (`expandFreeSlots`, §4 steps 1-3 and 5).
3. Effort to schedule (`effortToSchedule`, §2).
4. Score and order (`rankTasks`, §5).
5. Allocate (`allocate`): greedy day-by-day placement (§5). Sessions come out in chronological order.
6. Report (`buildCapacityReport`, `sessionWarnings`): whole-term capacity, unscheduled reasons, `deadlineAtRisk`, `overloadedDay`, `termOverload` (§6) and the warnings about existing sessions (pinned conflicts, completed tasks, sessions after the deadline; §5, "Pinned sessions").

Slots are expanded from the horizon start to the end of the term (§6), not only to the horizon end, so the whole-term check and the scoring pressure see free time beyond the 8-week cap; allocation only uses slots inside the horizon. Warnings come out in a fixed order: `TaskOverdue` (earliest deadline first), existing-session warnings (by session start, then key, then kind), `OverloadedDay` (by date), `DeadlineAtRisk` (by deadline, createdAt, key), `TermOverload`.

The engine emits **structured reason codes only**. The app renders all user-facing copy, so the engine contains no English messages and can be localized later.

## 2. Effort

```
remainingEffort(task) = max(0, estimatedMinutes
                              − Σ actualMinutes of its completed and skipped sessions
                              − elapsed minutes of its active/paused session)

effortToSchedule(task, horizon) = max(0, remainingEffort
                              − Σ planned minutes of its pinned, not begun sessions with plannedStart ≥ now
                              − Σ planned minutes not yet studied of its running session, and of its
                                  paused and pinned, begun sessions with plannedEnd > now
                              − Σ planned minutes of its unpinned planned sessions outside the horizon)
```

The app computes `remainingEffort`; the engine computes `effortToSchedule`. A short-horizon run ("Plan this week") therefore never duplicates work already planned later (rule 5).

Precise rules (implemented):
- **Begun sessions** (running, paused, or set aside: planned with study behind it, `startedAt` or `accumulatedSeconds`, "Pause and switch"). The one rule, shared with the app (`lib/src/begun.dart`): a running one, and a paused or set-aside one whose `plannedEnd` is after now, covers its planned minutes minus the whole studied minutes (never below 0); from `plannedEnd` on, a paused or set-aside one covers nothing. A running one covers the rest of its plan also past its end. The studied minutes are already gone from `remainingEffort`, so nothing is planned twice. The app passes every set-aside session as pinned, whatever the stored pin says. Completed and skipped sessions cover nothing.
- A pinned planned session that was never begun is subtracted when `plannedStart ≥ now` (the raw `now`, not the rounded one), inside the horizon or not. One that started before now is missed work and is **not** subtracted.
- An unpinned planned session is subtracted only when `plannedStart ≥ now` **and** the civil date of its start (in the run's zone) lies outside `[horizonStart, horizonEnd]`. Unpinned sessions inside the horizon are replaced by the proposal; unpinned sessions already in the past are missed and not subtracted.
- Planned minutes are whole real minutes (`floor((end − start) / 60 s)`). The result is clamped at zero: effort exactly consumed or over-consumed schedules nothing, never a negative amount.
- Sessions of tasks that are not in the input (completed or deleted) are ignored here; the session conflict stage reports them (§5, "Pinned sessions").

## 3. Horizon

- Default for "Generate plan": today through `max(latest incomplete deadline date, today + 6, latest date of an upcoming planned session the plan may replace)`, capped at `today + 55` (8 weeks).
- "Plan this week": today through today + 6.
- Generated sessions never start before `now` rounded up to the next 5 minutes.

Precise rules (implemented):
- The session term (status planned, not pinned, not ad-hoc, starting at or after `now`; 2026-12-23): when a deadline moves earlier or a task is completed, old sessions can lie past every deadline. Outside the horizon they would count as planned work (§2) and never be replaced, so the task would not be re-planned in full. An explicit end ("Plan this week") does not stretch: sessions past it stay, count as planned work and block their time.
- "Today" is the civil date of `now` in the converter's zone. No tasks and no upcoming sessions, or only overdue tasks, give today..today+6 (a past deadline never shortens the horizon). A deadline exactly on `today + 55` is kept; later ones are capped. The cap is `SchedulerConfig.defaultHorizonCapDays`.
- An explicit `horizonStart` or `horizonEnd` replaces that default and is **not** capped (the caller chose it). If an explicit start puts the default end before the start, the horizon is one day.
- Rounding works on absolute time: `ceil(now / 5 min) × 5 min`, so 11:57 becomes 12:00, exactly 12:00:00.000 stays, and 12:00:00.001 becomes 12:05. This equals wall-clock rounding for every zone whose offset is a multiple of 5 minutes. Slots are cut at the rounded value; the rounded instant is also returned as `earliestStartUtcMs`.
- Tasks whose deadline is after `horizonEnd` are labeled **planned later (from <date>)** (`beyondPlanningWindow`, `plannedLaterFrom` = the day after the horizon end) when the whole-term capacity check (§6) says they fit, and **notEnoughTime** when it does not.

## 4. Free time (slot expansion)

For each civil date in the horizon:
1. Take enabled availability windows for that weekday.
2. Subtract that date's exceptions.
3. Convert to instants with the zone converter (DST rules in §8).
4. Subtract busy time: pinned sessions, ad-hoc sessions, completed/skipped sessions on that date, and a running session's (and a paused one's, until its end) interval `[now, max(plannedEnd, now + remaining planned minutes)]`, each padded by `breakMinutes` on both sides.
5. Drop everything before `now` (rounded up to 5 minutes).

Unpinned planned sessions inside the horizon with `plannedStart ≥ generatedAt` are **not** treated as busy: the proposal replaces them.

Precise rules for steps 1-3 and 5 (`expandFreeSlots`):
- Windows of the same weekday are unioned: overlapping or touching windows become one slot. A zero-length window or exception is ignored.
- Exceptions are subtracted in **civil minutes** before conversion. An exception that only touches a window edge removes nothing; one that covers the window leaves no slot.
- Each remaining civil range `[start, end)` is converted by converting its start and its end separately (§8), so its length is real elapsed time. A range that collapses to zero or negative length is dropped. A window ending at minute 1440 ends at the next local midnight.
- A slot straddling the rounded `now` is cut at it; slots ending at or before it are dropped. Slots keep the civil date of the window they came from, and the result is sorted by start instant.

Busy time (step 4, `collectBusyTime`, `paddedUnion`, `subtractBusy`), by session status:
- `planned`: blocks its planned interval when it is pinned or ad-hoc (always), or when it starts at or after `now` and its start date is outside the horizon (it stays; the proposal does not replace it). An unpinned planned session inside the horizon, or one that already started before `now` (missed), blocks nothing.
- `active`, and `paused` with `plannedEnd > now`: block `[now, max(plannedEnd, now + remaining)]`, where remaining is the planned time minus the elapsed time (`accumulatedSeconds` plus the running segment, never negative). A running session that overran therefore blocks nothing beyond `now`, but its break still applies. A paused one past its end blocks only its planned interval, as a set-aside one does.
- `completed`: blocks its real interval `[startedAt, endedAt]` when both are known, else its planned interval (what it counts toward the day is different, see below). `skipped`: the same (the slot stays blocked, studied or not).
- Every blocking interval is widened by `breakMinutes` on both sides before it is cut out of the slots. The break also carries across slots and days: the next generated session starts at least `breakMinutes` after the previous generated one ended, even when a new window opens earlier. Windows themselves are not padded, so a session may start at a window's first minute and end at its last.
- Generated sessions start and end on whole minutes.

The daily budget (`dailyLimitMinutes` minus what is already counted on that civil day) counts: the studied minutes of completed and skipped sessions (rule below; a skipped one with none recorded counts 0), the greater of planned and elapsed minutes of a running session and of a paused one before its end (on today), and planned minutes of upcoming (start at or after `now`) pinned, ad-hoc and out-of-horizon sessions that were never begun. A set-aside session, and a paused one from its end on, counts from its real start by the rule below: the greater of planned and studied minutes while its end is ahead, only the studied minutes after. Missed sessions count nothing. A session crossing midnight is split between the two days. The same sessions (except skipped and lapsed or past set-aside ones) count toward the task's sessions that day.

The limit is about study, so a completed or skipped session counts `studiedMinutes` (when none were recorded, a completed one its planned minutes and a skipped one nothing; 0 counts 0), never the time it was left open or paused. The minutes run on from the real start (`startedAt`, else the planned start) and are split at local midnight. They never pass the earlier of the day the real interval ends (`endedAt`) and the day the planned length, run from that start, ends; what is left stays on that day. The app's Plan totals (`dayLoadMinutes`) and time edits (`checkPlacement`) use the same rule. A completed session with a non-empty busy interval still counts as one of its task's sessions on its start day, also with 0 studied minutes.

Two limits of this rule are kept. Study that runs on past a planned block ending before midnight counts wholly on the day the block ends: a session started at 23:00, planned for 30 minutes and finished at 02:00 with 180 studied counts 180 on the first day and 0 on the next. And the Plan draws a block at its planned length, so it can draw a completed block past midnight on a day whose load is 0.

## 5. Prioritization and allocation

### Score

For a task on a given civil day `d`:

```
daysLeft   = max(0, deadlineDate − d)                         (civil days)
urgency    = 1 / (1 + daysLeft)                               ∈ (0, 1]
priority   = {low: 0.25, medium: 0.5, high: 1.0}
importance = gradeWeightPct / 100 if set, else type default:
             exam 0.8, project 0.6, quiz 0.4, assignment 0.4, reading 0.2, other 0.2
pressure   = clamp(effortToSchedule / max(1, free minutes from d to the deadline), 0, 1)

score = 0.40·urgency + 0.20·priority + 0.15·importance + 0.25·pressure
```

Ordering on each day: overdue tasks first, then descending score, then earlier deadline, then earlier `createdAt`, then id (lexicographic). The last two make ties deterministic.

Precise rules (implemented in `scoreTask`, `rankTasks`, `compareRanked`):
- "Id" is the caller's task `key`, compared as a plain string (UTF-16 code units, so `"10" < "2"`).
- Scores are compared on a 1e-9 grid (`round(score × 1e9)`), so floating-point noise cannot decide an order that should fall through to the tie-breaks, and the comparison stays transitive.
- A grade weight of 0 % is a real weight (importance 0), not "unset". Importance is therefore `gradeWeightPct / 100` whenever the field is non-null.
- `daysLeft` is never negative (an overdue task has urgency 1). Pressure uses the free minutes from the start of day `d` to the deadline instant, counted from the slots of the run (so after the rounded `now`); no free time with effort left gives pressure 1, no effort gives 0.
- A deadline *exactly* at `now` is not overdue; one minute earlier is.
- Config weights are used as given. The defaults sum to 1 so scores stay in [0, 1]; a test checks the code defaults against this document.

### Allocation (greedy, day by day)

```
for each civil day d in horizon (ascending):
  dayBudget = dailyLimitMinutes − minutes already busy on d (pinned, ad-hoc, completed, active)
  for each free slot on d (ascending start):
    while slot has ≥ minSessionMinutes and dayBudget ≥ minSessionMinutes:
      candidates = tasks with effortToSchedule > 0
                   and deadline instant ≥ slot cursor + minSessionMinutes
                   and sessionsToday(task) < maxSessionsPerTaskPerDay
                   and (task.type != exam or d ≥ deadlineDate − examRevisionDays or revisionWindowExhausted(task))
      if none: break
      task  = highest-ordered candidate (score order above)
      len   = min(preferredSessionMinutes, effortToSchedule(task), slot remaining, dayBudget,
                  minutes until task deadline)
      if len < minSessionMinutes: mark candidate exhausted for this slot; continue
      emit session(task, cursor, cursor + len, reasons)
      cursor += len + breakMinutes; dayBudget −= len; effortToSchedule(task) −= len
```

- Large tasks split naturally into `preferredSessionMinutes` chunks across days (rule 7); `maxSessionsPerTaskPerDay` spreads work instead of cramming.
- Exam revision (rule 8): exam sessions are placed inside the `examRevisionDays` window before the exam; if that window cannot hold the effort, the window is extended earlier day by day (`revisionWindowExtended` reason) before reporting `notEnoughTime`.
- Sessions never end after their task's deadline instant.
- Completed tasks are never inputs (rule 3); completed and skipped sessions are busy time and are never moved (rule 4).
- Pinned sessions are never moved, deleted or overlapped; rules 1 and 6 constrain generated sessions only. A pinned session that now violates availability, an exception, the daily limit or its deadline stays and produces `pinnedConflict(kind)` with an Unpin action (a begun one: Details, never Unpin).

Precise rules (`allocate`, `sessionLength`):
- **Order.** Tasks are re-ranked at the start of each day (§5 score, with the task's current remaining effort); within the day the order is fixed and each placement takes the first task that can still be placed. Overdue tasks (`deadline < now`) have no deadline limit: they are placed first, in the earliest free slots, and their sessions carry only the `overdue` reason. They never give `deadlineAtRisk`, `afterDeadline` or `sessionAfterDeadline`.
- **Session length.** A session is `min(preferredSessionMinutes, effort left, slot remaining, day budget, minutes to the deadline)`, with these rules about fragments: (1) it is never shorter than `min(minSessionMinutes, effort left)`, so a task whose whole remaining effort is below the minimum still gets one short session; (2) a split never leaves a remainder below `minSessionMinutes`: when it would, the session absorbs the remainder if the slot, budget and deadline allow (so it can exceed the preferred length by less than `minSessionMinutes`: 70 minutes of effort is one 70-minute session, 75 is 60 + 15), otherwise it is shortened so the remainder is exactly `minSessionMinutes`; (3) if neither works (for example 20 minutes of effort and 18 minutes of room) the task is skipped for that slot and tried in the next.
- **Deadline.** Sessions end at or before the deadline instant. A deadline at 00:00 excludes that whole day; a deadline at 23:59 allows a session to end at 23:59 (never at 24:00); a deadline inside a slot cuts the last session there.
- **Max sessions per task per day** counts proposed sessions plus the existing counted sessions of that task on that day.
- **Exam window.** `examRevisionDays` before the exam's deadline date is the nominal start (0 days: the exam day alone). The window is extended earlier one day at a time while the free capacity in it (per day: free slot minutes capped by the day's remaining budget, ignoring other tasks; the exam day only up to the deadline) is below the effort, down to the first plannable day (today, or the horizon start). Exam sessions are placed only on or after the (extended) start; sessions on days before the nominal start carry `revisionWindowExtended` followed by `examRevisionWindow(daysBefore)`. A window that cannot hold the effort even from today is impossible: whatever fits is placed and the rest is reported `notEnoughTime` with `deadlineAtRisk`. An exam whose window starts after the horizon end is not placed now (it is reported planned later when the term has room, §6). The window ignores competition from other tasks, so a crowded window can still leave exam effort unplaced; that shows up as `notEnoughTime`.
- **Far-future exams.** Days after the last free slot add nothing to a window, so an exam due far in the future (even year 9999) does not walk back day by day.

### Pinned sessions (E10)

`sessionWarnings` judges planned sessions that start at or after `now`; a session already past its start is missed history, not a plan. Existing sessions are never changed, deleted or moved: a conflict is reported and the session stays, and the proposal is planned around it.
- A pinned session of a task that is not in the input (completed) gives `PinnedConflict(taskAlreadyComplete)` and nothing else; an unpinned one gives `TaskAlreadyComplete(session)`.
- Otherwise a pinned session gives one `PinnedConflict` per kind that applies, in this order: `outsideAvailability` (not wholly inside the enabled weekly windows of the dates it touches; windows touching across midnight count as one; **ad-hoc sessions are exempt**), `overlapsBusyTime` (overlaps an availability exception, or another session's raw busy interval, including another pinned session; both are reported; touching is not overlapping; a session never overlaps itself), `overDailyLimit` (the day's counted minutes, taken in start order, pass the limit at this pinned session), `afterDeadline` (it ends after the task's deadline; ending exactly at it is fine).
- Spacing closer than the break is not a conflict for pinned sessions (it is the user's choice); the break is only kept for generated sessions.
- An unpinned planned session that ends after its task's deadline gives `SessionAfterDeadline(session)`, whether or not the proposal replaces it (the warning describes the existing state). Overdue tasks have no deadline to break.
- The app's "Unpin" action is available on every `PinnedConflict` except one about a begun session (ARCHITECTURE §7); the session key is in the warning.

### Reason codes on each proposed session

The app stores them with each accepted session as codes (ARCHITECTURE §5), all but `highestScore`, `fitsBeforeDeadline` and `splitLargeTask`, and works out the day counts again when they are read.

`highestScore`, `overdue`, `deadlineSoon(daysLeft)`, `highPriority`, `highImportance(weight)`, `examRevisionWindow(daysBefore)`, `revisionWindowExtended`, `fitsBeforeDeadline`, `splitLargeTask(part, total)`. The "Why here?" line renders the first two.

Order and conditions (`allocate`):
1. Overdue task: `overdue` only (plus the split code below).
2. Exam: `revisionWindowExtended` (only on days before the nominal window start), then `examRevisionWindow(daysBefore)`.
3. `deadlineSoon(daysLeft)` when the deadline is within `deadlineSoonDays` days (`daysLeft` is at least 0).
4. `highPriority` when the priority is high; `highImportance(importance)` when the importance (§5) is at least `highImportanceThreshold`.
5. `highestScore` when the task is first in that day's ranking and at least two tasks competed that day.
6. `splitLargeTask(part, total)` when the task has more than one proposed session in this result (parts numbered by start time).
7. `fitsBeforeDeadline` closes the list of every session whose task is not overdue, so the list is never empty.

## 6. Capacity and warnings

- **Whole-term capacity** (no 8-week cap; `TermCapacity`, `termEnd`): the usable minutes from now to the end of the term versus Σ `effortToSchedule` over all incomplete tasks (overdue tasks included). Shortfall → `termOverload(minutesShort)`; `capacity.availableMinutes` and `requiredMinutes` are these two numbers. Usable minutes are counted per civil day as `min(free slot minutes after availability, exceptions and busy time, remaining daily budget)`. The figure is optimistic (it ignores break spacing and unusable fragments), so a reported shortfall is real. The term ends at the latest deadline instant of a task that still has effort; with an overdue task that has effort, or with no such task, it reaches at least the end of the horizon; it never reaches past `today + termCapacityCapDays` unless the horizon itself does. It starts at today (or the horizon start when that is later).
- **Unscheduled reasons**, per task, for the effort left after allocation, in priority order:
  - `noAvailability` when the student has no enabled availability window at all (windows swallowed by exceptions are `notEnoughTime`, not this);
  - `beyondPlanningWindow` (with `plannedLaterFrom` = the day after the horizon end) when the deadline is after the horizon and the task fits the whole term: everything due no later than it, plus all overdue effort, is at most the term capacity up to its deadline (an earliest-deadline-first check, so a task is only "planned later" when it can be);
  - `notEnoughTime` otherwise.
- **Deadline at risk**: after allocation, a task that is not overdue, has effort left and a deadline inside the horizon → `deadlineAtRisk(task, minutesShort)` (`minutesShort` = effort left) and an unscheduled entry. A deadline after the horizon never gives this warning (the task is planned later or `notEnoughTime`).
- **Overloaded day** (`overloadedDay(date, minutesOver)`), from today onward, as the sum of two parts: (1) the study already on the day (studied minutes of completed and skipped sessions, plus running, paused, set-aside, pinned and ad-hoc ones, as in §4) exceeds `dailyLimitMinutes` → the excess; (2) the daily limit, not free time, stopped the allocation (less than `minSessionMinutes` of the limit left and free slot time unused) on a day within `overloadLookaheadDays` before the deadline of a task that still has effort left → that effort, added to the day closest to the deadline on which this happened (each task is blamed on one day only). Proposed sessions never exceed the limit, so (1) can only come from existing sessions.
- **Overdue**: deadline instant < now → `overdue(task)`; scheduled at the earliest free slots (no deadline limit).
- **Session after deadline**: an existing unpinned planned session that now ends after the task's deadline → `sessionAfterDeadline`; a pinned one gives `PinnedConflict(afterDeadline)` (§5, "Pinned sessions"). A deadline change regenerates the task's full span in the next proposal.
- **No availability at all**: every task unscheduled with `noAvailability` (and `termOverload` and `deadlineAtRisk` follow from the numbers).

Nothing is ever silently dropped (rule 10): every minute of effort is either in a proposed session, in an existing session, or in `unscheduled` with a reason. A property test checks `placed + unscheduled = effortToSchedule` for every task in every generated scenario.

## 7. Configuration (`SchedulerConfig`)

| Key | Default | Notes |
|---|---|---|
| `weights.urgency` | 0.40 | heuristic |
| `weights.priority` | 0.20 | heuristic |
| `weights.importance` | 0.15 | heuristic |
| `weights.pressure` | 0.25 | heuristic |
| `priorityValues` | low 0.25, medium 0.5, high 1.0 | heuristic |
| `typeImportance` | exam 0.8, project 0.6, quiz 0.4, assignment 0.4, reading 0.2, other 0.2 | used when gradeWeightPct is unset |
| `minSessionMinutes` | 15 | shorter fragments are not scheduled |
| `maxSessionsPerTaskPerDay` | 2 | spreads work |
| `defaultHorizonCapDays` | 55 | 8 weeks |
| `startRoundingMinutes` | 5 | generated sessions start at now rounded up to this many minutes |
| `overloadLookaheadDays` | 2 | for `overloadedDay`: a full day within this many days before a task's deadline is blamed for its leftover effort |
| `deadlineSoonDays` | 2 | a session gets the `deadlineSoon` reason when its task is due within this many days |
| `highImportanceThreshold` | 0.6 | a session gets the `highImportance` reason when the task importance is at least this |
| `termCapacityCapDays` | 730 | the whole-term check looks at most this far past today (two years), so a far-future deadline cannot make it loop |

User settings that feed the engine: preferred session length, break length, daily limit, exam revision days, availability and exceptions.

## 8. Time and DST

The engine works in civil dates and minutes-of-day and converts through the injected `ZoneConverter`:
- Nonexistent local time (spring forward): moves forward to the first valid minute.
- Ambiguous local time (fall back): uses the earlier occurrence.
- Durations are real elapsed minutes; a window that spans a DST jump is shorter or longer accordingly.
- `ZoneConverter` is an abstract interface in the package (`toInstant`, `fromInstant`, `offsetAt`). The package also ships `OffsetZoneConverter`, which implements the two rules above from a function "UTC offset at an instant"; the app feeds it the OS offsets and the tests feed it `package:timezone` offsets (America/New_York, Europe/London, Asia/Manila). The rules therefore live in one place and no test depends on the host zone.
- Worked consequences (2026): New York spring-forward Sunday 8 March is 23 h (02:00-02:59 does not exist; 02:30 is 03:00 EDT = 07:00Z) and fall-back Sunday 1 November is 25 h (01:30 means 01:30 EDT = 05:30Z). London 29 March is 23 h and 25 October is 25 h. A window 01:00-05:00 on the New York spring day is 3 real hours; a window 00:00-03:00 on the fall day is 4 real hours.
- A window wholly inside a spring-forward gap collapses to nothing. A window inside the fall-back overlap uses the first occurrence only.
- Because an exception's start and end are converted separately, an exception whose end falls after the fall-back overlap also covers the repeated hour (busy 01:30 EDT to 02:00 EST is 90 real minutes for a 30-civil-minute exception). This errs on the side of less study time, never a session on busy time.
- Tests construct explicit America/New_York and Europe/London transition dates and pass with the host set to any zone (`TZ=UTC`, `TZ=Asia/Manila`).

## 9. Performance

The engine runs in `Isolate.run` with plain input types. Budget: 200 tasks over a 16-week term in under 500 ms on CI (`test/benchmark_test.dart`, tag `benchmark`, also part of the default `dart test`; run alone with `dart test -t benchmark`). The scenario is a seeded generator (`test/support/benchmark_input.dart`): 200 tasks (10 % exams, projects, quizzes, assignments, readings) with deadlines over 16 weeks, three weekday windows and a weekend window, 25 exceptions, 40 completed, 25 pinned and 80 earlier planned sessions. Measured on 2026-10-13 on the development Mac (Dart VM, JIT, first call in the process): 53 ms for the default 8-week horizon (322 sessions, 118 unscheduled), about 10 ms warm. Complexity is O(days × (slots + candidate tasks × slots)) with small constants: tasks are re-ranked once per day with free-time lookups over the slot list.

## 10. Considered alternatives (deferred)

- **Daily effort budgets instead of time slots** ("today: 90 min Chem lab, 45 min reading"). More robust to missed sessions and simpler, but answers "what do I do next" less concretely. Revisit with tester feedback; the engine could emit budgets as a projection of slots.
- **On-device models** (Apple Foundation Models, Android on-device GenAI) for syllabus parsing or explanation wording. Free, offline and keyless on supported devices; deferred because coverage is limited and the rule-based path must exist anyway. "Gemini APIs" in the brief's ban means cloud APIs.
- **Optimization solvers** (ILP/CP) for globally optimal plans. Rejected for v1: harder to explain, harder to keep deterministic and fast on phones.

## 11. Required tests

Brief list: no tasks; no available time; overdue tasks; equal priorities (tie-break order); long tasks (splitting); insufficient weekly capacity; existing completed sessions; exam revision windows; deadline collisions; day and week boundaries; DST transitions (both directions, two zones); skipped sessions; changed availability; repeated identical generation (byte-equal outputs, no ids); no overlaps; no scheduling of completed tasks.

Added by review: pinned preservation, overlap and break spacing around pinned, daily-limit accounting with pinned, pinned conflict cases (availability changed, limit lowered, deadline moved before it); exceptions splitting a window, covering a day, overlapping a pinned session; one-week run over an 8-week plan schedules only unallocated minutes; no session before now (generate at 15:00); all-overdue horizon; 8-week cap; both unscheduled reasons; exam 12 weeks out labeled planned later; over-full term reports `termOverload`; grade weight set/unset; missed pinned session not subtracted; deadline moved earlier flags sessions after deadline; active session interval treated as busy; benchmark; config defaults match this document.
