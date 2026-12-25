# TODOS

## Planner

### Export the study plan as an .ics calendar file

**What:** Export planned sessions for a chosen range as an .ics file through the system share sheet.

**Why:** Students who live in their phone calendar can see study blocks next to classes without any sync service or API.

**Context:** Deferred by the 2026-10-12 /autoplan CEO review (taste decision E5). Fully offline: generate RFC 5545 text locally and hand it to the share sheet the backup feature already uses. Not needed for the v1 acceptance criteria. Start after Phase 7 backups exist so the file-sharing path is reused.

**Effort:** M (human) / S (CC)
**Priority:** P2
**Depends on:** Phase 7 export/share path

## Capture

### Import deadlines from an LMS calendar (.ics) file

**What:** Pick an .ics file exported from Canvas, Moodle, Blackboard or Brightspace and turn its events into draft tasks the student confirms.

**Why:** Typing in every deadline is the biggest setup cost; most LMSs already export a calendar file.

**Context:** Raised by the 2026-10-12 /autoplan CEO voice (F1a), deferred as a taste decision. Fully offline: parse the file locally, show a review list with type guesses, never auto-create. LMS .ics files vary (all-day vs timed events, duplicate UIDs), so build a fixture corpus first.

**Effort:** M (human) / S (CC)
**Priority:** P1
**Depends on:** Phase 2 task repository; file picker

### Paste a syllabus to draft tasks

**What:** Paste syllabus text; a local rule-based parser finds lines with dates and proposes draft tasks.

**Why:** Same setup-cost problem for courses without an LMS export.

**Context:** CEO voice F1b. Rule-based first; an optional on-device model could improve it later (see Platform). Always a review step before saving.

**Effort:** M (human) / M (CC)
**Priority:** P2
**Depends on:** Import review UI from the .ics item

## Onboarding

### Optional sample semester

**What:** Let onboarding load a clearly labeled sample semester that can be removed in one tap.

**Why:** An empty app is the main reason new users never add a first task.

**Context:** Deferred by the 2026-10-12 /autoplan CEO review (taste decision E3) because the brief forbids misleading placeholder statistics. If built, sample rows must be tagged in the database, excluded from insights by default and removable in one transaction.

**Effort:** S (human) / S (CC)
**Priority:** P3
**Depends on:** Phase 2 repositories

## Data

### Semester/term entity with end-of-term archive

**What:** Add a Term table, assign subjects to a term, and archive finished terms out of every active view.

**Why:** After one semester the task and subject lists fill with finished work; the product name promises semester-level control.

**Context:** Deferred by the 2026-10-12 /autoplan CEO review (E9). Requires a Drift schema migration (nullable termId on subjects, backfilled to a default term) and filters in every list query. Design the v1 schema so this is additive.

**Effort:** M (human) / S (CC)
**Priority:** P2
**Depends on:** v1 schema and migration test harness

## Platform

### Home-screen widget showing the next session

**What:** Android App Widget and iOS WidgetKit extension that show the next planned session and a start button.

**Why:** Puts "what do I do next" one glance away without opening the app.

**Context:** Deferred by the 2026-10-12 /autoplan CEO review (E4). Needs native code per platform plus a shared read path into the SQLite file (for example the home_widget package, license and maintenance to be checked). Outside v1 blast radius.

**Effort:** L (human) / M (CC)
**Priority:** P3
**Depends on:** Stable v1 release

### Read-only device calendar busy times

**What:** Optionally read the device calendar and treat its events as busy time for scheduling.

**Why:** Classes, shifts and trips already live in the calendar; one-off busy times (v1) still need manual entry.

**Context:** CEO voice F5, deferred. Offline through platform calendar APIs; needs permission flows on both platforms and a dependency check (license, maintenance).

**Effort:** M (human) / S (CC)
**Priority:** P2
**Depends on:** v1 availability exceptions

### Web or desktop build

**What:** Evaluate a Flutter web or macOS/Windows build for planning on a laptop.

**Why:** Students often plan on laptops and execute on phones.

**Context:** CEO voice F11. Layout is already width-based; Drift supports web (WASM) and desktop. Without sync, a desktop copy has separate data, so pair with export/import or a future sync.

