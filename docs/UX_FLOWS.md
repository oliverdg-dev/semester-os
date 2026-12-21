# SemesterOS UX Flows

Status: Phase 0 specification (2026-10-12). Copy in quotes is the shipping copy unless a later review changes it; widget tests assert it.

## 1. Navigation map

```
  Today ── Plan ── Tasks (Tasks | Subjects segment) ── Insights        (4 destinations)
    │        │        │
    │        │        └─ Task detail / form · Subject detail / form
    │        ├─ Proposal review · Weekly review · Availability (study times)
    │        └─ Session detail (from Today's Details or a session row, a Plan agenda row) · Edit time
    ├─ Session timer (from the mini session bar on any screen, or Today's "Open timer")
    └─ Header: Notices · Settings
                         └─ Planning defaults · Study times · Theme · Reminders · Backup ·
                            About & diagnostics · Developer (debug builds only)
  Quick add: Android FAB on Today and Plan (compact; Tasks has its own add action, which is quick add); rail or drawer button (medium/expanded, every tab); iOS "+" in the navigation bar of Today, Plan and Tasks
  Recovery screen: shown instead of the app when the database cannot be opened safely
```

## 2. First run and onboarding

```
  Welcome ──▶ Study times ──▶ Session length & breaks ──▶ Daily limit & theme ──▶ Add your first deadline (quick add)
     │            presets: "Weekday evenings 18–21" · "Weekends 10–16" · "Custom"
     └── Skip ──▶ Today (availability set to Mon–Fri 18:00–21:00, "Edit study times" link shown)
```

- Welcome: "SemesterOS plans your study time around your deadlines. Everything stays on this phone." Buttons: "Get started" / "Skip for now".
- Defaults: session 50 min, break 10 min, daily limit 4 h, theme follows system.
- Notification permission is never asked during onboarding.
- Planning defaults (Settings > Planning defaults) feed quick add and the full form from the first task on; onboarding does not ask for them.

## 3. Today

Order (compact):
1. Next-action block (the only primary button on the screen)
2. At most one attention banner. Priority: plan needs attention > term overload > overdue > backup reminder. Others go to Notices.
3. Today's sessions (list)
4. Progress: "1 h 40 m of 3 h studied today" with a bar
5. Deadlines: the next five open tasks ("Next deadlines"). The owner decided to keep the shipped "next five" instead of "next 7 days".
6. At most one secondary card: weekly review (on weekStartDay) first

### Next-action states

| Situation | Headline | Supporting line | Primary | Secondary |
|---|---|---|---|---|
| Session active | "Studying {task}" | "{elapsed} of {planned} · {subject}" | Pause | Complete |
| Session paused | "Paused: {task}" | "{elapsed} so far · {subject}" | Resume | Complete · Skip |
| Next session (today or later) | "Next: {task}" | "{start time} · {duration} · {subject}" | Start now | Details (opens the session detail) |
| Missed today, nothing upcoming | "A session slipped by" | "Let's find a new time." | Re-plan | — |
| No sessions planned, tasks open | "No sessions planned yet" | "Next deadline: {task}" ("Overdue: {task}" when late) and, on its own line, "{day} · {distance}" ("Sun 18 Oct · in 5 days") | Study now | Open Plan |
| No tasks | "Add your first deadline" | "SemesterOS plans the rest." | Quick add | — |
| No study times | "When can you study?" | "Set your study times to get a plan." | Set study times | — |
| All done today | "Today's plan is done" | "{h m} studied today" and, when something is planned on a later day, "Next: {task}, {when}" | Plan tomorrow (Open Plan when a later session exists) | — |

Which state shows (first match wins; one pure function, `chooseNextAction` in `lib/features/dashboard/domain/next_action.dart`):

1. A session is active.
2. A session is paused, or parked past its end: a planned, pinned session with studied time kept ("Pause and switch") whose planned end has passed. It reads as a paused session, "Paused: {task}" with "{elapsed} so far", Resume (starts it again, with the switch prompt if another runs), Complete and Skip, and the row label "Paused". It is never "missed" and never counts toward Welcome back. Before its end it is an ordinary upcoming session (rule 4 to 8).
3. No open task (completed ones do not count): "Add your first deadline".
4. A planned session of an open task whose time includes this instant: "Next: ..." with Start now. It leads even over a welcome back.
5. Two or more unresolved missed sessions and study times exist: "Welcome back" (below).
6. A planned session later today ("Next: ...").
7. Today's plan is done (a non-ad-hoc session was completed or skipped today) and a session is planned on a later day: "Today's plan is done", "{h m} studied today", one line "Next: {task}, Tomorrow 18:00", primary "Open Plan".
8. A planned session on a later day, nothing done today: "Next: ..." with "Tomorrow 18:00" or "Wed 14 Oct 18:00". A session that ends exactly now still leads; a minute later it is missed.
9. No study times: "When can you study?". It loses to 1 to 8, so a plan that exists is never hidden by it.
10. Exactly one unresolved missed session: "A session slipped by".
11. Today's plan is done, nothing planned later: "Today's plan is done" with Plan tomorrow.
12. Otherwise "No sessions planned yet" (open tasks, nothing planned), naming the earliest open deadline on two lines: "Next deadline: Problem set 5" and "Wed 14 Oct · in 2 days" (an overdue one reads "Overdue: ..."), with Study now and Open Plan. It is never shown while a session of an open task is still ahead.

