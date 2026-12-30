# Changelog

## Unreleased

### Large text

- Fixed: at large text the session bar no longer breaks words of the task name. Pause or Resume moves under it, and the name takes one line.
- Fixed: on iOS a row's title, such as "Status", is no longer broken to make room for its value. The value moves under it.
- Fixed: the same for switch rows, for values in the Android settings, and for the "Today" and "Tomorrow" buttons on iOS. A row leaves out its icon, then its arrow, where a word needs the room.
- Changed: Cancel and Done above the iOS date and time wheels stay on one line at large text, no larger than the buttons of a page's bar.

### Planning rules

- Fixed: updating the plan while a session runs or is paused no longer plans the same work twice.
- Changed: a paused session whose planned time has passed no longer covers its work, the same as a set-aside one. When work is left over, "Your plan needs attention" shows once.
- Fixed: the time studied in a set-aside or paused session is kept when its task is completed.
- Changed: a paused or set-aside session of a completed task can be finished but not resumed.
- Changed: time studied in a skipped or set-aside session counts toward the day's limit.
- Fixed: Skip after a long-running timer fills in the planned minutes, as Complete does.
- Changed: "Why here?" says when the task is due when there is no other reason, and "Due in N days" counts from today.

### Phase 7: Backup and reminders (in progress)

- Added: "I have a backup" on the first setup page brings an earlier semester back without going through setup.
- Changed: the backup reminder waits until 7 days after your first task.
- Changed: clearer wording when deleting a task, in the plan review, on overdue tasks, on the task form, on session details, on the Reminders and Backup screens, on Today and in the estimate question. The app now says "SemesterOS sends your data nowhere."
- Changed: Skip under "More" no longer looks like a delete. Insights no longer says all open work fits while some is not planned. Today shows one way to re-plan at a time.
- Optional reminders 10 minutes before each study session (Settings > Reminders). Permission is asked only when they are switched on. Task names can be left out. At most 50 are pending, up to 30 days ahead, and they follow every plan change. Android may deliver them late.
- The app is called "SemesterOS" on the home screen and in system prompts, not "semester_os".
- Fixed: iOS switches were announced as disabled to screen readers.
- Fixed: the Android release app could not be built.
- Debug builds only: Settings > Developer loads the sample semester, resets the database, moves the clock, shows the recovery screen and saves the database as JSON.
- Fixed: About & diagnostics could fail to show after an error with a long name. Copied diagnostics now say where in the app a database error happened, still without any of your text.

- Added: Settings > Backup saves everything to a file you choose the place for, and shows the date of the last backup.
- Added: Today reminds you to back up when 30 days have passed without a backup. "Later" puts it away for 30 days, and so does restoring a backup.
- Added: "Restore from a backup" replaces everything on the device with a backup file, after asking. A file that is damaged, too large or from a newer app is refused and changes nothing.
- Changed: screen readers say "Loading" while a button is working, and keyboard focus returns to it afterwards.
- Fixed: the date pickers could fail on a date outside 2000 to 2100.
- Fixed: the Android release app no longer writes the names and locations of backup files to the system log.

### Phase 6: Responsive design and polish (in progress)