**Effort:** M (human) / S (CC)
**Priority:** P3
**Depends on:** Stable v1

### Optional on-device model for parsing and explanations

**What:** Use Apple Foundation Models or Android on-device GenAI, where the device supports it, to improve syllabus parsing and plain-language explanations; rule-based path remains the fallback.

**Why:** Free, offline and keyless, so it fits the zero-budget rules.

**Context:** CEO voice F12. Device coverage is limited; never required for core features.

**Effort:** L (human) / M (CC)
**Priority:** P4
**Depends on:** Syllabus parser

## Completed

## Today

### Notices page

**What:** The Notices destination in the Today header (UX_FLOWS section 1): the list of banners that lost to a higher-priority one, and "All clear" when empty.

**Why:** Today shows at most one banner; the others must stay reachable. Term overload and the backup reminder also need it.

**Context:** `chooseBanner` already returns the notices that lost; nothing shows them yet.

**Effort:** M (human) / S (CC)
**Priority:** P1
**Depends on:** Term overload trigger (Phase 5); the backup reminder trigger exists (`backupNudgeDue`)

### Track when the app was last opened

**What:** Store the time of the last app open (and the last Today view) so "welcome back" can mean "since the last open" exactly.

**Why:** Today approximates it as "no plan accepted since the session was missed".

**Context:** Needs a schema change (a settings row or a column), so it waits for a schema version bump.

**Effort:** S (human) / S (CC)
**Priority:** P2
**Depends on:** Schema migration

## Follow-ups from the Today batch (2026-12-22, independent QA)

- Android landscape 667x375 at text scale 2.0: with the bottom bar and the FAB lift the page area is about 84 px, so a snackbar can cover the last row. State the limit in DESIGN_SYSTEM or drop the FAB lift in landscape.
- `SnackBarReflow` reads the SnackBar's `Align.heightFactor`, a Flutter internal. It fails safe (no reflow), but add a test that fails loudly if a Flutter upgrade changes it.
- Tasks tab on Android: the page FAB moves up while a snackbar shows.
- With the keyboard open and a snackbar showing, forms reserve about 60 px more than needed.
- Not yet checked: reduced motion with the reflow, error announcements on the shared fields.

## Follow-ups from the session batch (2026-12-22)

- Proposal review reads the clock with `ref.read` in `build`, so the Remove gate does not update as time passes.
- Not checked on a device: rail and drawer safe areas, drawer open/close at expanded width.

## Follow-ups from the planner layouts (2026-12-22)

- When the 7-day grid scrolls sideways (4+ overlap lanes at 1024 on Android) the hour axis scrolls out of sight. Pin it in a fixed column if the design gate finds it confusing.
- Tray rows are information only; there is no task route inside the Plan tab.
- Android 360 dp: the day strip scrolls about 8 dp (7 chips of 48 dp).

## Follow-ups from onboarding (2026-12-22)

- Backup phase: the validator must accept 0 and negative values for `settings.onboardingCompletedAt` (0 = started, negative = skipped) and the round-trip test must include them; a restored 0 shows onboarding again.
- Onboarding flow tests: add the unmount teardown so a failing test reports at once instead of hanging.
- `read_scan.dart`: strip block comments, and do not cut a `//` inside an SQL string.
- Before the gate resolves the app shows a bare themed page for a few milliseconds. The docs define no launch screen, so this is the chosen state (pinned by `test/features/states/launch_state_test.dart`); a real launch screen comes with Phase 9's launch assets.
- Settings > Reminders row, the Notices page, term overload and the weekly review have no loading, empty or error states yet because the screens do not exist; add them with their phases (DESIGN_SYSTEM §11 lists what each needs).

## Follow-ups from states and journey (2026-12-22)

- Onboarding study-time presets: now exposed as enabled checkboxes (widget-tested 2026-12-22); confirm with VoiceOver on a device.
- A stream that fails after delivering data keeps the last data and only logs; consider a visible stale notice.
- The journey does not cover a parked ("pause and switch") session across a restart.

## Follow-ups from the Phase 4 design fixes (2026-12-22)