Welcome back keeps Re-plan as the primary button and adds "Study now" as a text button, so a re-plan that can place nothing never leaves the student without a next step. A parked session (studied in part, then switched away from) is never missed: past its end it shows as paused (precedence 2) and keeps its studied time.

A missed session is unresolved until a plan is accepted after it (a non-ad-hoc session created after it): Accept clears the slip without a stored "last opened" time (tracking the real last open needs a schema change; see TODOS.md "Track when the app was last opened"). Exactly one filled button leads every state; the rest are text buttons.

What is built: all eight states with working buttons (Start now, Details, Pause, Resume, Complete, Skip, Open timer, Study now, Re-plan, Plan tomorrow, Open Plan, Set study times, Quick add). "Details" opens the session detail (§6); an active or paused block has "Open timer" as its secondary button instead (the mini session bar, §7, does the same from any screen). Each row of "Today's sessions" opens the session detail too. A running session ticks once a second (tabular numerals); a paused one does not tick, and neither does Today while hidden behind another tab or while the app is in the background. The spoken label of the elapsed line changes by whole minutes only. Today also wakes by itself at local midnight, when a planned session becomes missed and when a running one crosses the long-running line, so the date, the lists and the dialog follow the clock without a tap.

Banner: at most one, by the priority above. Built: "Your plan needs attention" and "{n} tasks are overdue" ("Plan it now"). The overdue banner shows only when an overdue task still has effort nobody planned (remaining effort above what its sessions still cover: an upcoming planned session covers its length; a session being studied, running or paused, covers its planned minutes minus the whole minutes already studied, never below 0; a parked one covers what is left of it, even past its end; a missed, completed or skipped one covers nothing); when every overdue task is fully planned there is no banner and the Deadlines rows still carry "Overdue since". The Notices destination in the header is required and not shipped yet (TODOS.md "Notices page"), as are term overload and the backup reminder, so a banner that loses to another is simply not shown for now. The weekly review card and the expanded layout's third region are left as empty slots until Phase 5.

Today's sessions list every session whose day is today (a session that began before midnight and ran past it belongs to the day it started; an unstarted one to its planned start day), each with its time range, a status word and icon, title and subject. Progress counts the minutes of finished (completed or skipped) sessions dated today against the planned minutes of today's sessions that are neither ad-hoc, skipped nor missed: "1 h 40 m of 3 h studied today" with a bar (full at most). With nothing planned it reads "25 m studied today" and shows no bar, never "0 of 0". A session still running counts once finished.

"Study now" starts an ad-hoc pinned session for the most urgent task immediately. Most urgent means the open task with the earliest deadline (date, then time of day); ties go to the title in alphabetical order, then the task id. This is the order of the task list, and Today uses the first open task of it for "Next deadline" and "Study now". The task is chosen from that order, never from the plan (preferred session length). If it overlaps a planned session, that session is shortened or superseded and "Your plan needs attention" appears.

### Welcome back

When 2 or more sessions slipped by and no plan has been accepted since ("since the last app open" is approximated this way until the last open is tracked, TODOS.md), Today shows one summary instead of individual alarms: "A few sessions slipped by. Let's re-plan from today." Action: "Re-plan". The planner collapses missed sessions into a "Missed" history group.

## 4. Tasks and subjects