- Added: on wide windows, Tasks and Subjects show the list beside the open item. Rotating or resizing keeps the item, unsaved text and scroll position.
- Changed: a form with unsaved edits asks before another item, the other list or "More options" takes its place.
- Fixed: "Task added." and "Schedule" were lost when the device was rotated during quick add.
- Fixed: a form open for a task or subject that was deleted elsewhere kept showing it.
- Added: every screen can be used with a keyboard, apart from the iOS date and time wheels. The control in use is marked and scrolled into view; Escape cancels a dialog.
- Changed: screen readers hear "45 minutes", not "45 m", across the app, and the timer says how far over the plan you are. Names you typed are read as typed.
- Changed: with Reduce Motion on, iOS pages open without sliding.
- Changed: the "beyond your study time" figure is rounded up ("About 67 h"), and a day over the limit has a broken bar, not only another color.
- Fixed: a scrolled list could go blank or jump to the top when the system text size grew.
- Fixed: text and buttons cut off at large text sizes (iOS tab bar, Android navigation drawer, quick add), and content under a notch in landscape.
- Changed: with a screen reader or switch access on, Undo stays until it is dismissed or you go to another screen. Otherwise it still lasts 10 seconds.
- Changed: a tap outside an iOS confirmation cancels it, and Enter picks "Cancel" in delete confirmations.
- Fixed: an Undo that could not save gave no second try, and sometimes no message. It now says what went wrong and offers Undo again.
- Fixed: Undo could stay on screen without working after a quick tab change, and survive "Open Plan" or "Go to Today".
- Fixed: at large text sizes the Undo message could run off the screen, and the buttons of iOS alerts were not buttons to VoiceOver.
- Fixed: "Planning defaults", "About & diagnostics" and "Edit time" did not open from the Tasks tab.
- Fixed: choices such as "1 h 30 m" or "Subjects" were cut off or broken inside a word at large text sizes.
- Fixed: on wide windows the Plan could open on a session you had set aside instead of the next one.
- Fixed: Tab could get stuck beside an empty task list on wide windows.
- Changed: on wider Android windows "Quick add" is the only add button for tasks, and messages use the full width.
- Changed: subject colors show on every session list, and a planned session's status is quieter than its time.
- Changed: field borders are easier to see in light mode, and a warning about too much work no longer looks like a link.
- Changed: Android quick add keeps its buttons on one row on most phones; setup buttons are no longer as wide as a tablet.
- Fixed: on Android phones the last lines of Today and Plan stayed under the add button.
- Fixed: titles of the iOS "Complete" and "Skip" sheets wrapped inside the bar on small phones, and iOS pages showed a line under the title before you scrolled.
- Fixed: Escape did nothing in the iOS "Complete", "Skip" and quick add sheets. It now cancels, and never while saving.
- Fixed: the "Continue" bar of custom study times in Android setup ran to the screen edges, and "session is gone" pages were cut off on very small screens.
- Changed: in landscape on a phone, or with very large text, the session bar is lower, so the page keeps more room. A long task name is shortened there; a screen reader still reads it whole.
- Fixed: in an iPad window smaller than the screen, the system's window buttons covered Back and Cancel.
- Fixed: "Study now" in the middle of a planned session no longer makes earlier missed sessions disappear from Today, and a missed session of a finished task no longer asks for a new plan.
- Fixed: in small windows and at large text sizes a long message at the bottom of the screen could run off the top. It now scrolls, and Undo and other buttons stay in reach. This includes setup's custom study times page.
- Fixed: at large text sizes the words beside "Schedule" were squeezed into a few letters a line. The button now goes under them on narrow screens.
- Fixed: on small Android phones turned sideways the add button could reach into the top bar while a message showed. Where there is no room for the add button and the message, the button now waits until the message has gone.
- Fixed: with smaller than usual text, long times in the session bar of a short window wrapped early.
- Fixed: on Android, quick add, Complete, Skip and action menus that fill a short screen now stop below the clock and status icons.

### Phase 5: Rescheduling and insights

- Added: the Insights screen. Planned and studied time for the last 7 days, work ahead by subject, deadlines by week, estimated and studied time, and unplanned work, each with a one-sentence summary. It stays right as time passes.
- Added: after three finished tasks of a type, Insights can suggest a better default estimate. Existing tasks keep theirs.
- Added: the weekly review. Studied and planned time for the last 7 days, deadlines in the next 7, overdue tasks, and "Plan this week". Open it from the Plan, or from a card on Today on the first day of the week.
- Changed: when work does not fit your study time, Insights says so first, with "Add study time"; the weekly review repeats it. Overdue work is counted in the deadline summary and looks as on Today. The estimates section says what it found.
- Changed: the weekly review shows the dates it plans, uses two columns on wide screens and opens fast with many tasks. Screen readers hear "45 minutes", not "45 m", on Insights and the review.
- Fixed: tapping the open tab again, or a button that jumps to another tab, dropped an edited form without asking.
- Fixed: after a deadline moved earlier, old sessions past it could stay in the next plan and hide work that still needed time.
- Changed: figures and missed sessions follow local midnight while the app is open.
- Changed: "Restore from a backup" says when the backup was made.
- Fixed: a read error right after saving a session could make the saved session look failed.

