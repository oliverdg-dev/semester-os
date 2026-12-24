# SemesterOS Responsive Design

Status: Phase 0 specification (2026-10-12). Layout depends on the window width class, never on the device model.

## 1. Width classes

| Class | Window | Android navigation | Android gutter |
|---|---|---|---|
| Compact | width < 600, or height < 480 | NavigationBar (bottom), FAB for quick add | 16 |
| Medium | 600–839 | NavigationRail with labels and quick-add button | 24 |
| Expanded | ≥ 840 | Permanent NavigationDrawer (240 dp, widens with text size up to 360) with quick-add button | 24 |

iOS (BD6) keeps the system tab bar at every size and a 16 pt gutter that lines up with the navigation bar's large title; iPad layouts still restructure content by class (§2).

The class comes from `WidthClass.ofSize(MediaQuery.sizeOf(context))` of the app window, so split-screen, slide-over, freeform windows and rotation all re-evaluate. A window shorter than 480 (a phone in landscape) stays compact whatever its width (changed 2026-10-12 after the impeccable critique: landscape phones were getting the tablet layout). Breakpoints may move if Phase 6 testing shows a better split; changes are recorded here.

Content max width is 720 for reading columns; extra space goes to secondary panes, not wider text.

## 2. Screens

| Screen | Compact | Medium | Expanded |
|---|---|---|---|
| Today | single column in the order of UX_FLOWS §3 | two columns: next action + banner + sessions / progress + deadlines | built as two columns capped at 720 dp; where the content area is at least 1024 dp (720 + 24 + 280) the secondary card (weekly review) has a third region of 280 dp at the top right, otherwise it closes the page under both columns, as on compact and medium. Weekly load in that region is not built (TODOS.md "Phase 6 layout pass") |
| Plan | 7-day chip strip with load bars above the agenda of the chosen day | 3-day time grid | 7-day time grid + unscheduled tray on the right |
| Proposal review | page pushed inside the Plan tab (navigation stays visible) | same | side panel beside the Plan page (the page 5 : panel 6 by `flex`, with a divider); the page beside the panel takes the compact layout (day strip + agenda). In every width the actions are pinned under the scrolling review (at most 40% of its height) |
| Tasks / Subjects | list → detail route | list → detail route | master-detail (list 360 dp, divider, detail with the rest), §3 |
| Weekly review | one column, the action pinned below | one column, the action pinned below | 2 columns, each scrolling on its own: last 7 days and the action, then coming up and overdue (rows built lazily) |
| Insights | stacked sections up to 720 | 2 columns (1 below 440 dp of content at text 1.0, scaled with text) | 2 or 3 columns (a column is at least 270 dp at text 1.0); the suggestion and a leading shortfall span them; sections fill rows in reading order and the last one takes the rest of its row |
| Onboarding | one column up to 720, start-aligned, every page scrolls (buttons sit at the end of the content, so at 852x393 or text 2.0 they are reached by scrolling); the custom times page pins "Continue" as the Scaffold's bottom bar | same | same |
| Study times | pushed page inside the current tab (Settings, Plan, review): one column up to 720, start-aligned pills that wrap, the forms scroll | same | same |
| Settings | page pushed inside the current tab (navigation stays visible) | same | same (master-detail later if Settings grows) |
| Session timer | page pushed inside the current tab, content start-aligned | same, panel centred, max 560 | centered panel, max width 560 (`Space.timerMaxWidth`) |
| Session detail, Edit time | pushed page inside the current tab, one column | same | same, content capped on the page width |