**Quick add** (a sheet): Title, "Today" and "Tomorrow" chips above the Deadline (the chip matching the chosen date shows as selected), Deadline (date; time optional: a "Time (optional)" field that reads "End of day" until one is chosen, "Clear time" returns to it; on Android the date and the time share one row on a phone and stack at large text), Type (a picker that says what it plans: "Plans 2 h. Change in Settings.", from Planning defaults, "Plans 4 h." after choosing Exam). Return on the title with no date opens the date picker; with a date it saves; with an empty title it shows "Enter a title." The date picker opens at most a year back. "Save and add another" saves, keeps the sheet open, clears the title (focus returns to it), keeps the type, date and time and confirms under the title with a check mark: `"Essay" added.`; Cancel then reads "Done", which closes without asking when nothing new was typed, and the snackbar when the sheet closes says "Task added." or "3 tasks added." iOS builds the sheet from inset grouped rows (Title; chips, Deadline, Time; Type; Save and add another and More options as rows) with Cancel / Done and Save in the bar. Android: a Material bottom sheet above the shell; iOS: a Cupertino sheet with Cancel and Save in its bar. Both are as tall as their content; the Android actions (More options, Cancel, Save) stay pinned below the scrolling fields. Opened from Today's "Quick add" button (no-tasks state), the Tasks add action ("Add task": a "+" in the iOS navigation bar, an Android FAB), Today and Plan ("+" on iOS, the shell's FAB on Android compact) and the rail or drawer button (medium, expanded). Type is a picker, not a segmented control: six labels do not fit one at 360 dp or large text. Save → estimate from Settings > Planning defaults for the type (read at save time, so an edit made a moment ago applies; Assignment is 120 by default), priority Medium, status Incomplete, deadline = date + chosen time (23:59 for a date-only deadline, shown "Due Mon 12 Oct, end of day"). The snackbar then says "Task added." After a new task is saved the snackbar is two lines, "Task added." and "Schedule it now?", with a "Schedule" action that opens the Plan tab and builds a proposal (nothing is written until Accept; ignoring the snackbar writes nothing). It shows when quick add closes, not after "Save and add another" (that confirms under the title), and also after a new task or a weekly repeat from the full form; an edit says "Task saved" and offers nothing. "More options" closes the sheet and opens the full form with what was typed (title, date, time, type), without asking to discard. Errors sit under the field with an icon ("Enter a title.", "Use 200 characters or fewer.", "Choose a deadline."); a failed save shows "Couldn't save. Nothing was changed. (SEM-DB-003)" inside the sheet and keeps everything. Dragging the sheet down closes it while it holds no edits; once something was typed or chosen the drag is refused (a drag would skip the unsaved-changes prompt) and Cancel, Back and a tap outside the sheet ask first. The Android sheet is at most 640 dp wide.

**Full task form:** one order on both platforms: Title; Deadline (a date, then an "End of day" switch that is on by default: a date-only deadline shows "Due Fri 16 Oct, end of day"; switching it off sets 09:00 and shows a "Time" row to change it, switching it on clears the time); Subject (optional picker); Type (picker); Estimate (minutes, 1-10000, shown with "min" after the value; prefilled from the type default and following the type until the student types one); Priority (Low, Medium, High segmented control); then "More details": Grade weight (optional, whole number 0-100, shown with "%"), Description (optional, up to 5000 characters); Milestones; and, when creating, "Repeat weekly" (a switch). iOS: inset grouped sections with label-left, value-right rows (the title and the description are stacked rows with a small caption), no outlined boxes, every row at least 44 pt; Android: Material fields. The deadline and the estimate are on the first screen of a phone. A new task's date picker opens at most a year back; editing a task with an older deadline keeps that date pickable. Errors sit under the field with an icon: "Enter a title.", "Use 200 characters or fewer.", "Choose a deadline.", "Enter minutes from 1 to 10000.", "Enter a whole number from 0 to 100.", "Use 5000 characters or fewer.", "Enter a title or remove this milestone." (on the row), "Choose an end date.", "Choose a date on or after the first deadline.", "A weekly repeat creates at most 26 tasks. Choose an earlier end date." All errors show together, each clears as its field is edited, and everything entered stays after an error or a failed save.

**Milestones:** a checklist. "Add milestone" appends a row (label "Milestone n", a checkbox, the title); each row has Move up, Move down (disabled at the ends) and Remove. Reordering uses buttons, not a drag, so it works with a screen reader, a keyboard and large text. A title is required, up to 200 characters. Saving keeps the ids of kept rows, inserts new rows and soft-deletes removed ones.

**Weekly repeat** (new tasks only): the "Repeat weekly" switch reveals "Repeat until" (a date) and the live preview "Creates 10 tasks, Mondays 09:00, until Dec 15" ("Mondays, end of day" for a date-only deadline; "Creates 1 task" when the end is within the first week). The first task is on the deadline date, then one every 7 days while the date is not after the end date. At most 26 tasks: 27 or more is refused (the preview still says what was asked, Save shows the error), as is an end before the first deadline. The tasks are independent: each is its own task with its own milestones (copied unchecked after the first), created in one transaction (all or none). Deadlines are civil values, so every task keeps the first one's time of day across daylight saving changes (09:00 stays 09:00 on the wall clock; the instants are 7 days plus or minus an hour apart). A time that does not exist on one date (02:30 on a spring-forward day) stays as entered and moves to the first valid minute only when something needs the instant. Snackbar "10 tasks added."

