# SemesterOS Architecture

Status: design document written in Phase 0 (2026-10-12). No application code exists yet. Every section describes the target; implementation phases must keep it accurate.

## 1. Principles

1. **Offline and free.** Every core feature works with no network, no account, no API key. The app never sends academic or personal data anywhere.
2. **Pure scheduler.** The scheduling engine is a pure Dart package with no Flutter, Drift or platform imports. Same input, same output.
3. **One way in to the database.** Only repositories touch Drift. Presentation code never imports `data/` or Drift.
4. **Never silently change the plan.** Generated plans are proposals; only an explicit Accept writes them, atomically.
5. **Explicit over clever.** Boring, proven packages; one code generator (Drift); small files with one job.

## 2. Repository layout

```
semester-os/
  lib/
    main.dart                 bootstrap: DbGuard, AppHost (app or recovery screen), error hooks
    app/                      app.dart, router.dart (route-name constants), theme/ (tokens)
    core/
      database/               AppDatabase (Drift), tables, triggers, DbGuard, DbFiles (move/restore), migrations
      errors/                 Failure hierarchy with SEM-* codes, ring buffer, diagnostics
      time/                   Clock provider, civil_time.dart (CivilDate, CivilDateTime), zone_converter.dart (ZoneConverter)
      config/                 AppLimits (app-level tunables and value ranges)
      domain/                 pure-Dart shared value types (TaskStatus, SessionStatus, ThemePreference), UndoToken/UndoRegistry, field validation (FieldIssue)
      dev/                    SeedSemester: the deterministic sample semester (tests and the debug Developer menu)
      widgets/                AppScaffold, AdaptiveNavigation, PageHeader, EmptyState, ErrorState,
                              WarningRow/WarningBadge, MiniSessionBar, PrimaryActionButton
    features/
      onboarding/ dashboard/ subjects/ tasks/ planner/ availability/
      sessions/ insights/ settings/
        <feature>/presentation/   screens, widgets (no data/ or drift imports)
        <feature>/application/    Riverpod providers, services (PlanService, SessionService, ...)
        <feature>/domain/         entities, value objects, pure rules
        <feature>/data/           repositories over core/database
  packages/
    semester_scheduler/       pure Dart: inputs, scoring, slot expansion, allocation,
                              capacity check, reason codes, SchedulerConfig
  test/                       unit + widget tests (fixtures/ shared seed data)
  integration_test/           core journey
  drift_schemas/              committed schema snapshots (app_database/drift_schema_v1.json)
  tool/                       bootstrap.sh, check.sh, gen.sh, test_integration.sh
  docs/                       this folder
```

## 3. Component diagram

```
  ┌──────────────────────────── Flutter app (lib/) ─────────────────────────────┐
  │ app/: router, theme tokens, ProviderScope (retry policy)                     │
  │                                                                              │
  │ features/*/presentation ──watch──▶ features/*/application (Riverpod 3)       │
  │        │ layer test: no data/ or drift imports            │                  │
  │        ▼                                                  ▼                  │
  │ core/widgets                          PlanService ──Isolate.run──▶ packages/semester_scheduler
  │                                       SessionService                (pure Dart, civil time,
  │                                       BackupService                  reason codes, no ids)
  │                                       ProposalDiff                        ▲
  │                                            │                              │ SchedulerInput
  │                                            ▼                              │ (plain, sendable)
  │ features/*/data repositories ──▶ core/database (Drift AppDatabase) ───────┘
  │        base query filters deletedAt       triggers bump DataVersion
  │                                                                              │
  │ SQLite file (WAL) ◀── DbGuard: user_version + quick_check before Drift opens │
  │        ├── recovery screen (Restore / Start fresh moves db + -wal + -shm)    │
  │        └── VACUUM INTO semesteros.db.bak before any migration                │
  │ core/errors ──▶ ring buffer (code, type, frames only) ──▶ Settings > About   │
  └──────────────────────────────────────────────────────────────────────────────┘
       NotificationService (Phase 7) ◀── PlanService "plan accepted" events
```

Dependency rules (enforced by a unit test that scans imports):
- `presentation/` may import `application/`, `domain/`, `core/widgets`, `app/theme`. Never `data/`, never `package:drift`.
- `application/` may import `domain/`, `data/`, `core/*`, `packages/semester_scheduler`.
- `domain/` imports only Dart core, the pure-Dart parts of `core/` (`config`, `domain`, `time`), other features' `domain/` and `packages/semester_scheduler` value types (`show` the names it needs: the scheduler package also exports its own civil-time types).
- `packages/semester_scheduler` imports only Dart core, `package:clock`/`package:timezone` in tests. No Flutter.

## 4. Stack and versions

Pinned toolchain: **Flutter 3.47.7, Dart 3.13.5** (observed after the 2026-10-12 upgrade). `.fvmrc` pins it; CI reads the same file.