- When a session in the visible days crosses midnight, the time grid opens at 00:00 and later sessions start below the fold (documented behaviour). Revisit if the design gate finds it confusing.
- Grid test names in `design_fixes_test.dart` print hours as "8:0".

## Follow-ups from the Phase 4 device walk (2026-12-22)

- At 600 dp with the rail, the running and paused blocks on Today still wrap even with "More".
- Time ranges are held together with U+2060; it is stripped from spoken labels in tests, not yet checked with VoiceOver or TalkBack on a device.

## Follow-ups from the begun-session data-loss fix (2026-12-22)

- Resizing from expanded to compact (rotation, folding) while Details is open from the plan review pushes the review over Details; Back then drops the proposal (`plan_screen.dart`).
- A parked session that began before now and ends ahead does not count toward today's daily limit in the scheduler (`busy.dart`), so a day can be planned over the limit.
- `review_remove_test.dart`: a failing test hangs instead of reporting; add the unmount teardown.

## Security review (2026-12-22)

- Built-in `/security-review` of the branch at `0228841` (against the merge of PR #1): no high or medium findings. Static reading only; no release build was inspected.
- `quick_check` does not reject unexpected triggers or views. No untrusted database can reach the app: import (Phase 7) reads a JSON backup only, and the recovery screen installs only the app's own `.bak`. Validate the schema first if a database file is ever accepted from outside.
- Before release: inspect the merged release manifest for permissions and exported components.

## Repeat design critique (2026-12-22, 27/40)

- Findings 1 to 14 are listed in `.impeccable/critique/2026-12-22T14-50-00Z__lib-features-repeat.md`. Fixed 2026-12-23: 1, 3 and 4. 2 and 8 fixed the same day with schema version 2. 5 to 7 and 9 to 14 fixed the same day in batch B, with the device findings below.
- Finding 8, schema change approved by the owner 2026-12-23: PRODUCT.md promises every session can explain itself, but the reasons are not stored at Accept, so "Why here?" is gone afterwards.

## Owner decisions (2026-12-23), built

- Done 2026-12-23: schema version 2 stores two things only, the outstanding attention reasons and each session's "Why here?" reasons.
- Done 2026-12-23: a parked session keeps its original slot, and the overlap error names it.
- Done 2026-12-23: once a parked session's time has passed, Today and Plan count its remaining work as not planned, as the scheduler does.

## Follow-ups from critique batch A (2026-12-23)

- Owner decision: a skipped session with some studied time counts 0 toward the day's limit, on the Plan and in the scheduler.
- A timer left running for days shows its whole time on the day of its block ("47 h planned"). The long-session dialog asks about it, but not once the session is paused. Consider a cap.
- "Planned" in a day's figure also covers studied time; find a truer word.
- The scheduler ignores a pinned session whose start has passed but which was not begun, so an accepted plan can leave today over the limit (280 of 240 minutes in QA's case).
- The Edit time over-limit warning (`checkPlacement`) leaves out unpinned planned sessions, so it can stay silent on a day the Plan marks as over.

## Follow-ups from schema version 2 (2026-12-23)

- Owner decision: about 4 in 10 accepted sessions of the seed semester (13 of 30 with 16:00-20:00 study times) have no "Why here?" after Accept, because reasons about other sessions are not stored. Proposed: fall back to the task's due date.
- Owner decision: "Due in N days" counts from the session's day in the review and from today in session detail.
- A foreign or damaged `-journal` beside a healthy database could overwrite it when DbGuard opens read-write to recover. No realistic way to reach it was found; a copy kept aside would need recovery-screen work.
- A permanently full disk keeps the student on the SEM-DB-006 screen, because no upgrade runs without a backup. Data is safe, but there is no way to view or export it.
- The marker of the last answered plan can hide later misses if it was set with the clock ahead (ARCHITECTURE §7).

## Device check of `5b1a72d` (2026-12-23), findings fixed in batch B

- iOS dark mode: the selected segment is darker than its track, so it reads as unselected. Android is fine.
- "SemesterOS never plans more than this on one day." is not always true (a pinned session already in progress).
- The day's figure says "planned" for finished sessions too.
- iPad landscape: the 7-day grid opens at the week's earliest session, so today's session can start below the fold.
- "Add study time" sits off the text margin on iOS as well.
- Not checked: foldable, Settings on the iPad, VoiceOver and TalkBack.

## Follow-ups from the parked-session rules (2026-12-23)

- Owner decision: should a parked session's end passing raise "Your plan needs attention"? It does not today; its remaining work only moves to "Not planned yet".
- After a parked session's work is planned again, the day's planned figure counts both the old slot and the replacement.
- The plan review says "During a busy time" when two pinned sessions that were never set aside overlap (engine conflict kind, older than this change).
- A session set aside and finished days later blocks Edit time for the whole span between.
- Edit time: a change that lands during the first check, or during the recheck after a refused Save, can leave an old message until the next pick.

## Device check of `ded0bcb` (iPhone 15, light, 2026-12-23)

- Version 1 demo data upgraded to version 2 with every table identical; attention banner, its clearing by Accept, and "Why here?" on session detail work after a restart.
- Owner decision: a paused session past its end still covers its work in the app but not in the scheduler, so the review said "1 h 9 m short" and the Plan then said "20 m not planned". Proposed: treat it like a set-aside session.
- Not checked: the overlap error on a device, Android and iPad, dark mode for these screens.

## Follow-ups from critique batch B (2026-12-23)

- The overdue banner is not announced again when it clears and returns while another tab is open (it is computed only inside Today). It stays visible.
- Medium width: with three or more unplanned tasks, Tab does not reach the "Missed" group, because it is built lazily below the tray. Older than batch B.
- Large text on wide windows: Shift+Tab skips "Add study time" in the agenda layout. Older than batch B.
- Android, 667x375 at text 2.0 with a snackbar showing: Accept scrolls with the page until the snackbar goes.
- A window that starts compact and then widens does not open the grid on today's next session.
- Long titles can break mid-word in narrow 7-day blocks.

## Device check of critique batch B (iPhone 15, dark, 2026-12-23)

- Checked: Today, the plan review ("Length changed", pinned Accept) and Settings. Found and fixed: on iOS the attention banner and its button were one control to a screen reader.
- Not checked on a device: the Plan grid with pinned days (iPad), the timer, onboarding, Android, VoiceOver and TalkBack themselves.
- Before release: Android release builds are signed with the debug key (`android/app/build.gradle.kts`).

## Side insets in landscape (QA, 2026-12-23)

- The rail and drawer assume a left-to-right layout.
- Device check still open for Phase 4: the overlap error, onboarding steps 3 and 4, VoiceOver and TalkBack.

## Phase 6 layout pass (2026-12-23)

- Insights at the very end of the page: when a shortfall arrives the last section moves to the top and out of view (accepted, UX_FLOWS §9).
- No layout reads fold or hinge position.
- The expanded Today's third region holds only the weekly review card; its "weekly load" (RESPONSIVE_DESIGN §2) is not built.

## Tasks list and detail (QA and iPad check, 2026-12-24)

- Two near-simultaneous taps: Close while Save is writing leaves "Discard changes?" over a closed form; Save, then another item and Discard, saves without "Task saved". Save tapped twice in one frame writes twice (older).

## Accessibility batch (QA, 2026-12-24)

- The iOS date and time wheels take no keyboard focus (`CupertinoDatePicker` has none): the keyboard reaches Cancel and Done only.
- iOS sheets, dialogs and the segmented control still animate under Reduce Motion.
- `AdaptiveAlert` crashes if a caller passes a disabled action; none does.
- The keyboard walk leaves out Android pickers and popup menus.

## Undo and confirmations (QA and iPad check, 2026-12-24)

- Owner to confirm: Undo without a time limit under a screen reader; a tap outside an iOS confirmation cancels. A keyboard alone still gets 10 s.
- An Undo that fails after a newer delete shows its error only once the newer Undo has gone.
- Removing a milestone has no confirmation and no Undo; UX_FLOWS describes none.
- Android: while a snackbar shows, an add button with no room is left out. The Tasks tab's own button goes when the page above the bar is too short for it under the top bar (seen with a long message in short windows with a session bar, and on 844x390, 390x844 and 360x640 at large text). Quick add on Today and Plan goes when even a one-line message would not fit above it (short windows with a system inset or the keyboard, and on Plan with a session bar). The button returns when the bar goes: 4 s for a message, 10 s for Undo, and with a screen reader on only once an Undo bar is used or dismissed.
- At large text a long snackbar now scrolls in cases where it was whole before (nothing new at text 1.0; compared with the commit before this change, no keyboard or system insets, six window sizes). With a session bar: up to 31 dp at 1.3 (568x320), 67 dp at 2.0, far more at 3.0. Without one: "Task added", most seen 116 dp shorter (iOS, 568x320, text 3.0), because it is now held to 40% of the window like Undo, so that the page and the button stay usable. On iOS windows 280 dp wide the session bar's own text also scrolls by up to 76 dp where it was whole.
- Android quick add at 568x320 dp, text 2.0, with the keyboard open: about 105 dp are left, so the buttons cover half of the title field. Closing the keyboard shows it whole.
- A window with less than about 100 dp above the keyboard (320 dp high with a 300 dp keyboard; no phone known) has no room for a snackbar at all.
- Session bar, iOS, 280 wide: the bar's row overflows at text 2.0 (480 and 568 high; 22 px at 568) and at 3.0 (768 high), because the button leaves the text no room. Older than this change; the sweep names it.

## Android device pass (2026-12-24)

- One frame of overlap between a snackbar and a page's FAB, with a screen reader on or right after a window resize. Accepted: a fix means measuring the bar during layout.
- Insights says "Your open work fits in your study time." on the same screen as "1 task has 7 h 35 m of work not planned yet." The owner is asked whether to hide the first.
- A set-aside session planned for tomorrow is listed today as "Planned · Pinned", with no sign of the minutes already studied.
- The Android launch screen still shows the Flutter logo (Phase 9).

## Design audit (2026-12-25)

Waiting for the owner (copy or a documented choice):
- Delete dialog says "0 study sessions and 0 m of tracked time" for a task with none.
- Review: "About 1 h 30 m more than your study time before Fri 16 Oct" is unclear; a day over the limit is listed under "Doesn't fit" even when everything fits.
- Overdue rows repeat the date; the form deadline reads "Due Fri 16 Oct, end of day" above an "End of day" switch.
- Session detail shows "18:00 to 19:00", the lists "18:00–19:00".
- Setup says "Welcome" above "Welcome to SemesterOS".
- Skip is red in the "More" menu and plain elsewhere.

## Repo audit (2026-12-25)

Waiting for the owner:
- Updating the plan while a session runs or is paused books the same work twice (`effortToSchedule`, SCHEDULING_ALGORITHM §2). Recommended: count the running session as covering its remaining minutes. Decide together with "treat a paused session whose time has passed like a set-aside one".
- Completing a task that has a set-aside session leaves its studied minutes out of the task and Insights (UX_FLOWS §4, §9). Recommended: count them.
- "Overdue" means past the deadline time in the plan review and from the next day elsewhere. Recommended: "Past its deadline, so it goes first" in the review.
- Skip fills in all the elapsed time of a timer left running. Recommended: the number Complete uses.
- After "Study now" inside a planned session, the part before it shows as slipped by on Today, even when it is a few minutes of the same task. The banner did this before; Today now agrees.

- Today can show two buttons that do the same thing: "Re-plan" and, in the banner below, "Update plan". Recommended: leave the button out of the banner while the block above offers "Re-plan".

Noted by QA:
- A clock set back to before the last Accept can raise the banner once, when that plan had no sessions. Closing the review clears it.
- `evaluateMissed` runs on every task change: about 50 to 70 ms on a Mac (debug) with 2,000 past planned sessions, a history no real student has. The slow part is `unresolvedMissed`.
- An open app left idle raises a missed session only on a task change, resume, or date or zone change; no timer calls `check(tick: true)`.

## Phase 7 follow-ups (2026-12-23)

- `flutter_file_dialog` applies the Kotlin Gradle plugin itself; a future Flutter will refuse to build with it (warning in every Android build).
- "Everything stays on this device" (first setup page, About) and "Your data lives only on this device" (backup reminder) leave out that the phone's own Google or iCloud backup may copy the database, as the README says (owner: copy, for example "SemesterOS sends your data nowhere." and "Keep a copy in case you lose this device.").
- Reminders: the screen does not say when they come ("10 minutes before" is only in the permission question). Backup: the screen does not say that the data lives only on this device (owner: copy).
- Reminders on Android: an inexact alarm set hours ahead has a delivery window of 1 hour (measured with `dumpsys alarm` on API 35), so a reminder can arrive after its session started. Owner decision: a 10-minute window through our own Android code (check first whether it needs a permission), or copy that says "up to an hour late".
- Reminders: SEM-NOTIF-002 says "Some reminders couldn't be scheduled." also when cancelling failed, which is untrue there (owner: copy, for example "Reminders couldn't be updated.").
- Reminders: check on physical devices and a release build (icon, lock screen, doze, Android 12 and older, 50 pending, zone change).
- Phase 9: the app icon is still the Flutter default.
- Today says "Add your first deadline" also when every task is completed; "Add your next deadline" would be true (owner: copy).
- Backup reminder: a grace period (7 days after the first task) so it does not follow a new student's first plan at once (owner decision).
- Backup: the title of the replace question cuts long words ("everything", "Replace") from text 2.0 at 320 dp, and at 3.0 on 360 and 390 dp Android phones. A smaller dialog title at large text, or shorter words (owner: copy).
- Backup: text over 10 MB (about 2,000 tasks with the longest descriptions) cannot be exported and shows SEM-BACKUP-020, which reads like a bug. It needs its own sentence (owner: copy).
- Backup: a file with tens of thousands of rows is accepted but slow: 8,000 tasks with 8,000 milestones take 4 s to list (no index on `milestones.task_id`), 40,000 missed sessions take 14 s on Today (`unresolvedMissed`). Far beyond real use.
- Backup: after a clock set back, the exported "plan answered" mark can miss an Accept, so a restored app asks about those missed sessions once more.

- Import: an unpinned session more than 55 days ahead and past its deadline keeps the "deadline changed" banner until its date is within 55 days, because no plan reaches that far to replace it. It takes a clock set back or imported data. An import clears the stored reasons, so nothing shows right after it; a later change to that task still does.
- Decide whether to refresh the database backup regularly. Today it is written only before a database upgrade, so "Restore from a backup" (which shows its date) can be months old.
- Import: the Android plugin copies the whole picked file to the cache before the app can refuse it as too large. A very large pick takes that space for a moment.
- Import: there is no way to import from the first setup screens; a new phone has to skip or finish setup first (owner: an "I have a backup" link?).

## Daily limit and midnight (2026-12-23)

- A session that overruns past midnight counts all its study on the day its planned block ends, so the next day still gets its full limit (SCHEDULING_ALGORITHM §4).
- The Plan can draw a finished session's block past midnight on a day whose load is 0, because blocks are drawn at their planned length.
- Edit time counts a running, paused or set-aside session at its planned time; the engine counts the greater of planned and elapsed for running and paused ones, so the two can differ.
- `/cso` gaps: run the scanners (needs Docker) and a dependency advisory check before release; the default token permission of CI and pinning actions by commit were not checked.

### Screen reader focus after "Later" on the backup reminder

**What:** After "Later", check where TalkBack and VoiceOver land, and put them on what follows the banner if they jump back.

**Why:** The button they were on is removed with the banner.

**Context:** Keyboard focus moves on to the next control. Screen reader focus is moved by the system, was not tried on a device, and a widget test cannot show it.

**Effort:** S
**Priority:** P3

## Phase 9 follow-ups (2026-12-25)

- Before a store upload: a privacy policy web address, the iOS privacy report and the export compliance answer (docs/RELEASE.md).
- `docs/screenshots/` holds old images that no document links any more. Replace them with the new screenshots.

## iPad windows (2026-12-25)

- With iPadOS Display Zoom set away from Default, a full-screen app is likely to get the window-controls inset too: a small needless gap before Back. Flutter reports nothing exact; UIKit's corner-adapted layout region would need native code. Not tested.
- Not checked on a device: Cancel above the date and time wheels in a window under 356 pt tall.