### Phase 4: Dashboard, planner, sessions (in progress)
- Plan generation off the UI thread, a diff against the current plan, and an all-or-nothing Accept that refuses stale proposals (data changed, or a session start already passed); study times and sessions data layer.
- Study sessions logic: start, pause, resume, complete and skip with an exact elapsed model (restarts, clock changes, midnight), switching between sessions, a long-session check, pin and edit time, Study now, missed sessions, recalculation on resume or a time-zone change, and the "plan needs attention" triggers.
- Plan review: generate a plan, see what fits and what does not, "Why here?" for each session, then accept or reject (full screen on phones, side panel on tablets); upcoming sessions on the Plan tab; one "Your plan needs attention" banner; "Schedule it now?" after adding a task.
- Study times: weekly times per day, copy to weekdays, one-off busy times, delete with Undo; reachable from Settings, an empty Plan tab and the plan review.
- Today: the next thing to do in every situation (next session, studying, paused, slipped, welcome back, done, no study times, no tasks), with Start, Pause, Resume, Complete, Skip and Study now; today's sessions and progress; overdue advice only when work is unplanned; snackbars no longer cover buttons at the bottom.
- Sessions: a Study timer screen, a session bar on every tab while you study, and session details where you can pin, move, skip or remove a planned session. "Remove session" in the plan review.
- Plan: a day strip with each day's load on phones, a 3-day view on mid-size screens and a 7-day view with unplanned work on wide screens; a list view at large text; missed sessions grouped.
- First run: a short setup for study times, session length, daily limit and theme, ending in quick add; Skip sets weekday evenings and offers "Edit study times" on Today.
- Every screen now has a clear empty, loading and error state with Retry, and an end-to-end test of the first week with restarts.
- Design fixes from the Phase 4 critique: honest wording before the first plan, today's total counts the running session, a one-row session bar (hidden on Today), Skip under "More", planned minutes and clearer day bars on Plan, a time grid that opens at the first session, and clearer setup and review screens for screen readers.
- Fixes from walking the app on an iPad, a foldable and an Android phone: a started session shows when it really began, Today no longer says the plan is done while a session is still ahead, truthful first-plan wording, "this device" instead of "this phone", and time ranges that stay on one line.
- Fixed: accepting a plan could delete a session you had already started, with its studied time, after "Unpin" in the plan review. Started sessions are never replaced, the review offers "Details" for them, their remaining work is counted once, and the delete confirmation includes their studied time.
- Session length, break, daily limit and theme can be changed in Settings; unplanned work is listed on the Plan at every size, also when no session is planned; a day over the daily limit is said in words and speech, and a day's load follows where the Plan shows each session.
- Database version 2: "Your plan needs attention" survives a restart and "Why here?" stays on accepted sessions. The upgrade backs up first, is one transaction and changes nothing if it fails (SEM-DB-006, Try again); a save interrupted by a kill is recovered on the next open.
- A session set aside keeps its time: the overlap error names it and says when. Once that time has passed, its remaining work shows as not planned on Today and Plan. On iOS, errors under picker rows can be read by VoiceOver.
- Second design batch: grid blocks show the subject and a pin, day names stay in view while the hours scroll, and the grid opens on today's next session. Accept stays in reach in the review, which now says when only a length changed. iOS buttons are used throughout on iOS, the timer keeps still on Pause, onboarding shows its step, and the attention banner is announced once.
- The 3-day Plan grid uses the whole width of a tablet held upright. On Android tablets and foldables the session bar, buttons and lists stay clear of the gesture area and the side navigation buttons, with and without a running session.
- Fixed: a finished session counted toward the daily limit from start to end, pauses included, so a session left open overnight could empty the next day's plan. The limit now counts the minutes studied, as Today and the Plan do.