The mini session bar sits above the NavigationBar (Android compact) or tab bar (iOS), and at the bottom of the content area beside the rail or drawer on Android medium/expanded (the content area is the shell's one Scaffold, beside the rail; the app has a single messenger, so a snackbar from any context rests above the bar and the page ends above it). It is one row at every width and text size (the text wraps beside the button, so a long title is never cut), is hidden on Today and the timer, and is capped at 35% of the window height (the text scrolls inside), which keeps a 852x393 landscape phone usable at 2.0x. Beside the rail or drawer nothing is below the bar, so its surface reaches the window edge while its text and button stay above the bottom system inset (added below the 35% cap); above the NavigationBar or tab bar the bar adds no inset (`test/features/sessions/mini_session_bar_inset_test.dart`). When no bar shows beside the rail or drawer (no live session, Today, the timer), pages keep the inset themselves (`test/features/sessions/shell_bottom_inset_test.dart`). The bar's text and button also stay clear of side insets; beside the rail or drawer the navigation alone takes the left one (`test/features/sessions/shell_side_inset_test.dart`). Tested at 360, 700, 1024 and 852x393 with 1.0 and 2.0 text scale.

**Plan layouts (built 2026-12-22, `lib/features/planner/presentation/plan_layout.dart`, `plan_strip.dart`, `plan_grid.dart`, `plan_extras.dart`).** `planLayoutFor(width class, text scale)` picks the layout: compact = day strip + agenda of the chosen day, medium = 3-day time grid, expanded = 7-day time grid with the unscheduled tray (200 dp, on the right) and the page not capped at the 720 reading width (`PageScaffold(fullWidth: true)`); the medium 3-day grid is not capped either (a time grid is not a reading column; agenda and compact stay capped); from text scale 1.3 (exactly 1.3 included, 1.29 not) every width shows the agenda of upcoming sessions. While the proposal side panel is open on an expanded window the page is about phone width, so it takes the compact layout. Rules the first specification left open: Without a tray beside the grid (compact, medium, large text), unplanned work is listed below the plan (UX_FLOWS §6).
- One focus day (`planFocusDayProvider`, null = today, follows midnight) drives all three: the strip's chosen day, the first day of the 3-day grid, the week of the 7-day grid. Previous and Next move it by a week (compact, expanded) or 3 days (medium); "Today" returns. It survives tab switches and resizes (1024 → 700 → 1024 keeps it). The week starts on Planning defaults > "Week starts on".
- Grid geometry: an hour is 64 dp; a block is drawn at least 48 dp tall (45 minutes), so a 15 minute session stays a tap target. A block's top is the wall-clock minute its part of the session starts at (so columns line up) and its height is the real time of that part, so a DST day (23 or 25 hours) keeps true lengths; a session across midnight has a part on each day. The known limit: a block that itself spans the spring-forward gap ends at the wall time of its real length, not at the label's end (the gap hour has no place on a wall-clock axis). Sessions that overlap sit side by side and their day's column grows with the number of lanes, so no lane is narrower than a lane of a day without overlaps. A lane is never narrower than 48 dp: when the week needs more room than the window has (48 dp for the hour axis plus 48 dp per lane; for example four overlapping sessions every day on a 519 dp grid) the grid scrolls sideways instead of shrinking the lanes (`test/features/planner/plan_followups_test.dart`, 2, 3 and 4 lanes at 1024x768 and 700x900, both platforms). A session is drawn where its day rule files it (`sessionDay`, as Today and the agenda): at its real start when it has begun, otherwise as planned, so a session begun on another day than planned shows on the same day in the agenda and the grid. The hours shown start at the hour of the earliest session (22:00 at the latest, so at least two hours show; 08:00 with none). They end at 20:00 or six hours after the start, whichever is later, never past 24:00, so fewer than six show when the first session is after 18:00. A block that must be drawn past 24:00 to stay 48 dp tall (a short one just before midnight) keeps its true start, and the grid gets the extra room below the last hour. The hours are widened to hold every session (a part that starts at 00:00 therefore opens the grid at 00:00). The grid is a sliver of the one page scroll: the day headers (with the over-limit cue) stay pinned under the app bar while the hours scroll, and the week range bar stays with them in windows at least 600 dp tall (in a shorter one it scrolls away). "Update plan" scrolls like other content. The page scrolls by itself only once per visit for each range the student chooses (the first look at the Plan, Previous, Next, "Today"): just far enough to show today's running or next session below the pinned days, and not at all when it is already visible. A clock tick, midnight, a week rollover, a data change, rotation, a layout change, and opening or closing the review never move it. Asking to see a block (keyboard focus, a screen reader) brings it out from under the pinned days. A block taller than the room is shown from its start. Tab goes through the days (and the bar) and then the hours and the tray beside them, each as its own traversal group, because one reading order across a pinned and a moving part skips blocks. A landscape phone (under 480 dp tall) uses the compact layout, so it has no grid.
- Grid blocks (DESIGN_SYSTEM §7): below 96 dp of width the title uses the smaller label style and the time is the start only. Short or narrow blocks drop, in order, the subject, extra title lines, then the time of a narrow pinned block.
- The agenda fallback and the other layouts all end with the missed history group (UX_FLOWS §3, §6). No drag exists anywhere: blocks open the session detail.

## 3. Master-detail rules (expanded)

Built 2026-12-24 (`lib/features/tasks/presentation/master_detail.dart`, the `ShellRoute` of the Tasks branch in `lib/app/router.dart`).

- **One navigator.** The list page and the task and subject forms share a navigator inside the Tasks tab. On an expanded window that navigator is the detail pane and the list moves beside it; below expanded it is the whole tab, so the form is a pushed page with Back. Navigator and list keep their state across the move, so rotation and resize lose neither unsaved text, focus nor scroll position, in either direction. The window width decides during build (the shell hands down the width beside its navigation, `ShellContentWidth`), and the list moves one frame after the shell has changed layout: moving both in one frame trips a framework assertion when a sheet or dialog is open. Routes (`/tasks/task/:id`, `/tasks/subject/:id`, `.../new`) work at every width. Settings, Study times, the session timer and session detail cover the whole tab, both panes.
- **Narrow detail.** Where the detail would get less than 200 dp (the Android drawer widened by large text on a window just over 840), the window keeps one pane.
- **Empty detail:** "Select a task" with "Quick add", or "Select a subject" with "Add subject". While the list is empty it has no button: the list offers that action already.
- **One form:** the pane never stacks forms. Quick add's "More options" replaces the open form; if that form has unsaved edits, "Discard changes?" is asked while the sheet is still open, and "Keep editing" stays in the sheet with what was typed.
- **Selected row:** a 4 dp bar at its start edge and a fill, and "selected" in semantics. Subject rows stand 8 dp in from the pane edge, selected or not, so the bar clears the swatch.
- **Pane bar:** a Close (X) button where a pushed page has Back. Close, system Back and the iOS edge swipe shut the detail; a second Back leaves the tab's root as before.
- **Unsaved edits:** choosing another row, "Add subject", the other segment, Close, Back, re-tapping the Tasks tab, a jump to the tab's root and deleting the open item ask "Discard changes?" once. "Keep editing" leaves the form and the selection (and, for delete, the item). Choosing the open row again does nothing. Switching to another tab asks nothing: the form waits there.
- **After an action:** Save and Delete shut the detail (empty state; Delete's Undo restores the row, it does not reopen it). Complete or reopen from the list leaves the form open. Save closes the form's own page, never a dialog or page above it, and waits while its tab is hidden. An item deleted by anything else closes its page in the pane, so the route is the list again (a page pushed below expanded shows "not found").
- Entry points in other tabs (Today, Insights) still open the form in their own tab.

## 4. Text scaling and orientation

- Tested at text scale 1.0, 1.5 and 2.0. At ≥ 1.3 the planner forces the agenda layout at every width.
- Forms and settings (quick add, the task and subject forms, Settings, Planning defaults) at text scale 2.0 on 360×800 and 852×393: no label is cut off. iOS rows wrap their titles, and a number row moves its label above the value when the row is narrower than 280 pt at the current text size; the Android quick-add sheet stacks its date and time fields above 1.15× text or below 360 dp and is at most 640 dp wide. Asserted by `test/features/design_gate_test.dart` (`expectNoTruncation`).
- Landscape phones use the compact layout with the NavigationBar; every page scrolls (PageScaffold), so content never clips. `test/app/shell_test.dart` covers 852×393 and 667×375 at text scale 2.0 on every tab and platform.
- No fixed heights on text containers; lists use lazy builders.

## 5. Testing matrix

| Check | How |
|---|---|
| Navigation per class | widget tests at 360, 700, 1024 dp |
| No overflow | widget tests at 360/700/1024 × text scale 1.0/2.0 on Today, Plan, Tasks, proposal; the Plan layouts also at 852x393 and text 1.0, 1.29, 1.3 and 2.0 (`test/features/planner/plan_layouts_test.dart`) |
| Resize behavior | widget tests 1024 → 700 → 360 → 852x393 → 1366 keep the item, unsaved text, focus and scroll (`test/features/tasks/master_detail_test.dart`) |
| Goldens | macOS only, light and dark, compact and expanded (the Plan layouts also medium: `test/goldens/plan_layout_*.png`) |
| Real devices/simulators | Phase 6: iPhone SE 3, iPhone 15 Pro Max, iPad mini, iPad Pro 13 (simulators present on this Mac); an Android phone and tablet emulator |
| Split screen | Phase 6 manual check on iPad (Split View) and Android tablet emulator (multi-window); result recorded |