| Package | Use | Resolved (Phase 1, 2026-10-12) | License | Account/service needed |
|---|---|---|---|---|
| drift / drift_dev / build_runner | SQLite ORM, codegen | 2.35.2 / 2.35.1 / 2.16.2 | MIT / MIT / BSD-3 | none |
| sqlite3 | native SQLite (bundled by the package's build hook; `sqlite3_flutter_libs` is end-of-life and not used) | 3.7.0 | MIT | none |
| flutter_riverpod | state | 3.4.3 (stay on ^3; 4.0 may come) | MIT | none |
| go_router | navigation | 18.0.2 | BSD-3 | none |
| path_provider / path | database location | 2.1.6 / 1.9.1 | BSD-3 | none |
| clock | injectable time | 1.1.3 | Apache-2.0 | none |
| timezone (scheduler dev dependency) | IANA rules for tests | 0.11.2 | BSD | none |
| uuid | ids | 4.6.0 | MIT | none |
| intl | dates, numbers | 0.20.3 | BSD-3 | none |
| fl_chart | insights charts | 1.2.0 | MIT | none |
| cupertino_icons | iOS icons (BD6), added Phase 2 | 2.0.0 (flutter.dev, 160/160 points) | MIT | none |
| flutter_lints | lints | 6.0.0 | BSD-3 | none |
| flutter_local_notifications | reminders | added in Phase 7 | BSD-3 (re-check then) | none |
| file save/pick | backup export/import | chosen in Phase 7 spike | to verify | none |

Licenses, pub points and publishers were checked on pub.dev (API `/api/packages/<name>` and `/score`) before adding each package; `timezone` reports no score, so its LICENSE file was read directly (BSD, Dart team). Each later package gets the same check.

Conventions:
- Riverpod 3 **without** code generation. ProviderScope sets `retry: null` for UI providers and at most one retry for database reads. Timer state derives from persisted timestamps, never from ticking listeners.
- GoRouter with route-name constants in `app/router.dart`; no typed-route codegen.
- `flutter_lints` (+ project rules in `analysis_options.yaml`).
- Drift is the only code generator. Generated files are gitignored and rebuilt by `tool/bootstrap.sh`, `tool/gen.sh` and CI (`dart run build_runner build`).

## 5. Database design (schema v1)

Schema v1 holds every column v1 needs, so v1 ships at schema version 1 with no follow-up migration. All ids are UUID v4 text. Timestamps (`createdAt`, `updatedAt`, `deletedAt`, session instants) are UTC epoch milliseconds. **Civil values** (deadlines, availability, exceptions) are stored as ISO date text plus minutes-of-day integers so they mean the same local time after a time-zone change.

| Table | Columns |
|---|---|
| `subjects` | id, name (≤100), courseCode? (≤20), colorIndex (0-9, subject palette), createdAt, updatedAt, deletedAt? |
| `tasks` | id, subjectId? → subjects, title (≤200), description? (≤5000), type (assignment, project, quiz, exam, reading, other), deadlineDate (ISO date), deadlineMinute (0-1439; date-only entry = 1439 = 23:59), estimatedMinutes, priority (low, medium, high; default medium), gradeWeightPct? (0-100), status (incomplete, inProgress, completed), completedAt?, createdAt, updatedAt, deletedAt? |
| `milestones` | id, taskId → tasks, title (≤200), isCompleted, sortOrder, createdAt, updatedAt, deletedAt? |
| `availability` | id, dayOfWeek (1-7, ISO), startMinute, endMinute (> startMinute), isEnabled, createdAt, updatedAt, deletedAt? |
| `availability_exceptions` | id, date (ISO), startMinute, endMinute, note? (≤200), createdAt, updatedAt, deletedAt? |
| `study_sessions` | id, taskId → tasks, plannedStart, plannedEnd (UTC epoch), status (planned, active, paused, completed, skipped), isPinned (default false), isAdHoc (default false), startedAt?, endedAt?, segmentStartedAt?, accumulatedSeconds (default 0), actualMinutes?, createdAt, updatedAt, deletedAt? |
| `settings` | single row (id = 1): preferredSessionMinutes, breakMinutes, dailyLimitMinutes, themeMode, notificationsEnabled, showTaskNamesInNotifications, weekStartDay (default 1 = Monday), defaultEstimate{Assignment 120, Project 360, Quiz 90, Exam 240, Reading 60, Other 60}, significantDiffPct (25), significantDiffMinutes (30), examRevisionDays (7), lastSuccessfulExportAt?, backupNudgeDismissedAt?, onboardingCompletedAt?, updatedAt |
| `estimate_calibration` | taskType (PK), lastAppliedAt?, dismissedAtQualifyingCount? |
| `data_version` | single row (id = 1): value (int), bumped by triggers |

`settings.onboardingCompletedAt` holds the first-run state in one nullable integer (no schema change; built 2026-12-22, `lib/features/onboarding/domain/onboarding.dart`): `NULL` never started (onboarding is then offered only when the install holds no study time, busy time, subject, task or session, deleted rows included, so an install from an earlier build never sees it), `0` started and not finished (offered again from the study times step after a restart), a negative value "Skip for now" at that instant (milliseconds, negated; Today shows "Edit study times" while it holds and the times are unchanged), a positive value finished at that instant. Every write checks the stored value inside its transaction, so a double tap, Back or a restart never writes twice. The backup format (§11) carries the integer as it is.

Constraints and indexes:
- Foreign keys on; deletes are soft (see §8), so `ON DELETE` is `RESTRICT` to catch bugs.
- `one_live_session`: `CREATE UNIQUE INDEX one_live_session ON study_sessions((1)) WHERE status IN ('active','paused') AND deleted_at IS NULL` (via `customStatement`).
- Indexes: `study_sessions(plannedStart)`, `study_sessions(taskId, status)`, `tasks(deadlineDate)`, `tasks(subjectId)`, `tasks(status)`.
- `CHECK` constraints for minute ranges, enum values and `endMinute > startMinute`.
- Triggers `AFTER INSERT/UPDATE/DELETE` on `tasks`, `study_sessions`, `availability`, `availability_exceptions`, and `AFTER UPDATE OF <scheduling columns>` on `settings`, increment `data_version.value`. Theme, notification, nudge, export-time and calibration writes do not bump it.
- Tables are in `lib/core/database/tables.dart`; the partial index, other indexes and the DataVersion triggers are in `lib/core/database/schema.drift`. CHECK bounds are literal strings (so Drift records them in the snapshot) and `test/core/database/schema_test.dart` checks them against `AppLimits` and the enums.
- The schema snapshot `drift_schemas/app_database/drift_schema_v1.json` is committed and `test/drift/app_database/schema_snapshot_test.dart` fails when the code's schema differs from it (columns, CHECKs, indexes, triggers).

## 6. Time model

- `Clock` comes from `package:clock`, injected everywhere "now" is read. Tests use a fake clock.
- Civil values are the pure-Dart types in `lib/core/time/civil_time.dart`: `CivilDate` (strict ISO `YYYY-MM-DD`, rejects `2026-02-30`, `addDays`, ISO `weekday`) and `CivilDateTime` (date + minute of day 0..1439; `CivilDateTime.endOfDay` is the 23:59 of a date-only deadline). They are what the database stores and what domain code passes around; instants are UTC epoch milliseconds.
- Civil values are converted to instants through a `ZoneConverter` (`lib/core/time/zone_converter.dart`: `toInstant`, `fromInstant`, `offsetAt`):
  - In the app: `LocalZoneConverter`, an `OffsetZoneConverter` driven by the offsets the OS reports (`DateTime.timeZoneOffset`), exposed as `zoneConverterProvider`. The DST rules below live in `OffsetZoneConverter`, not in per-platform behavior of `DateTime(...)` (which is unspecified for gaps and overlaps).
  - In tests and the scheduler tests: `OffsetZoneConverter` with explicit zone rules (`test/support/fake_zones.dart`: Asia/Manila, America/New_York, Europe/London, Australia/Sydney), so no test depends on the host time zone. `package:timezone` stays an option for the scheduler package (Phase 3) if it needs real tz data.
- DST rules: a nonexistent local time moves forward to the first valid minute; an ambiguous local time uses the earlier occurrence; durations are real elapsed minutes.
- Time-zone change detection: on app resume, compare `DateTime.now().timeZoneOffset` and `timeZoneName` with the last seen values; on change or local-date change, recompute derived state (missed sessions, Today, nudges).
  - Concrete names (2026-10-14, `lib/core/time/recompute_service.dart`). `RecomputeService(clock:, zone:, probe:)` is independent of the widget lifecycle: it remembers the local civil date (through the `ZoneConverter`) and the zone reading (`TimeZoneReading` = offset + name, from an injectable `TimeZoneProbe`, default `osTimeZone` = `DateTime.timeZoneOffset` and `timeZoneName`). `check({resumed, tick})` compares now with what it saw last and publishes a `RecomputeEvent` on `events` with the reasons `resumed` (always a reason: time passed), `clockTick` (a screen timer fired), `dateChanged` (another local date) and `timeZoneChanged` (another offset **or** another zone name; a daylight-saving change moves the offset, so it counts); it returns null and publishes nothing when none applies. `recomputeRevisionProvider` counts events, so providers that derive from "now" (`missedSessionsProvider`, the missed-session trigger) watch it and run again. `LifecycleRecompute` (a `WidgetsBindingObserver`, no UI) calls `check(resumed: true)` on `AppLifecycleState.resumed`; `lifecycleRecomputeProvider` attaches it and detaches it on dispose, and the app root reads it once. Planned sessions are instants and keep their meaning across a zone change; civil values (deadlines, study times, busy times) keep their local meaning; what recomputes is whatever depends on "now" (missed sessions, today's sessions, nudges).

## 7. Session lifecycle and timing

```
  planned ──start──▶ active{startedAt=now, segmentStartedAt=now}
  active  ──pause──▶ paused{accumulatedSeconds += max(0, now - segmentStartedAt), segmentStartedAt=null}
  paused  ──resume─▶ active{segmentStartedAt=now}
  active|paused ──complete──▶ completed{endedAt=now, actualMinutes = user value (default round(elapsed/60))}
  planned|active|paused ──skip──▶ skipped{endedAt, actualMinutes = "studied some" value or 0}
  active|paused ──park ("Pause and switch")──▶ planned{pinned, startedAt and accumulatedSeconds kept}
  planned with plannedEnd < now  ═▶ shown as Missed (derived, still planned in the DB)

  elapsed = accumulatedSeconds + (segmentStartedAt != null ? max(0, now - segmentStartedAt) : 0)
  Nothing is written per tick. Invalid transitions (completed→*, skipped→active, a second live
  session) are rejected by SessionStateMachine in domain, the repository transaction, and the
  one_live_session index.
```

- Long-running guard: if elapsed in the current segment exceeds planned duration + 60 minutes (including after a restart), the app asks the user to confirm the minutes before recording, prefilled with the planned duration.
- Starting a session while another is live asks to pause or finish the current one.
- Deleting a task with a live session first asks to finish or skip it. Undo never restores a session as active.
- "Study now" creates an ad-hoc pinned session (`isAdHoc = true`) starting now; ad-hoc sessions are exempt from the outside-availability conflict, and any planned session they overlap is shortened or marked superseded, raising "plan needs attention".
- Insights and weekly review attribute studied time by `startedAt` when present, otherwise `plannedStart`.

Concrete names (implemented 2026-10-14, domain, data and application layers; the Complete and Skip sheets, timer screen and mini session bar bind to these in a later UI batch):

- **State machine and clock** (`features/sessions/domain`, pure). `SessionStateMachine.apply(session, command, now:, actualMinutes:)` turns a stored session into a `SessionPatch` (the columns to write) or throws `InvalidSessionTransition`; commands are `start`, `pause`, `resume`, `complete`, `skip` and `park`. Every other pair (completed to anything, skipped to active, pause a planned session...) is refused, and the repository maps it to `SessionTransitionFailure` (SEM-SESSION-005). `session_timing.dart` holds the elapsed model: `segmentSeconds` and `elapsedSeconds` (`accumulatedSeconds` + the running segment) clamp at 0, so a clock moved back reads the saved seconds and counting resumes when the clock passes the segment start again; nothing is written per tick. `complete` records `actualMinutes` as given (0 allowed) or `defaultActualMinutes(elapsed)` = elapsed rounded to the nearest minute, halves up; `skip` records the "Studied some" value or 0; `endedAt` is never before `startedAt`. A 20-cycle pause/resume run stays exact because each pause adds whole seconds once.
- **Switching: "Pause and switch" is `park`.** The `one_live_session` index counts paused sessions, so a paused session still blocks any other start. "Pause and switch" therefore returns the current session to `planned` with its first `startedAt` and the studied seconds kept (`StudySession.isParked`), **pinned**, and never shown as Missed. A begun session (`StudySession.hasBegun`: `startedAt` set or studied seconds above 0) is one the plan never moves, **whatever its pin says** (installed databases hold unpinned parked rows): `StudySession.planMayReplace` (planned, not pinned, not ad-hoc, not begun) is the one rule for what Accept may delete, used by `PlanRepository.accept`, the proposal diff, the placement limit and, in SQL, `plannedFrom`; the scheduler input passes a begun planned session as pinned. Unpinning it (`setPinned`) and editing its time (`updateTime`) are refused (SEM-SESSION-005); starting it again continues. "Finish and switch" completes it with its elapsed minutes (or `finishedMinutes`). Both run in one transaction with the new start, so a failed switch leaves the current session untouched. `remainingEffortMinutes` counts the whole studied minutes of a parked session.
- **Repository** (`StudySessionRepository`): `live()` / `watchLive()` (the active or paused session of a live task, read from the database, so the bar and timer are right after navigation and after a restart), `start(id, switchMode:, finishedMinutes:)` (also turns the task In progress through `markTaskInProgress`, in the same transaction; with another session live and no `switchMode` it throws `LiveSessionExistsFailure`, SEM-SESSION-001), `pause`, `resume`, `complete`, `skip`, `updateTime` (planned only; pins), `studyNow`. Minutes outside 0..`AppLimits.actualMinutesMax` (1440) are `InvalidInputFailure` before any write.
- **Service** (`SessionService`, `features/sessions/application`; `sessionServiceProvider`): the same operations plus the decisions that need the student, as results instead of exceptions. `start` and `studyNow` return `SessionStarted` or `SwitchNeeded(current, currentTaskTitle)` ("You're already studying {task}"; call again with `SwitchMode.park` or `.finish`). `complete` returns `SessionFinished(session, significantDifference)` or `MinutesNeeded(sessionId, guard)` when the long-running guard applies and no minutes were given. `skip`, `setPinned` (planned sessions only) and `editTime` complete the set. `liveSessionProvider`, `studySessionsProvider` and `missedSessionsProvider` are the read side.
- **Today and session UI** (`features/dashboard`, `features/sessions/presentation`): `chooseNextAction`, `unresolvedMissed`, `todayProgress`, `chooseBanner` and `nextWakeUtcMs` are pure functions in `features/dashboard/domain` (one precedence, unit-tested). `ClockBuilder` (`core/widgets`) is the only ticking widget: one timer, re-armed to the next instant something can change, stopped while its tab is hidden (`TickerMode`) or the app is not resumed. `SessionActions` runs every button through one single-flight flag (`sessionBusyProvider`) and reports failures with their code; the Complete and Skip sheets, the switch prompt and the long-session dialog live in `features/sessions/presentation`. A missed session is "unresolved" until a plan is accepted after it (no stored last-open time; that needs a schema change).
- **Long-running guard** (`longRunningGuard`): an **active** session whose **running segment** is strictly longer than its planned minutes + `AppLimits.longSessionGuardMinutes` (60) asks first, prefilled with the planned duration (`LongRunningGuard.prefillMinutes`). Exactly +60 minutes passes, +61 asks; a pause drops the segment so a paused session never asks; the segment start is stored, so the decision is the same after a restart. This reads "elapsed" in UX_FLOWS §7 as the current running segment, as the rule above says.
- **Missed** (`isMissed`, `missedSessions`, `nextMissedAtUtcMs`): a planned, not-parked session whose `plannedEnd` is strictly before now; one minute before the end it is not missed, one minute after it is. `nextMissedAtUtcMs` is the instant a screen timer can wait for. A parked session past its end (`isParkedPastEnd`) is not missed: Today treats it as paused (Resume, Complete, Skip), and `SessionStateMachine` lets `complete` run on a parked session.
- **Study now** (`SessionService.studyNow`, `StudySessionRepository.studyNow`, `planOverlapActions`): one transaction creates an active ad-hoc, pinned session starting now for `minutes` (default `preferredSessionMinutes`), whatever the study times (ad-hoc is exempt from the outside-availability conflict), and changes every overlapped **planned** session (pinned ones too; parked, started and finished ones are left alone): the part before it is kept (`ShortenEnd`), the part after it is kept (`ShortenStart`), both are kept (`SplitAround`: the tail becomes a new planned session with the same pin flag), or nothing is kept and the session is superseded (`Supersede`: soft-deleted). A piece shorter than `AppLimits.shortenedSessionMinMinutes` (5) is not kept. An overlap raises `AttentionKind.studyNow`; no overlap raises nothing. Another live session needs a `SwitchMode`.
- **Working session and session UI** (`session_timing.dart`, `session_allows.dart`; `features/sessions/presentation`): `workingSession(sessions, now, openTaskIds:)` is the one definition of "the session the student is in": the active one, else the paused one, else a parked one past its end (which reads as paused); Today's `chooseNextAction`, the mini session bar, the timer and the detail all use it. `nextParkedPastEndUtcMs` joins `nextWakeUtcMs`, so a screen wakes when a parked session passes its end. `SessionAllows.of(session, now)` is the one rule for which actions a state offers. `WorkingSessionBuilder` wraps `ClockBuilder` (still the only ticking widget; the bar and the timer share its single timer per tab). `StudySessionRepository.remove` soft-deletes a planned, never-started session (a parked or live one throws `SessionTransitionFailure`, SEM-SESSION-005); `SessionService.remove` then raises `AttentionKind.sessionRemoved` once. Pin, Unpin and Edit time raise nothing (the plan the student sees did not change). Routes: `timer` and `session/:id` (with `edit`) exist in every tab branch, so pushing them keeps the navigation and the mini bar, and `Routes.isTimerPath` hides the bar on the timer.
- **Session detail** (`checkEditTime`, `editTime`, `checkPlacement` in `session_placement.dart`): only a planned session can move; it must end after it starts (`InvalidInputFailure`); it must not overlap any other live session (a finished session blocks the time it really ran, `startedAt` to `endedAt`, as the engine does; touching is fine): `SessionOverlapFailure`, SEM-SESSION-003; it must lie wholly inside the enabled study times of the civil dates it touches (windows that touch, like one ending at midnight and one starting at midnight, merge) and clear of busy times: `SessionOutsideStudyTimesFailure`, SEM-SESSION-004. Going past `dailyLimitMinutes` on any touched day (completed real minutes, running, paused, pinned and ad-hoc sessions plus the new one; unpinned planned sessions are left out because the next plan replaces them) is only the warning `PlacementCheck.overDailyLimit` and saves. Days and window edges are converted with the zone rules of that date, so a daylight-saving day counts real time. A saved edit pins the session.
- **Study times** (`features/availability`): `AvailabilityRepository` refuses (SEM-DATA-001, inside the write transaction) a window shorter than `AppLimits.studyWindowMinMinutes` (15), one that overlaps another live window of the same weekday (touching is fine), and a seventh window on a day (`studyWindowsPerDayMax`, 6); `copyDay(from, to)` gives each target day the source's windows in one transaction (a day that already matches is skipped, the rest are soft-deleted first; `null` when nothing changes; the returned `UndoToken` restores every day) and `insertWindowInTransaction` is the seam tests use to fail a copy half way; the Undo of `deleteWindow` re-checks overlap. Pickers answer a minute of the day; the forms read them from `civilTimePickerProvider` (and dates from `civilDatePickerProvider`) so tests script them.
- **Plan layouts** (`features/planner`): pure domain in `domain/plan_days.dart` (`weekStartOf`, `daySlices` = the part of each session on a local day, bounds from the zone so a DST day is 23 or 25 hours, `assignLanes`, `gridHourRange`, `missedHistory`) and `domain/remaining_effort.dart` (`plannedCoverMinutes`, `uncoveredMinutes`, `unscheduledWork`; the overdue banner's `overdueNeedingPlan` uses the same `uncoveredMinutes`). `sessionDay` and `sessionsOnDay` moved to `features/sessions/domain/session_day.dart` (re-exported from the dashboard files), so Today and the Plan agenda share one day rule. `planFocusDayProvider` holds the day the tab looks at. The page runs inside a `ClockBuilder` woken by `nextWakeUtcMs`, like Today.
- **Plan attention** (`features/planner`, domain `plan_attention.dart`, application `plan_attention.dart`): `PlanAttentionNotifier` (`planAttentionProvider`, state `PlanAttention`: the reasons raised since the last Accept, each once, in order; `AttentionSink.raise(kind, subjectId)` reports whether a reason was new). Triggers, each raised once per event: skip (`sessionSkipped`), significant effort difference on complete or on a skip with "Studied some" (`effortDifference`: `isSignificantDifference`, the difference between planned and recorded minutes is at least `significantDiffPct` percent of the planned minutes **and** at least `significantDiffMinutes`, both inclusive, up or down, read from Settings > Planning defaults), "Study now" over a plan (`studyNow`), a planned session that became missed (`sessionMissed`, from `evaluateMissed` on every recompute; it counts sessions whose end passed since the baseline, which is app start unless `attentionBaselineProvider` supplies the last app open), and, by comparing each emission of the task list, study times and busy times with the previous one: `taskCreated`, `taskDeleted`, `taskCompleted`, `deadlineChanged`, `taskEdited` (type, estimate, priority or grade weight changed, or a completed task reopened; a title, description, subject or checklist edit is not a trigger) and `availabilityChanged` / `busyTimeChanged` (these two only when a plan exists: at least one planned, active or paused session that has not ended, the same test as the Plan screen's upcoming list; a change with no plan raises nothing). A theme, notification or planning-default change, a session starting, pausing or resuming, pinning and moving a session, and Accept itself raise nothing. `PlanService.accepted` clears every reason. The state is in memory: after a restart the banner starts empty (persisting the flag needs a schema change, left for the UI batch). The app root reads `planAttentionProvider` (and `lifecycleRecomputeProvider`) once in `initState`, so the watchers run on every tab; a test asserts both are alive under a bare router.
- **Skip and effort.** A skip with "Didn't start" raises only `sessionSkipped`; the effort rule is evaluated for "Studied some" and for every complete.

## 8. Soft delete and undo

- Subjects, tasks, milestones, sessions, availability and exceptions carry `deletedAt`. Deleting sets it in one transaction; Undo clears it (undo token held in memory, valid until navigation, snackbar 10 s).
- Every repository read goes through a base query that filters `deletedAt IS NULL`: `AppDatabase.selectLive(table)` in `core/database/repository_support.dart` (raw SQL, such as the subject summaries, repeats `deleted_at IS NULL` itself). A test scans `features/*/data/` and fails when a file has more reads than deleted filters; another seeds tombstones and asks every repository query. `test/features/planner/scheduler_input_builder_test.dart` asserts the scheduler input builder never sees deleted tasks, sessions (including a live session row of a deleted task), study times, busy times or tasks of a deleted subject.
- Writes go through `runWrite` (one transaction; a SQLite error becomes `DatabaseWriteFailure`, SEM-DB-003; corruption passes through to SEM-DB-004; a `Failure` thrown inside passes unchanged). Repositories validate input first (`InvalidInputFailure`, SEM-DATA-001; lengths count Unicode code points like SQLite's `length()`), and a missing or deleted row is `NotFoundFailure` (SEM-DATA-002).
- "Keep its tasks without a subject" nulls `subjectId` on those tasks; the undo token remembers which tasks to restore, and restores only links that are still empty. "Delete its tasks too" soft-deletes the live tasks with their live milestones and sessions in the same transaction; the token holds exactly those ids (`DeletedRows` in `core/database/soft_delete.dart`), so rows that were already deleted stay deleted. Deleting a task, or a subject together with its tasks, is refused with `TaskHasLiveSessionFailure` (SEM-SESSION-002) while any of the tasks has an active or paused session.
- Undo never restores a session as live: a restored row whose stored status is `active` or `paused` comes back as `skipped` (studied time kept as `actualMinutes`, `endedAt` set), so Undo cannot violate `one_live_session` even after the student started another session. A task restored while its subject is still deleted comes back without a subject.
- `UndoToken` / `UndoRegistry` (`core/domain/undo_token.dart`, pure Dart): `undo()` runs once (a second or concurrent call does nothing, a failed restore stays retryable), `expire()` makes it unusable. The registry holds one token; a new delete or any navigation (route push/pop/replace on the root and tab navigators, tab change; `buildRouter(undo:)`) expires it. `showUndoSnackBar` ties the snackbar to the token: 10 seconds (`persist: false`, because Flutter keeps snackbars with an action open otherwise), closes when the token expires, expires the token when it closes.
- Test: `test/support/read_scan.dart` (`unfilteredReads`) scans every read statement (`select(`, `selectOnly(`, `customSelect(`, up to the closing `;`) in `lib/features/*/data` and fails for a bare `select(` of a deletable table or for a read of one that neither uses `selectLive` nor filters `deleted_at` in the same statement. Counting mentions per file is not enough: one filtered read would excuse an unfiltered one. `test/core/repository_support_test.dart` proves the scan catches planted bare selects.
- Task writes (Phase 2): `TaskRepository.create` inserts the task and its milestones; `createRepeating(input, WeeklyRepeat)` inserts up to `AppLimits.weeklyRepeatMax` (26) independent tasks in one `runWrite` (the deadlines are civil values: first date + 7 days each, same minute of day, so daylight saving never moves the wall-clock time); `update` replaces the task fields and syncs the checklist (kept ids updated and re-sorted, new rows inserted, missing rows soft-deleted, an id from another task is `NotFoundFailure`). `watchAll` is one `customSelect` that also returns each task's tracked minutes (live completed and skipped sessions), milestone total and done count, re-emitting when tasks, subjects, milestones or sessions change. `markInProgress` / `markTaskInProgress(db, id, now)` implement "In progress on the first session start" for the session service (Phase 4); the rule is `statusAfterSessionStart` in the tasks domain.
- Planning defaults: `SettingsRepository` (`features/settings`) reads and writes the single `settings` row (six default estimates, `weekStartDay`, `significantDiffPct`, `significantDiffMinutes`). Ranges come from `AppLimits`; an out-of-range save is `InvalidInputFailure` listing every bad field before anything is written. These columns are not in the DataVersion trigger's column list, so saving them never bumps it (tested; a scheduling column such as `daily_limit_minutes` does).
- Tombstones are kept in v1 (no purge). This keeps deletion semantics sync-friendly for a future optional sync.

## 9. Planning flow (generate, review, accept)

```
  repositories ──▶ SchedulerInput (tasks, sessions, availability, exceptions, settings, now, horizon)
                       │  Isolate.run
                       ▼
                 semester_scheduler.plan()  ──▶ ScheduleResult (sessions without ids, unscheduled,
                       │                         warnings, reason codes)
                       ▼
                 ProposalDiff (match by task + nearest start; added / moved / removed)
                       ▼
                 Proposal { generatedAt, dataVersion, horizon, diff }
                       ▼  user taps Accept (button disabled while committing)
  Accept transaction:
    1. if data_version.value != proposal.dataVersion          → refuse "Your plan changed. Regenerate?"
    2. if now > earliest proposed start + grace (SchedulerConfig.startRoundingMinutes, 5 min), or now > start of any existing planned session in the
       horizon that begins after generatedAt                    → refuse (time passed)
    3. soft-delete sessions with StudySession.planMayReplace (§7) and plannedStart ≥ generatedAt in horizon
    4. insert proposed sessions with new UUIDs
    5. commit; emit "plan accepted" (notifications re-plan)
  Reject / "Not now": nothing is written.
```

Review UI (2026-12-21): `ProposalReviewController` (`proposalReviewProvider`, `features/planner/application/proposal_review.dart`) holds the open proposal, so it survives the switch between the full-screen route (compact, medium) and the side panel (expanded) when the window is resized. `generate()` keeps the old proposal when a rebuild fails, records the failure to the error log and never writes; `accept()` returns true when committed and turns SEM-PLAN-001 and 002 into a `refusal` that keeps the proposal open; any other error is rethrown to the screen's `reportFailure`. `routeOpen` is a plain flag, set by `PlanScreen` before it pushes `Routes.planReview` and cleared by the route screen on dispose, so the route is pushed once. The pure model is `buildProposalView` (`domain/proposal_view.dart`: sorted rows, week groups by the Settings week start in the student's zone, change kinds, warning sections) and the Plan agenda is `upcomingAgenda` (`domain/upcoming_agenda.dart`). Presentation never imports data or Drift; all copy is in `plan_copy.dart`.

Concrete names (implemented 2026-10-13, data and application layers):

- **Rows to engine input.** `PlanRepository.snapshot()` (`features/planner/data`) reads every scheduler input in one transaction with the `data_version` they belong to: live tasks, live sessions of live tasks, `StudyWindow`s and `BusyTime`s from `AvailabilityRepository` (`features/availability`, the app's names for study times and one-off busy times; the engine has its own `AvailabilityWindow`/`AvailabilityException`), and `SchedulingSettings` (the four settings columns, `features/planner/domain`). `buildSchedulerInput` (`features/planner/application/scheduler_input_builder.dart`, pure) maps the snapshot to `SchedulerInput`: task and session ids are the engine keys; completed tasks are left out of `tasks` but their sessions stay in `sessions` (completed and skipped sessions still block time, a pinned session of a completed task is a conflict); every `ExistingSession` field is mapped as stored (`startedAt`/`endedAt` included; an `endedAt` earlier than `startedAt`, left by a clock moved back, is raised to `startedAt` because the engine rejects it); the remaining effort is `remainingEffortMinutes` (estimate minus recorded minutes of completed and skipped sessions minus whole elapsed minutes of the live session, never negative).
- **Generation.** `PlanService.generate({horizonStart, horizonEnd})` (`features/planner/application/plan_service.dart`) reads `clock` once (`generatedAt`), takes the snapshot, builds the input with `OffsetZoneConverter(zone.offsetAt)` (sendable), awaits a `SchedulerRunner` (`runSchedulerInIsolate` = `Isolate.run(() => plan(input))`, swappable in tests via `schedulerRunnerProvider` or the constructor) and returns a `Proposal` (`generatedAtUtcMs`, `dataVersion`, `horizonStart/End`, `windowStartUtcMs/windowEndUtcMs` = the horizon as instants in the generating zone, the engine `ScheduleResult`, `ProposalDiff`). It writes nothing. Anything thrown while building the input or running the engine is `PlanGenerationFailure` (SEM-PLAN-003); database failures pass through. `generating` (`ValueListenable<int>`) and `planGeneratingProvider` drive the inline progress.
- **ProposalDiff.** `diffProposal(existing:, proposed:)` (`features/planner/domain/proposal_diff.dart`) compares the proposed sessions with the sessions Accept would replace (`PlannedSlot`: planned, not pinned, not ad-hoc, `plannedStart >= generatedAt`, start inside the horizon window). Per task, every same-task pair is ranked by `|start difference|`, then earlier existing start, then earlier proposed start, then list position (lists sorted by start, end, id), and the best free pair is taken until none is left: `UnchangedSession` (same start and end), `MovedSession`, then leftovers are `RemovedSession` and `AddedSession` (a task that left the plan loses all its sessions). The result does not depend on input order. Ad-hoc sessions ("Study now") are pinned by definition: the engine always treats them as busy time, so they are never replaced, whether or not their `isPinned` column is set.
- **Accept.** `PlanService.accept(proposal)` runs `PlanRepository.accept` (one `runWrite` transaction): (1) `data_version.value != proposal.dataVersion` throws `PlanChangedFailure` (SEM-PLAN-001); (2) `now > earliest proposed start + Proposal.startGraceMs` (the grace is `SchedulerConfig.startRoundingMinutes`, 5 minutes, copied into the proposal at generation), or `now > plannedStart` of any live planned session (pinned ones included, no grace) that begins at or after `generatedAt` inside the horizon window, throws `PlanTimePassedFailure` (SEM-PLAN-002; the comparisons are strict, so accepting exactly at the limit is fine, and they use instants, so a daylight-saving change between generate and accept counts real elapsed time); (3) the replaceable sessions are soft-deleted; (4) the proposed sessions are inserted as planned, unpinned sessions with new ids (`StudySessionRepository.insertInTransaction`). Any error rolls everything back; a refusal writes nothing. The grace exists because a plan generated during open study time starts at "now rounded up", so a strict rule would refuse it a moment after it appears; an existing session whose start has passed has no grace.
- **Double tap.** `accept` checks `committing` and sets it before its first `await`; a second call while one is committing, or any later call for an accepted proposal id, returns `AcceptIgnored(inFlight | alreadyAccepted)` and touches nothing. `committing` is a `ValueListenable<bool>` (`planCommittingProvider` mirrors it for widgets): the future Accept button is disabled while it is true.
- **Reject.** There is no Reject call: the screen drops the `Proposal` and nothing was ever written (a test dumps every table before and after, `data_version` included).
- **Event.** After the commit, `PlanService.accepted` (broadcast `Stream<PlanAccepted>`: proposal id, time, inserted and replaced session ids) publishes once. The notification service (Phase 7) re-plans from it. A refused or failed accept publishes nothing.
- **Config wiring.** `schedulerConfigProvider` holds `const SchedulerConfig()`; `schedulingSettingsRepositoryProvider` / `schedulingSettingsProvider` read and watch the four scheduling settings (ranges from `AppLimits`). `test/features/planner/config_wiring_test.dart` parses SCHEDULING_ALGORITHM §7 and checks that the config and settings the planner passes to the engine equal the documented defaults and the stored row.

Triggers that raise the non-modal "Your plan needs attention" banner (never auto-generate or auto-accept): session skipped or missed, task created/edited/deleted/completed, deadline changed, availability or exception changed, significant effort difference (evaluated when a session completes or is skipped). Implemented as `PlanAttentionNotifier` (see §7, "Plan attention").

## 10. Errors, diagnostics and recovery

- `core/errors/` defines a sealed `Failure` hierarchy; every failure has a stable code `SEM-<AREA>-<NNN>` listed in `docs/ERRORS.md` with user message, cause and fix. A test fails if a failure class has no row.
- Screen states: a provider that reads the database retries once after 200 ms (`databaseReadRetry`), then the screen shows `ErrorState` with its code and a Retry that invalidates the page's providers (the failed one is read once more). `ref.watch(provider).value ?? fallback` is allowed only for optional reads (DESIGN_SYSTEM §11); a required read that is not loaded shows `DelayedProgress`, one that failed shows `ErrorState`. The first-run decision (`onboardingGateProvider`) never fails the app open: an unreadable file opens Today and logs.
- Journey tests: `test/journey/core_journey_test.dart` (in `./tool/check.sh`) runs the first week through the real UI on a database file with a fixed clock, two restarts (the app and its ProviderContainer disposed, the file closed and reopened), and a midnight; `integration_test/core_journey_test.dart` (`tool/test_integration.sh <device-id>`) runs the install-to-restart path on a device with the real clock.
- Global hooks: `FlutterError.onError` and `PlatformDispatcher.instance.onError` record the failure and show ErrorState (Retry / Go to Today). No silent catch-alls in features.
- Ring buffer of the last 200 error and lifecycle events. Entries hold code, exception type and stack frames only, never `toString()` of foreign exceptions (those can contain backup content or SQL).
- Settings > About: app version, schema version, database size, last error code, "Copy diagnostics".
- **DbGuard** runs before Drift opens the file (`lib/core/database/db_guard.dart`). It opens the file read-only with raw sqlite3 (so it never creates, checkpoints into, or deletes anything) and reads `PRAGMA user_version` (newer than the app → `DatabaseTooNewFailure`, SEM-DB-002) then `PRAGMA quick_check` (anything but `ok`, or a SQLite error → `DatabaseCorruptFailure`, SEM-DB-001). SQLite reads a `-wal` next to the file, so committed data that was never checkpointed counts. A non-empty `-wal` with no main file is refused as corrupt (replaying it into a new file cannot be trusted); an empty main file is a fresh database. `bootstrap()` runs `openDatabaseSafely`, and `AppHost` shows the app or the recovery screen.
- Runtime corruption: `ErrorLog.record` sets `ErrorLog.runtimeFailure` (SEM-DB-004) when an error is SQLITE_CORRUPT (11) or SQLITE_NOTADB (26), looking through Drift's `DriftRemoteException`, `DriftWrappedException` and `CouldNotRollBackException`. Providers report through `ErrorLogObserver`, so a corrupt read anywhere ends in `AppHost` closing the database and showing the recovery screen.
- Recovery screen (`lib/app/recovery_app.dart`, copy in UX_FLOWS §11): Restore from a backup (only when `semesteros.db.bak` exists and itself passes DbGuard) / Start fresh / Show details (the error code only). Start fresh and Restore go through `DbFiles` (`lib/core/database/db_files.dart`): `semesteros.db`, `-wal` and `-shm` move together to `semesteros.<UTC stamp>.db` (+ `-wal`, `-shm`; `-1`, `-2` ... on a name clash); nothing is deleted, and a move that fails part-way is undone. Restore copies the backup to a staging file first, moves the current files aside, then installs the copy; the backup stays. Afterwards `AppHost` runs `openDatabaseSafely` again and restarts the app on the new file. A failed action shows SEM-DB-005.
- Table-less v1 files: the Phase 1 build created `semesteros.db` with `user_version = 1` and no tables (schema v1 then had none). Drift runs no migration for a file already at the current version, so the first query failed with SEM-APP-001. `AppDatabase.beforeOpen` therefore checks a file that was not just created and is already at the current version: if `sqlite_master` has no user tables at all (ignoring `sqlite_*` and `android_metadata`) it is treated as fresh and the full schema plus the `settings` and `data_version` singleton rows are created in one transaction (the same `_createSchema` as `onCreate`). If some of the schema's tables exist but not all, the file is inconsistent: nothing is created over it, `beforeOpen` throws `DatabaseCorruptFailure` (SEM-DB-001) and `openDatabaseSafely` routes to the recovery screen. A healthy file is not touched. Tests: `test/core/database/tableless_v1_test.dart`.
- Backup helper: `DbGuard.backup` / `DbFiles.createBackup` write `semesteros.db.bak` with `VACUUM INTO` (temp name, then rename, so a stale backup is replaced and a failed run keeps the old one). It refuses an unhealthy database. `openDatabaseSafely` calls it before Drift can migrate a file whose `user_version` is older than the app's (never for a new or current file).

## 11. Backup format

JSON file, `schemaVersion: 1`, containing non-deleted rows of every table plus settings and calibration (never `lastSuccessfulExportAt` or `backupNudgeDismissedAt` on import). Rules:
- Export runs the import validator on the serialized JSON before writing; active sessions are normalized to paused.
- Import: file ≤ 10 MB (checked before parsing); JSON parsed off the UI isolate; whole-file validation (schemaVersion present and supported, enums, ids unique, references resolve, string lengths, `endMinute > startMinute`, no overlapping sessions, at most one live session); confirmation naming what will be replaced (offers export first); replace-all in one transaction; on any failure nothing changes and a coded, plain-language error is shown. After import: notifications re-planned, undo tokens cleared.
- A file without `schemaVersion` is rejected as "not a SemesterOS backup"; a higher version is rejected with "made by a newer SemesterOS".

## 12. Platform notes

- Android: `allowBackup` and `dataExtractionRules` include the database so Android Auto Backup covers it (the OS may copy it to the user's own Google account; the app sends nothing). Inexact alarms only (no `SCHEDULE_EXACT_ALARM`); Android 13+ `POST_NOTIFICATIONS` asked only when reminders are turned on; boot receiver re-registers reminders.
  - **Manifest** (`android/app/src/main/AndroidManifest.xml`, `<application>`): `android:allowBackup="true"`, `android:fullBackupContent="@xml/backup_rules"` (Android 11 and lower), `android:dataExtractionRules="@xml/data_extraction_rules"` (Android 12+, which ignores `fullBackupContent`). Rule files are in `android/app/src/main/res/xml/`.
  - **Where the database is.** `getApplicationSupportDirectory()` (`lib/app/bootstrap.dart`) is `Context.getFilesDir()` on Android (path_provider_android 2.3.1), the backup `file` domain, path `.`. The files are `semesteros.db`, `semesteros.db-wal`, `semesteros.db-shm` and `semesteros.db.bak` (names from `AppDatabase.fileName` and `DbFiles`; `test/platform/os_backup_config_test.dart` reads them from the Dart source, so a rename fails the test until the rules follow).
  - **Rules** (identical in `<full-backup-content>`, `<cloud-backup>` and `<device-transfer>`, so a Google backup and a phone-to-phone transfer restore the same data): `<include domain="file" path=...>` for each of those four files, plus `<exclude domain="sharedpref">` for `scheduled_notifications.xml` and `notification_plugin_cache.xml`. An `<include>` turns the rule set into an allowlist (confirmed on the emulator, see below: an unlisted file and an unlisted SharedPreferences file were not restored), so everything else in the app's storage, including the moved-aside `semesteros.<UTC stamp>.db` files and the `.restoring` staging file, stays out of the backup. Moved-aside files are left out on purpose: they are databases that failed their check or that the user chose to discard ("Start fresh"), and restoring them on another phone would resurrect that data. The notification caches (written by `flutter_local_notifications`, added in Phase 7) hold task names; the explicit excludes keep them out even if someone later widens the allowlist. Reminders are re-planned on app open. The `-wal` and `-shm` sidecars are listed so a database that is mid-write at backup time restores as a consistent set; SQLite rebuilds `-shm` on open.
  - **Backup limits.** Auto Backup stops at 25 MB per app; a study planner database is far below that. The copy is made by the OS to the user's own Google account; the app makes no network call and writes nothing but the local files.
  - **Verified on 2026-10-13** (Pixel_Fold_API_35 emulator, API 35, `com.android.localtransport` transport, debug APK): `bmgr enable true`, `bmgr transport com.android.localtransport/.LocalTransport`, `bmgr backupnow dev.oliverdg.semester_os` saved 214016 bytes (the database plus the `.bak`, both 106496 bytes; a 6-byte moved-aside decoy file and decoy SharedPreferences files were not saved). After `pm clear` (no `files/` directory), `bmgr restore 1 dev.oliverdg.semester_os` brought back `files/semesteros.db` and `files/semesteros.db.bak` with the same SHA-256 as before the backup, `PRAGMA quick_check` returned `ok`, and a marker value in the `settings` row (`preferred_session_minutes = 77`) survived; the decoys were absent and the app started. `bmgr backupnow` on a force-stopped app answers "Backup is not allowed" (stopped packages are skipped): launch the app first. Device-transfer (`<device-transfer>`) and the Google cloud transport need real devices and a Google account; they use the same rules and are covered only by the manifest/XML test.
- Navigation pages: go_router decides the page type of a route by looking for the `material_ui` package's `MaterialApp` (`isMaterialApp`). This app's `MaterialApp` comes from `package:flutter/material.dart`, so go_router did not recognise it and built pages with no transition and no back gesture (no iOS edge swipe, no Android page transition or predictive back animation). `lib/app/router.dart` therefore builds every pushed page itself as a `MaterialPage` (`_page`), which uses the platform transition. `test/app/navigation_gesture_test.dart` fails if a pushed page loses its transition. iOS edge swipe with unsaved edits: Flutter disables the native swipe for a page whose `PopScope` vetoes leaving, so `UnsavedChangesGuard` (`core/widgets/`) adds a left-edge swipe detector that opens "Discard changes?" while edits exist. A modal sheet dismissed by dragging pops with `Navigator.pop` and bypasses `PopScope`, so quick add turns drag-to-dismiss off.
- iOS: database in Application Support (included in device backups). `getApplicationSupportDirectory()` is `NSApplicationSupportDirectory` (`Library/Application Support`) through path_provider_foundation. iCloud and iTunes/Finder device backups include that directory unless a file opts out with `isExcludedFromBackup` / `NSURLIsExcludedFromBackupKey`; nothing in `ios/Runner` or `lib/` sets it (a test checks), and the `.bak` copy and sidecars live in the same directory, so they are backed up with the database. No code or Info.plist change is needed. Not verified on a device: an iCloud restore needs a real device and Apple account. Flutter 3.47.7 enables Swift Package Manager by default; Phase 1 records whether any chosen plugin still needs CocoaPods. Simulator builds need no Apple account; device builds need a signing team (a free personal team gives 7-day provisioning).

## 13. Future sync readiness

UUID ids, `updatedAt` on every row, soft-delete tombstones and a single write path through repositories mean an optional sync layer can be added later as a repository decorator plus a change feed, without rewriting features. Import stays replace-all; merge semantics belong to sync, not backup.

## 14. Developer tooling

- `tool/bootstrap.sh`: checks the pinned Flutter version, runs `pub get` for the app and the scheduler package, runs codegen, prints readiness lines (Android licenses, CocoaPods if needed) with exact fix commands, exits 0 when Android work is possible, prints elapsed time.
- `tool/check.sh`: format check, `flutter analyze`, `flutter test --exclude-tags golden` (goldens run on macOS), scheduler `dart test` with `TZ=America/New_York`.
- `tool/gen.sh`: codegen only. `tool/test_integration.sh <device-id>`: integration journey.
- CI (GitHub Actions): `tool/check.sh` + `flutter build apk --debug`; goldens and the emulator journey only while the repo is public (free minutes). README states CI status honestly.
- Debug-only Settings > Developer (gated by `const kDebugMode`): seed sample semester (`SeedSemester.load` in `lib/core/dev/seed_semester.dart`, the same data the tests load through `test/fixtures/seed_semester.dart`, which adds the literal expectations; it lives in `lib/` because the app cannot import from `test/`), reset database, clock offset (never persisted), force recovery screen, dump database JSON.

## 15. How to

**Add a column or table**
1. Edit the table in `lib/core/database/tables/`.
2. Bump `schemaVersion`, write the step in `MigrationStrategy.onUpgrade`.
3. `dart run drift_dev make-migrations` (or `schema dump` into `drift_schemas/`) and commit the new snapshot.
4. Add the generated migration test; run `tool/check.sh`.
5. Update §5 above and the backup validator if the column is exported.

**Add a scheduler rule**
1. Add the rule in `packages/semester_scheduler/lib/src/` with a reason code if it affects output.
2. Add tests in `packages/semester_scheduler/test/` (happy, edge, failure).
3. Document it in `docs/SCHEDULING_ALGORITHM.md`; tunables go in `SchedulerConfig`.

**Add a warning type**
1. Add it to the warning enum with its level (info / attention / capacity).
2. Add its row to the taxonomy table in `docs/DESIGN_SYSTEM.md` (a test compares them).
3. Add copy in the presentation layer and a widget test.

**Update goldens** (macOS only): `flutter test --update-goldens --tags golden`, review the diffs, commit.