**Progress:** tracked minutes (completed and skipped sessions) / estimate as a bar with "1 h 45 m of 2 h" under it (no "tracked", no percentage; a screen reader says "Studied 1 h 45 m of 2 h estimated"). The bar never passes full; over the estimate the numbers say how far ("3 h of 1 h"). Milestones are counted separately and show "2 of 5 done", with no effect on the bar. Task rows show the time line once something is tracked and the milestone line once there are milestones; the edit form always has a Progress section ("0 m of 2 h") whose milestone count follows the checkboxes. Status becomes In progress automatically on the first session start (`TaskRepository.markInProgress`, or `markTaskInProgress` inside the session service's transaction; the UI trigger arrives with sessions in Phase 4). Later starts and a Completed task change nothing. Completing sets Completed; "Reopen" returns it to Incomplete.

**Unsaved changes:** leaving any form (quick add, task, subject, planning defaults) with edits asks "Discard changes?" ("Your changes haven't been saved.") with "Keep editing" / "Discard". Keep editing leaves every field as it was. "Edits" means a difference from how the form opened: typing and then restoring the text is no change, and an estimate that only followed the type is no change. Covered: the back button and chevron, Android back and predictive back, and the iOS edge swipe (Flutter turns the native swipe off for a page that vetoes leaving, so with edits the guard adds its own left-edge swipe that opens the prompt; without edits the native swipe works). Saving closes without asking; a failed save keeps the prompt armed.

**Planning defaults** (Settings > Planning defaults): under the header "Estimates by type (minutes)", six rows named by type (Assignment 120, Project 360, Quiz 90, Exam 240, Reading 60, Other 60; 15-480 each; "min" after the value); "Week starts on" (Monday to Sunday, default Monday); under "When to suggest a new plan", "Changes by at least" (5-100, default 25, "%") and "And at least" (5-240, default 30, "min") with the footer "SemesterOS suggests a new plan when the time a task really takes differs from its estimate by at least this percentage and at least this many minutes." (the rule is both amounts, as in the scheduler: at least the percentage and at least the minutes). A screen reader hears the unit once ("Assignment, minutes", "Changes by at least, percent"). iOS: an inset grouped list with 13 pt headers, a borderless trailing number field in each row (the whole row, at least 44 pt, focuses it; the label moves above the value at large text sizes so it never truncates); Android: labelled Material fields with a unit suffix and a picker field. Save is in the bar. Errors sit under the field with an icon ("Enter minutes from 15 to 480.", "Enter a percentage from 5 to 100.", "Enter minutes from 5 to 240."); empty or non-numeric text is refused the same way. All bad fields show at once and typed values stay. Snackbar "Planning defaults saved". A new task takes the saved estimate of its type; existing tasks keep theirs. These settings are not scheduler inputs, so saving them never raises "Your plan needs attention".

**Tasks destination (built in Phase 2, batch B):** a "Tasks | Subjects" segment (iOS sliding segmented control, Android Material 3 segmented button) under the page title. Add action for whichever list shows: "Add task" / "Add subject", a "+" in the iOS navigation bar and a FAB on Android. Each task row has a complete / reopen toggle ("Mark {task} complete" / "Reopen {task}"), the title, the subject (swatch and name), the deadline ("Due Fri 16 Oct, end of day" or "Due Wed 21 Oct, 09:00"), "Completed" or "Overdue since {day}", and a "More actions" button (Edit, Mark complete / Reopen, Delete) that opens an action sheet on iOS and a bottom sheet on Android. Tapping the row opens the edit form. Open tasks sort by deadline, completed ones last. Each subject row has the swatch, name, course code, "{n} open · next due {day}" ("No tasks yet", "3 tasks, all done") and the same More actions button (Edit, Delete). "Next due" is the earliest deadline among open tasks, so an overdue open task shows there; completed and deleted tasks never count.

**Task form (the original minimal form; the full form above supersedes it, and these notes still hold):** Title, Deadline (date picker; a date-only deadline is 23:59 and shows "Due Fri 16 Oct, end of day"), Type (picker), Subject (optional picker, "No subject"). A new task takes its estimate from the type default and Priority Medium; editing keeps everything the form does not show (estimate, priority, grade weight, description, the time of day of the deadline, completion). Save is in the navigation bar (iOS) or app bar (Android). Errors sit under the field with an icon: "Enter a title.", "Use 200 characters or fewer.", "Choose a deadline."; everything typed stays on screen after an error or a failed save. Snackbars "Task added." / "Task saved". The Tasks add action "Add task" opens quick add (see above); "More options" reaches this form.

**Subject form:** Name, Course code (optional), Color (the 10-swatch palette, each announced by its color name, the selected one with a check mark). A new subject starts on the first palette color no other subject uses. Errors: "Enter a name.", "Use 100 characters or fewer." (name), "Use 20 characters or fewer." (course code). Snackbars "Subject added" / "Subject saved".

**Delete task:** confirmation "Delete {task}?" with "This removes {n} study sessions and {h m} of tracked time." (singular "1 study session"; "0 m" when nothing was tracked). Buttons "Cancel" / "Delete". If a session is live, no confirmation: a notice "Finish or skip the current session first." (SEM-SESSION-002) with OK. Snackbar "Task deleted" with "Undo" for 10 seconds (announced to screen readers). The snackbar does not stay for accessibility reasons beyond that, because an Undo is only valid for 10 seconds. Undo also ends when the student navigates anywhere (another tab, a form, a settings page) or deletes something else, and the snackbar closes with it. Undo brings back the task with its milestones and sessions; sessions never come back live.

**Delete subject:** with tasks: "Delete {subject}?" "It has 3 tasks." with the choice "Keep its tasks without a subject" (default) / "Delete its tasks too": a radio dialog with Cancel / Delete on Android, an action sheet with the two options and Cancel on iOS. With 0 tasks (deleted tasks do not count): a plain confirmation "Delete {subject}?" "This subject has no tasks." with Cancel / Delete and no choice. "Delete its tasks too" is refused with the live-session notice when one of the tasks has a live session. Snackbar "Subject deleted" with Undo restores the subject and its tasks' links (or the deleted tasks, milestones and sessions).

## 5. Study times (availability)

Seven day rows, each with time-range chips ("18:00–21:00") and "+ Add"; "Copy to weekdays". Below: "One-off busy times" as a dated list with "+ Add busy time" (date, start, end, note). Saving changes raises "Your plan needs attention".

**Built (2026-12-21).** Reached from Settings > Study times, from the Plan tab's "Set study times" and from the proposal review's "Add study time" (below); always a page pushed inside the current tab, so Back returns to where the student came from. `StudyTimesEditor` (`lib/features/availability/presentation/study_times_screen.dart`) is the screen's body without a navigation bar, so onboarding can show the same editor.

- Day rows follow the week start set in Planning defaults (Monday by default) and show every time of the day, earliest first. A chip reads "18:00–21:00" and is announced "Monday, 18:00 to 21:00, edit"; "+ Add" is announced "Add study time, Monday". A time that runs to midnight reads "18:00–24:00". Times are 24-hour everywhere in the app, whatever the phone's clock setting, and the time pickers are 24-hour too (a 12-hour mode is a later decision).
- Add and edit are a pushed form (Cancel by Back; "Save" in the bar): the day as the section heading, a Start row and an End row that open the platform time picker (Cupertino wheel on iOS, Material 3 dial on Android), and, when editing, "Delete study time" (a confirmation first, "Delete study time?" "Monday, 18:00–21:00. You can undo this.", as for tasks and subjects). A new time opens on 18:00–21:00. The wheel has no 24:00: choosing 00:00 as the end (with a later start) means midnight. Save, delete and copy confirm with a snackbar ("Study time added", "Study time saved"); a delete and a copy carry "Undo" (10 seconds, valid until navigation, as elsewhere). Undo of a delete never brings back an overlap: if the day changed meanwhile it is refused with "That study time can't come back: it now overlaps another one."
- Rules (the form shows each next to the End row, in the capacity colour with an icon, keeps what was typed, and every one is also enforced by `AvailabilityRepository` inside the write): the end is after the start ("End time must be after the start time."; this also covers equal times and a time that crosses midnight, which is two times: end one at midnight and start the next day's at 00:00); at least 15 minutes ("Use at least 15 minutes."); no overlap with another time of that day ("This overlaps another study time on Monday.", identical times included; touching times such as 18:00–19:00 and 19:00–20:00 are fine); at most 6 times a day ("Monday already has 6 study times. Remove one first."). Limits: `AppLimits.studyWindowMinMinutes`, `studyWindowsPerDayMax`.
- "Copy to weekdays": a picker asks which day to copy ("Copy which day?") and lists only the days that have times (even one, so the student sees what will be copied); with none, a notice says "Add study times to a day first, then copy them." and nothing else happens. Then that day's times are copied onto Monday to Friday (the other four when the source is a weekday; a weekend day is a valid source). When a target day already has different times, nothing is replaced silently: "Replace study times?" ("Tuesday and Thursday already have different study times. Copying Monday replaces them. You can undo this.", "Cancel" / "Replace"). Days that already hold exactly the source's times are left alone and are not named; when nothing would change: "Weekdays already match Monday." The copy is one transaction (all or nothing) and has Undo ("Copied Monday to weekdays") that restores the replaced times.
- Busy times: a list ordered by date, each row the date ("Wed 14 Oct", with the year once it is not this year's: "Fri 1 Jan 2027"), the range and the note, the whole row opens the form. The form has Date (the date picker, a year back at most, as for deadlines), Start, End and "Note (optional)" (200 characters, "Use 200 characters or fewer."), "Delete busy time" when editing (confirmed first, like a study time). It opens on today, 09:00–10:00. A past date, today, a daylight-saving day, a year boundary, a busy time that covers a whole study time and one that overlaps another busy time are all allowed (the engine subtracts the union). Snackbars "Busy time added" / "Busy time saved" / "Busy time deleted" (Undo).
- Unsaved edits ask "Discard changes?" on Back, the iOS edge swipe and Android system Back, like every form (§4); putting the value back is no change.
- "Your plan needs attention": a change raises it once, and only when a plan exists, meaning at least one planned, active or paused session that has not ended yet (what the Plan screen lists as upcoming). With no plan there is nothing to update and the first plan uses the new times; a save that changes nothing (the same times, a copy that matches) raises nothing.

## 6. Planning

**Plan screen:** persistent primary action "Update plan" (first time: "Generate plan"). While generating: the button shows inline progress and is disabled (a second tap starts nothing); navigation stays usable, and the review opens when the plan arrives. Once a plan is accepted the screen lists the upcoming sessions ("Upcoming sessions") grouped by day ("Today, Mon 12 Oct"), each with its time range, length, task, subject and a "Pinned" marker (a screen reader gets one item per session, read as the title, then the date and time, and the day as a heading); sessions that ended are not listed. A failed generation shows "Couldn't build a plan. Nothing was changed." (SEM-PLAN-003) with "Retry" and "Go to Today"; the existing sessions are untouched.

**Proposal review** (full-screen route on compact and medium widths, a side panel beside the Plan page on expanded; resizing between them keeps the same open proposal):
1. Summary line: "24 sessions over 3 weeks · 2 tasks don't fit · 1 deadline at risk", with a second line "1 added · 2 moved · 1 removed · 4 unchanged" on an update. A proposal with nothing to place reads "Nothing to schedule" with the reason (everything fits, or "Your plan needs at least one study time").
2. "Doesn't fit", "Planned later" and "Conflicts" sections, all above Accept so nothing is hidden when the student accepts. Capacity warnings (term overload, an overloaded day) use the indigo ink with an icon, never red. Conflict actions come from the warning taxonomy (DESIGN_SYSTEM §8): a conflict about a pinned session offers "Unpin" (it then rebuilds the proposal), "Remove session" removes it, and a task with no study time offers "Add study time". Status: all three are shipped. "Remove session" shows beside "Unpin" on pinned-session conflicts (not when the session is parked, which cannot be removed) and on "Task already complete" (the only conflict that never had an action before); it asks "Remove this session?" first, and once removed the proposal is built again exactly as after Unpin, with Accept off while that runs (a second tap removes nothing twice). A proposal made before the removal is stale (SEM-PLAN-001). "Session ends after the deadline" is not about a conflict the student can fix by removing, so it keeps no action. "Add study time" shows on a "Doesn't fit" row whose reason is not enough time or no study times, and on the term-overload row (DESIGN_SYSTEM §8); it opens the study-times editor on top of the review, and when study times or busy times changed on return the proposal is built again (as after Unpin), otherwise it stays as it was.
3. Week groups ("This week · 9 sessions", "Next week · ...", then "Mon 28 Dec 2026 – Sun 3 Jan 2027 · 2 sessions"; years show only when the span crosses a year) collapsed, except that a single week starts expanded so nobody accepts a plan without seeing its sessions; the student's own open or close sticks while the proposal is open (also across a resize between the page and the side panel), and a regenerated proposal starts from the default again. Expanding shows sessions with "Why here?" (its text lines up with the title above it; e.g. "Due in 2 days · High priority", the engine's first two reasons). Every row says what changes in words and an icon: Added (left out on a first plan, where every session is new), Moved ("Moved from Tue 13 Oct, 18:00") or Removed (struck through); unchanged rows carry no marker. Times are local wall time in the student's zone, so a week that crosses a daylight-saving change still reads 18:00 for an 18:00 session.
4. Accept / Reject. On a first-ever plan (no study session other than an ad-hoc one exists) Reject reads "Not now". With nothing to accept (no sessions, no removals) only "Close" shows. Accept is disabled while the plan is being committed, so a double tap commits once.
- Accept success: snackbar "Plan updated". Leaving the review by Reject, "Not now", Back or the iOS swipe writes nothing and drops the proposal.
- Stale (SEM-PLAN-001 and SEM-PLAN-002, same copy): the review stays open with a banner "Your plan changed. Regenerate?" and "Regenerate"; Accept is disabled until it is regenerated. SEM-PLAN-002 is also what a plan whose first start has passed by more than five minutes gets.
- Generation failed (SEM-PLAN-003): on the Plan screen, as above; when regenerating from an open review fails, the review keeps the previous proposal and shows "Couldn't build a plan. Nothing was changed." with "Retry".
- A write that fails inside Accept rolls back: the previous sessions stay, the review stays open and the error code is shown.

**Triggers** (banner "Your plan needs attention": "Your sessions stay where they are until you accept a new plan."): session skipped, missed or removed, task created/edited/deleted/completed, deadline changed, study times or busy times changed (when a plan exists, §5), actual time far from the estimate (evaluated when a session completes or is skipped). There is one banner however many triggers fire. It shows on Today (under the next-action block, with an "Update plan" button that opens the Plan tab and builds the proposal) and at the top of the Plan tab (the persistent "Update plan" button sits right under it, so the banner has no second button there). Skipping a session changes no session; only Accept clears the banner (Reject, "Not now" and Back leave it). The app never moves sessions without Accept. The app root keeps the watchers running on every tab, so a change made on any screen is noticed.

**Session detail** (built; pushed page inside the current tab, `Session`): reached from Today ("Details" under "Next: {task}", or any row of "Today's sessions") and from a row of the Plan agenda. It lists Task, Subject, When ("Tue 13 Oct, 18:00 to 19:00"), Length, Status (Planned, Missed, Active, Paused, Completed, Skipped), the studied time once there is any, and Pinned (Yes / No). What it offers depends on the state, from one rule (`SessionAllows`):

| State | Actions |
|---|---|
| Planned, not yet ended | Start now, Pin / Unpin, Edit time, Skip, Remove session |
| Missed (ended, never started) | Start now, Edit time, Skip, Remove session (no Pin: a missed session is not part of the plan) |
| Active | Pause, Complete, Open timer, Skip |
| Paused, or started and moved on ("parked", at any time) | Resume, Complete, Open timer (once it is paused or past its end), Skip; never Edit time or Remove (the studied time would be lost) |
| Completed, Skipped | none, only the facts and the studied time |

- Pin / Unpin writes at once. Neither raises "Your plan needs attention": the plan the student sees did not change (ARCHITECTURE §7).
- "Edit time" opens a pushed form: Date, Starts, Ends (the platform pickers). An end before the start means the next day ("00:30, next day"); an end equal to the start says "The end must be after the start." Overlapping another session and times outside the study times show their message and code under Ends as soon as they are picked ("... (SEM-SESSION-003)", "... (SEM-SESSION-004)"), Save writes nothing then, and what was typed stays. Over the daily limit shows "This goes past your daily limit" and still saves ("Time saved. This goes past your daily limit."). Saving pins the session (a new plan keeps it where the student put it) and closes the form; "Discard changes?" asks on Back with edits. A failing write shows its code in place and keeps the input; a second tap on Save while one runs writes nothing twice.
- "Remove session" (planned or missed sessions that never started) asks "Remove this session?" ("{task}, {when}. Update your plan afterwards to find a new time.", Cancel / "Remove session"). Decision: a confirmation, not an Undo snackbar, because the screen closes on removal and an Undo would not survive the navigation. It raises "Your plan needs attention" once (new trigger `sessionRemoved`, so the student can fill the gap). A session with studied time is refused (SEM-SESSION-005); skip or complete it instead.
- A session that vanishes while the screen is open (removed in the review, its task deleted) closes the screen; one that never existed reads "That session no longer exists."
- Skip asks the same "Skip this session?" sheet as on Today and raises the banner once.

## 7. Sessions

- Start: from Today, Plan or session detail. A second start while one is live: "You're already studying {task}. Pause it or finish it first." Buttons "Pause and switch" / "Finish and switch" / "Cancel".
- Mini session bar above the navigation on every screen while a session is active or paused: task, elapsed (tabular), Pause/Resume, Complete. Tap → Session timer.
- Built (mini session bar): shown on every tab and every page pushed inside a tab, while a session is active, paused or parked past its end (which reads as paused); hidden on the timer screen itself; it survives navigation and a restart because it reads the stored session. The line reads "5:00 of 1 h" while running and "4:00 so far" while paused; the spoken label changes by whole minutes ("Studying Essay, 5 m of 1 h. Open the study timer"). Below 600 dp wide or above 1.2x text size the buttons sit under the task, so a long title is never cut; the bar never takes more than 35% of the window height (the text scrolls inside it). Snackbars rest above it.
- Built (Session timer, `Study timer`): reached from the mini bar or Today's "Open timer". Task and subject, the elapsed time in large tabular figures, "{n} m planned" (and " · {m} m over" from the first full minute past the plan), a state line (Studying, Paused, Planned time reached), Pause / Resume (primary), Complete, Skip. Decisions where this document was silent: the timer keeps counting past the planned end (the state line says "Planned time reached", then the "m over" count; nothing stops or asks at that moment); the long-running guard (more than planned + 60 minutes) asks on this screen exactly as on Today ("Still studying {task}?"); Skip is offered for active and paused sessions; the screen closes itself when the session ends; with no session it reads "No session is running". Only the digits tick; the state line is a live region, so a screen reader hears a state change (Studying to Paused) and never every second; the plan line changes by whole minutes. The panel is centred, at most 560 dp wide.
- Complete sheet: "How long did you study?" minutes field prefilled with elapsed. "Save".
- Skip sheet: "Skip this session?" options "Didn't start" / "Studied some: __ min". Copy stays neutral; no guilt. "Studied some" takes 1 to 1440 minutes, prefilled with what ran; Complete takes 0 to 1440 (0 means "I didn't really study"); a number outside the range shows "Enter minutes from {lo} to 1440." under the field and writes nothing. Skipping raises "Your plan needs attention" and changes no other session until Accept. Errors show inside the sheet with their code.
- Built (Today): the sheets above, the switch prompt (an action sheet on iOS, a list sheet with a Cancel row on Android) and the long-session dialog, which also offers "Keep studying" (leaves the session running; asked again on the next Complete or the next time Today opens). Today asks when it opens, after a restart and the moment the line is crossed while it is open. Every action is single-flight: a second tap while one runs does nothing.
- Long-session dialog (elapsed over planned + 60 min, including after restart): "Still studying {task}? You've had it open for {h m}. How long did you actually study?" minutes prefilled with the planned duration. "Save".

## 8. Weekly review

Reachable from Plan at any time and as the Today secondary card on weekStartDay (all day, hidden after dismiss or after "Plan this week" is accepted).
- "Last 7 days: {studied} studied of {planned} planned"
- "Coming up: {n} deadlines" (overdue listed separately)
- Action "Plan this week" → proposal for today to today + 6.

## 9. Insights

- Planned vs studied (7 paired bars), workload by subject (horizontal bars), deadline concentration (list by week with counts), estimate vs actual (per type, plain text).
- Calibration card (≥ 3 qualifying tasks of a type): "Your Assignments usually take about 2 h 45 m. Use that for new ones?" Buttons "Use 2 h 45 m" / "Not now".
- Every chart has a one-sentence summary above it.

## 10. Backup and restore

- Settings > Backup shows "Last backup: {date}" or "Never backed up". "Back up now" opens the platform save dialog; success: "Backup saved". If the platform cannot confirm the save, the limitation is shown and the timestamp does not change.
- Reminder on Today (when ≥ 1 task exists and no backup in 30 days, not dismissed in the last 30 days): "Back up your semester. Your data lives only on this phone." Actions "Back up now" / "Later".
- Import: pick file → validation → "Replace everything on this phone with this backup from {date}? {n} tasks, {m} subjects. This can't be undone." Buttons "Back up current data first" / "Replace" / "Cancel". Errors name the problem and code: "This backup is from a newer SemesterOS (format 2). Update the app, then try again. (SEM-BACKUP-004)".

## 11. Recovery screen

Shown instead of the app when the data file is refused at start, or when corruption surfaces while the app runs. A screen with the platform navigation bar (title "SemesterOS"): the message "SemesterOS couldn't open your data safely." (at runtime: "SemesterOS couldn't read your data safely."; for a file from a newer app: "This data was made by a newer version of SemesterOS." plus "Update SemesterOS to open it, or restore an older backup."), then a list:

- "Restore from a backup" ("Use the backup saved on this phone."): present only when a backup file exists and passes the same integrity check; absent otherwise, so every visible control works. Moves the current files aside, installs the backup (which stays), reopens the app.
- "Start fresh" ("Your current data stays saved as a file; nothing is deleted."): moves the database and its `-wal` and `-shm` files together to a timestamped name, then opens an empty database.
- "Show details" / "Hide details": reveals "Error code SEM-DB-001" and nothing else (no file content, no version dump).

While an action runs both are disabled. If it fails: "Couldn't finish. Your files are still on this phone. Error code SEM-DB-005", and the buttons work again. Neither action asks for confirmation because neither deletes anything; the moved files stay in the app folder.

## 12. Reminders (Phase 7)

Settings > Reminders toggle. Turning it on shows "SemesterOS can remind you 10 minutes before each study session. Allow notifications?" then the system prompt. "Show task names in notifications" (default on). If permission is denied: "Notifications are off. You can turn them on in system settings."

## 13. Empty states

| Screen | Headline | Line | Action |
|---|---|---|---|
| Today (no tasks) | "Add your first deadline" | "SemesterOS plans the rest." | Quick add |
| Plan (no plan) | "No plan yet" | "Add a deadline and your study times, then generate a plan." | Generate plan |
| Plan (no study times; shown when an open task exists) | "When can you study?" | "Your plan needs at least one study time." | Set study times (opens Settings > Study times inside the Plan tab; Back returns to Plan, which then offers "Generate plan") |
| Tasks | "Nothing due yet" | "Add assignments, exams and readings as they come up." | Quick add |
| Subjects | "No subjects yet" | "Subjects group your tasks by course." | Add subject |
| Insights | "Insights appear after your first studied session" | "Start a session and come back here." | Go to Today |
| Weekly review (no data) | "A quiet week" | "Nothing was planned or studied in the last 7 days." | Plan this week |
| Notices | "All clear" | "Nothing needs your attention." | — |

## 14. Developer menu (debug builds only)

Settings > Developer: "Seed sample semester" (same fixture as tests), "Reset database", "Clock offset" (+1 day, +3 days, Sunday 20:00; not persisted), "Force recovery screen", "Dump database to JSON".