### Phase 3: Scheduling engine
- Engine API (inputs, structured outputs, no ids, no user-facing text), time-zone-aware slot expansion with DST rules, effort to schedule, planning horizon and scoring with deterministic tie-breaks. Allocation (busy time, breaks, daily limit, splitting, exam revision window), pinned sessions with structured conflicts, whole-term capacity warnings and "Why here?" reasons; 200 tasks over 16 weeks plan in about 60 ms.

### Phase 2: Database and core data (in progress)
- Schema v1: all nine tables, CHECK constraints tied to `AppLimits`, the one-live-session index and DataVersion triggers, with a committed Drift schema snapshot and a test that fails on any unrecorded change.
- Adaptive design pass (impeccable critique, BD5/BD6): iOS tab bar, large titles, system font for iOS controls and inset grouped Settings; Android bar, rail or permanent drawer by window size; landscape phones stay compact; Settings opens inside each tab.
- Today leads with the next-action block and the date; empty states sit at the top of the page.
- Color: every Material role mapped and contrast-tested; capacity warnings use an indigo ink, red only for real errors; subject colors kept apart from the accent and warnings.
- Type: tabular numeric, timer and date-line styles.
- Safe database opening: integrity and version checks before open, a recovery screen (Restore, Start fresh that never deletes, Show details) on both platforms, and routing for corruption found while running.
- Civil time for deadlines and study times, so a 23:59 deadline stays 23:59 after travelling across time zones.
- Subjects and tasks: create, edit, complete, reopen and delete with Undo (10 s), soft delete everywhere, the subject delete choice, and a guard against deleting a task with a running session; platform-adaptive dialogs, pickers and forms.
- Coded errors for invalid input and missing records; a deterministic sample semester for tests and the Developer menu.
- Quick add from Today, Tasks and the shell; planning defaults in Settings; the full task form with milestones, grade weight and weekly repeat (up to 26, keeps local time across clock changes); progress; "Discard changes?" on every form; inline validation that keeps what was typed.
- Design pass on the forms and Today: native grouped rows on iOS, deadline near the top of the task form, Today/Tomorrow buttons and "Save and add another" in quick add, units stated once, the next five deadlines on Today, and "Overdue" instead of "Next deadline" for a late task.
- Fixes: databases left without tables by the Phase 1 build now open correctly; pushed pages regain the iOS swipe-back and Android page transitions.
- Developer workflow: `/harness` (dev, independent QA, ops) and `LEARNING.md`.

### Phase 1: Foundation
- Flutter app scaffold for Android and iOS (`dev.oliverdg.semester_os`), Flutter pinned to 3.47.7.
- Pure Dart `packages/semester_scheduler` with `SchedulerConfig` defaults checked against the scheduling doc.
- Theme tokens (light/dark, semantic and subject colors) with contrast tests.
- Router with four destinations and adaptive navigation (bottom bar, rail, extended rail).
- Error handling: coded failures, global handlers, provider error logging, diagnostics without personal content.
- Drift database skeleton opened through DbGuard (integrity and version checks).
- IBM Plex Sans 1.1.0 bundled (Regular, Medium, SemiBold; SIL OFL) and used by every text style; light/dark goldens of the Today empty state.
- Developer scripts (`tool/bootstrap.sh`, `tool/check.sh`, `tool/gen.sh`, `tool/test_integration.sh`) and GitHub Actions CI.

### Phase 0: Planning
- Reviewed implementation plan and design documents in `docs/`.
