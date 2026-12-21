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
| Today | single column in the order of UX_FLOWS §3 | two columns: next action + banner + sessions / progress + deadlines | built as two columns (content capped at 720 dp); the third region (weekly load + secondary card) arrives with the weekly review |
| Plan | 7-day chip strip with load bars above a day agenda | 3-day view | 7-day time grid + unscheduled tray on the right |
| Proposal review | full-screen route | full-screen route | side panel beside the Plan page (the page 5 : panel 6 by `flex`, with a divider); until the 7-day grid ships the page is the agenda list |
| Tasks / Subjects | list → detail route | list → detail route | master-detail (list 360 px + detail) |
| Insights | stacked charts | 2-column grid | 2- or 3-column grid |
| Study times | pushed page inside the current tab (Settings, Plan, review): one column up to 720, start-aligned pills that wrap, the forms scroll | same | same |
| Settings | page pushed inside the current tab (navigation stays visible) | same | same (master-detail later if Settings grows) |
| Session timer | full screen, content start-aligned | full screen, panel centred, max 560 | centered panel, max width 560 (`Space.timerMaxWidth`) |
| Session detail, Edit time | pushed page inside the current tab, one column | same | same, content capped on the page width |

The mini session bar sits above the NavigationBar (Android compact) or tab bar (iOS), and at the bottom of the content area beside the rail or drawer on Android medium/expanded (the content area is the shell's one Scaffold, beside the rail; the app has a single messenger, so a snackbar from any context rests above the bar and the page ends above it). Under 600 dp wide, or above 1.2x text size, its Pause/Resume and Complete buttons sit under the task so a long title never truncates; the whole bar is capped at 35% of the window height (the text scrolls inside), which keeps a 852x393 landscape phone usable at 2.0x. Tested at 360, 700, 1024 and 852x393 with 1.0 and 2.0 text scale.

## 3. Master-detail rules (expanded)

- Empty detail pane: "Select a task" with a quick-add button.
- Selection survives rotation and resize; shrinking to medium/compact keeps the selected item open as a pushed route.
- Switching items with unsaved edits triggers "Discard changes?".

## 4. Text scaling and orientation

- Tested at text scale 1.0, 1.5 and 2.0. At ≥ 1.3 the planner forces the agenda layout at every width.
- Forms and settings (quick add, the task and subject forms, Settings, Planning defaults) at text scale 2.0 on 360×800 and 852×393: no label is cut off. iOS rows wrap their titles, and a number row moves its label above the value when the row is narrower than 280 pt at the current text size; the Android quick-add sheet stacks its date and time fields above 1.15× text or below 360 dp and is at most 640 dp wide. Asserted by `test/features/design_gate_test.dart` (`expectNoTruncation`).
- Landscape phones use the compact layout with the NavigationBar; every page scrolls (PageScaffold), so content never clips. `test/app/shell_test.dart` covers 852×393 and 667×375 at text scale 2.0 on every tab and platform.
- No fixed heights on text containers; lists use lazy builders.

## 5. Testing matrix

| Check | How |
|---|---|
| Navigation per class | widget tests at 360, 700, 1024 dp |
| No overflow | widget tests at 360/700/1024 × text scale 1.0/2.0 on Today, Plan, Tasks, proposal |
| Resize behavior | widget test 1024 → 700 → 1024 keeps the selected task |
| Goldens | macOS only, light and dark, compact and expanded |
| Real devices/simulators | Phase 6: iPhone SE 3, iPhone 15 Pro Max, iPad mini, iPad Pro 13 (simulators present on this Mac); an Android phone and tablet emulator |
| Split screen | Phase 6 manual check on iPad (Split View) and Android tablet emulator (multi-window); result recorded |
