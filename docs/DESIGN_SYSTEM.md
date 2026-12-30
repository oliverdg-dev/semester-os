# SemesterOS Design System

Status: tokens implemented in `lib/app/theme/tokens.dart` (Phase 1, 2026-10-12; revised by the Phase 2 design pass on 2026-10-12 after the impeccable critique in `.impeccable/critique/`, decisions BD5/BD6); `test/theme/contrast_test.dart` recomputes every ratio below and fails if any drops under its target. IBM Plex Sans 1.1.0 is bundled (see §3).

## 1. Brand

- **Promise:** Know what matters. Know what to do next. Stay in control of your semester.
- **Personality:** calm, exact, on your side. The app is a steady study partner, not a coach that scolds.
- **Classifier:** OPERATE (app UI) everywhere. Utility language: orientation, status, action. Onboarding has one short welcome moment and nothing more.
- **Use scene:** a student glancing at the phone between classes in daylight, and planning at a desk on Sunday evening. Light theme by default, follows the system setting, dark fully supported.
- **Voice:** short, supportive, specific. "Three tasks remain. Let's find a realistic time for them." Never "You failed", never guilt, no exclamation marks in warnings.
- **Avoid:** card mosaics, gradients, glows, decorative blobs, emoji in UI, icon-in-colored-circle grids, centered-everything layouts, cream-and-serif, neon-on-black.

## 2. Color tokens

Text targets: 4.5:1 for body text, 3:1 for large text and UI boundaries. Ratios below were computed on 2026-10-12 (WCAG relative luminance).

### Light

| Token | Hex | Contrast (on surface #FFFFFF / background #F6F7F8 / surfaceVariant #EEF0F2) |
|---|---|---|
| background | #F6F7F8 | |
| surface | #FFFFFF | |
| surfaceVariant | #EEF0F2 | |
| divider | #E3E6EA | decorative only |
| outline (interactive borders) | #838B95 | 3.45 / 3.21 / 3.02 (3:1 on all three: a selected row's check circle sits on surfaceVariant) |
| textPrimary | #15181C | 17.81 / 16.60 / 15.59 |
| textSecondary | #4A525C | 7.92 / 7.38 / 6.93 |
| accent | #0F766E | 5.47 / 5.10 / 4.79 |
| onAccent | #FFFFFF | 5.47 on accent |
| accentContainer | #D5F0EC | |
| info | #3B5B7A | 7.09 / 6.61 / 6.20 |
| attention | #8A5A00 | 5.93 / 5.53 / 5.19 |
| capacity | #52398F | 8.97 / 8.36 / 7.85 |
| success | #1E7A3C | 5.38 / 5.01 / 4.71 |
| danger | #B42318 | 6.57 / 6.13 / 5.75 |

Containers for banners (text on them uses the matching strong color or textPrimary): infoContainer #E6EEF6, attentionContainer #FFF1D6, capacityContainer #ECE8F6, successContainer #DFF3E5, dangerContainer #FDE7E5. Their ratios are covered by `test/theme/contrast_test.dart`.

### Dark

| Token | Hex | Contrast (on surface #1A1D21 / background #111315 / surfaceVariant #23272C) |
|---|---|---|
| background | #111315 | |
| surface | #1A1D21 | |
| surfaceVariant | #23272C | |
| divider | #2C3136 | decorative only |
| outline | #6B7380 | 3.53 / 3.89 / 3.14 |
| textPrimary | #E8EAED | 14.03 / 15.45 / 12.46 |
| textSecondary | #A9B0B9 | 7.73 / 8.51 / 6.87 |
| accent | #5EC4B6 | 8.09 / 8.91 / 7.19 |
| onAccent | #04201D | 8.17 on accent |
| info | #9DB8D6 | 8.26 / 9.10 / 7.34 |
| attention | #F2C063 | 10.06 / 11.08 / 8.94 |
| capacity | #B09FDB | 7.11 / 7.83 / 6.31 |
| success | #7BD39A | 9.36 / 10.31 / 8.32 |
| danger | #FF8A80 | 7.41 / 8.16 / 6.58 |

Dark containers: accentContainer #12403B, infoContainer #1D2B3A, attentionContainer #3A2C10, capacityContainer #29234A, successContainer #173222, dangerContainer #3D1D1B (each passes 4.5:1 with its strong color and with textPrimary; see test/theme/contrast_test.dart).

### Color rules

- **capacity** (more work than time) is an indigo ink, never red: the app is honest about capacity without sounding an alarm (owner, 2026-10-12). **danger** is only for real failures and destructive confirmations; Material's `error` role maps to it.
- Every Material color role is mapped explicitly from the palette in `schemeFor()` (`lib/app/theme/app_theme.dart`), not derived from a seed, and `test/theme/contrast_test.dart` checks each on-color pair at 4.5:1. Sheets, dialogs and menus share the surface color; snackbars use the opposite theme's surface, text and accent.

### Subject palette (10 colors, stored as `colorIndex`)

Used as a swatch next to the subject name (never as the only identifier).

| Index | Light | vs #FFFFFF | Dark | vs #1A1D21 |
|---|---|---|---|---|
| 0 Blue | #255893 | 7.25 | #7CAADE | 6.98 |
| 1 Plum | #8F3D8F | 6.50 | #C270C2 | 5.15 |
| 2 Green | #339955 | 3.60 | #94DBAC | 10.46 |
| 3 Rose | #8E294B | 8.17 | #DA819E | 6.13 |
| 4 Orange | #A54312 | 6.16 | #EF986C | 7.55 |
| 5 Olive | #719C1C | 3.24 | #C0E774 | 12.02 |
| 6 Ochre | #AA7B0E | 3.78 | #F3C968 | 10.76 |
| 7 Sky | #1281A5 | 4.46 | #6CCEEF | 9.43 |
| 8 Slate | #535A65 | 6.96 | #9AA2AC | 6.55 |
| 9 Brown | #815637 | 6.33 | #CEA88D | 7.74 |

Swatches stay visibly apart from the accent and capacity colors (RGB distance above 50) and from each other (above 40) so a subject never reads as a link, a selection or a warning; the contrast test enforces both.

## 3. Typography

- Typeface: **IBM Plex Sans** (SIL OFL) for content on both platforms (headlines, the next action, body, numbers). On iOS, controls use the system face (SF, `kIosSystemFontFamily`): navigation titles (17 pt semibold), large titles, tab bar labels, settings rows and form rows (owner, 2026-10-12; form rows added 2026-10-13). Android uses Plex throughout.
- Plex is bundled in `assets/fonts/` (Regular 400, Medium 500, SemiBold 600, version 1.1.0, licence in `assets/fonts/OFL.txt`) and set via `kAppFontFamily` in `lib/app/theme/app_theme.dart`; `test/theme/font_test.dart` checks the files, the pubspec weights and that every text style uses it. No runtime font fetching (google_fonts runtime loading breaks offline-first).
- Tabular figures (`FontFeature.tabularFigures()`) for times, durations, timers and numbers in tables.
- Scale (logical px / line height): displaySmall 32/40 SemiBold · headlineSmall 24/32 SemiBold (the Today next action, one step above every other content heading) · titleLarge 20/28 SemiBold (Android page titles) · titleMedium 16/24 SemiBold (empty-state and section headlines) · body 16/24 Regular · bodySmall 14/20 Regular · label 14/20 Medium · caption 12/16 Regular. iOS page titles are the system large title (34 pt bold) collapsing to the inline title.
- Letter spacing is 0 on every role (`_style` in `app_theme.dart`). The Material 3 text theme that `ThemeData` merges in carries Roboto tracking: measured 2026-10-13 on the resolved theme, body large +0.5, body small +0.4, label large +0.1 (`test/theme/font_test.dart` keeps the measurement and asserts zero on every role, both platforms, both brightnesses). Tracking tuned for Roboto loosens IBM Plex Sans.
- Extra roles in the `AppTextStyles` theme extension (`context.appText`), all with tabular figures: `numeric` (body size, times and durations in text), `numericLarge` (headline size), `timer` (56/64 Medium, the session timer), `dateLine` (14/20 Medium secondary, "Monday 12 October" under a page title), `numericSmall` (bodySmall 14/20 with tabular figures: times and counts in list rows), `iosBody` (SF 17/22 regular, the HIG Body: rows of grouped lists and forms on iOS) and `iosCaption` (SF 13/18 regular, secondary color, the HIG Footnote: iOS group headers and footers and stacked field labels; sentence case, never bold, never uppercased). No screen sets a font size or a radius of its own: `test/theme/font_test.dart` scans `lib/core/widgets` and the Phase 2 presentation folders for `fontSize:` numbers and `Radius.circular(`.
- Ranges: times are an unspaced en dash ("18:00–19:00") held on one line (`formatMinuteRange` puts a word joiner on each side of the dash); ranges whose ends contain spaces (dates) join with "to" ("Mon 12 Oct to Sun 18 Oct"). No spaced dashes.
- Body text is never below 16 on Android (17 on iOS); the 13 pt iOS caption is for group headers, footers and field labels only, never for actions or warnings. Captions are for metadata only.
- Headings sit closer to the content they introduce than to the content above (more space above than below).

## 4. Spacing, radii, elevation

- Spacing scale (4-pt): 4, 8, 12, 16, 24, 32, 48, plus `Space.xxs` (2) and `Space.hairline` (1) for rings and block gaps. Page gutter 16 (compact), 24 (medium/expanded). Max readable content width 720.
- Radii: 4 (chips, badges), 8 (inputs, list blocks, session blocks), 10 (`Radii.group`: iOS inset grouped sections), 16 (bottom sheets, dialogs). No uniform bubbly radius.
- Sizes: the Android quick-add sheet is at most 640 dp wide (`Space.sheetMaxWidth`); every iOS tap target and list row is at least 44 pt (`Space.iosMinTarget`), Android 48 dp. The task progress bar is 8 dp (`Space.sm`), no off-scale 6.
- Elevation: surfaces are flat and separated by dividers or surfaceVariant. Elevation (with offset shadow) only for bottom sheets, dialogs and the FAB. The mini session bar is flat: the surface colour with a 0.5 outline-variant hairline above it.

## 5. Icons

Android: Material Icons. iOS: Cupertino icons (`cupertino_icons`, the SF Symbols look) for navigation and controls. Destinations: Today = sun, Plan = calendar (Android) / week columns (iOS), Tasks = checklist, Insights = bar chart. Icons always accompany text for status; standalone icon buttons carry a tooltip (Android) or a semantics label (iOS). No emoji.

## 6. Motion

- The app defines no animations or durations of its own: transitions, sheets, dialogs, ink and progress are the platform's.
- Motion only clarifies change. Anything added later must respect reduced motion (`MediaQuery.disableAnimationsOf(context)`).
- Reduced motion. Android "Remove animations" is `disableAnimations`, which Flutter's animation controllers follow. iOS "Reduce Motion" reaches no controller: page pushes are made instant in `lib/app/theme/app_theme.dart` (`test/features/a11y/reduced_motion_test.dart`). Cupertino sheets, dialogs and the segmented control still animate on iOS.

## 7. Components

| Component | Purpose | Notes |
|---|---|---|
| AdaptiveShell | top-level navigation | iOS: system tab bar at every size. Android: NavigationBar (compact), NavigationRail with labels (medium), permanent NavigationDrawer (expanded, widens with text size). Mini session bar slot. `lib/core/widgets/adaptive_shell.dart` |
| PageScaffold | frame of a top-level page | iOS: large title collapsing on scroll, Settings at the trailing edge. On iOS the bar has no line at rest; the hairline appears once content scrolls under it. Android: pinned top app bar with a Settings action. Optional date line. Always scrolls; body capped at 720 and aligned to the start edge. |
| DetailScaffold | frame of a pushed screen (Settings, details) | iOS: system navigation bar with centered title and back chevron. Android: Material top app bar; without a Back button its title starts at the content margin (the page gutter). |
| SettingsSection | settings-shaped lists | iOS: `GroupedSection` of `GroupedRow`s. Android: list tiles on the page gutter. |
| GroupedSection / GroupedRow | the iOS inset grouped list, for Settings and every form on iOS | `lib/core/widgets/grouped_list.dart`. Not `CupertinoListSection`: its header is 20 pt bold and its footer 17 pt, its tiles truncate titles to one line and its margins ignore the gutter. A section is a rounded (`Radii.group`) group on the page background with hairline dividers, a 13 pt regular header (a heading for screen readers) and footer. A row is at least 44 pt tall, its title wraps (never an ellipsis), its value sits at the trailing side up to 60% of the row (under the title where beside it a word of either would be split), a leading icon and then the chevron are left out where a word does not fit with them (both decorative; the row stays a button, and Android settings rows drop their icon the same way), a chevron marks a row that opens something, a tinted title marks an action. |
| NextActionBlock | Today's single visual anchor | One filled button at most, then text buttons on one line at 390 dp and text 1.0: a running session has Complete and "Open timer"; a paused one has Complete and "More" ("Open timer", then Skip), and so does a running one in the two-column layout of a medium window. Top of Today on the gutter; headlineSmall headline, one supporting line (optionally a second `detail` line, so a date never wraps mid-way), buttons are `AppButton`s. The supporting line may be a widget (the ticking elapsed line, in tabular numerals). `lib/features/dashboard/presentation/widgets/next_action_block.dart` |
| AppButton | every button of a page | `lib/core/widgets/app_button.dart`: filled (the one primary), secondary, text. Android: `FilledButton` / `OutlinedButton` / `TextButton`. iOS: `CupertinoButton.filled`, a button on the accent container, a plain `CupertinoButton`; all in the system font, at least 44 x 44 pt. A text button has no side padding, so its words start on the margin of the text above (`flush: false` for one at the trailing end of a row). `destructive` uses the danger color and takes an icon. Bar, dialog and sheet actions keep their platform widgets. Exempt: a snackbar's action ("Undo", "Schedule") is the Material `SnackBarAction` on iOS too, because the snackbar is one shared Material component on both platforms; it keeps a 44 pt target and 4.5:1 contrast in light and dark. |
| SessionListTile | session in a list: time range, task, subject swatch beside its name (`SubjectLine`: Today, the Plan agenda, the proposal review), status label in bodySmall | semantics label includes all of it |
| SessionBlock | session in the planner grid | Outlined 1.5 dp in the subject colour (no side stripe) with a faint wash of it while planned; Active, Paused, Missed, Completed and Skipped keep their status fill. Status icon, pin when pinned, start and end time (in the title's size, tabular figures, scaled down only in a lane too narrow for it); the title (up to two lines before anything else is added), then the subject name. A block without room drops, in order: the subject, title lines past the first, and (narrow and pinned) the time. The spoken label always says everything, so colour is never the only signal. |
| DeadlineItem | task, subject, "Due Fri, end of day", status | |
| TaskListTile | complete/reopen toggle, title, subject, deadline, "Completed" / "Overdue since" text, progress, More actions | `lib/features/tasks/presentation/widgets/task_tile.dart`; progress is `TaskProgressView` (`widgets/task_progress_view.dart`): a bar and "1 h 45 m of 2 h" once time is tracked (no "tracked", no percentage; a screen reader says "Studied 1 h 45 m of 2 h estimated"), "2 of 5 done" for milestones. The text of a row is `TaskSummary`, shared with Today's "Next deadlines" (whose rows open the task and end in a chevron, as on Insights); open beside the list it is wrapped in `SelectableRow` (4 dp primary bar at the start, `surfaceContainerHighest` fill, "selected" in semantics) |
| QuickAddSheet | E1 quick add | Android modal bottom sheet (content height, at most 640 dp wide, "More options" at the start edge under Type; pinned actions Cancel / Done, Save and add another, Save, on one row from 360 dp at normal text; the date and the time share one row); iOS Cupertino sheet with Cancel / Done and Save in the bar and grouped rows. Today / Tomorrow chips above the deadline, a Type picker that says what it plans ("Plans 2 h. Change in Settings."). Drag-to-dismiss works while the form holds no edits and is refused once there are (the route follows `QuickAddSession.dragEnabled`; a drag would skip the unsaved-changes prompt). `lib/features/tasks/presentation/quick_add_sheet.dart` |
| Task form fields | title, deadline date + "End of day" switch (a time row while it is off), subject, type, estimate, priority segmented control, "More details" (grade weight, description), milestone checklist, weekly repeat with live preview | `task_form_screen.dart`, `widgets/deadline_fields.dart`, `widgets/milestone_editor.dart`; one order on both platforms; iOS inset grouped sections with label-left, value-right rows, Android Material fields; milestones reorder with Move up / Move down buttons |
| UnsavedChangesGuard | "Discard changes?" on every form | `lib/core/widgets/unsaved_changes_guard.dart`: `PopScope` plus, on iOS while edits exist, a left-edge swipe detector (Flutter disables the native swipe for a page that vetoes leaving) |
| Planning defaults rows | settings numbers and week start | Rows named by what they set ("Assignment", "Changes by at least") under headers that carry the unit ("Estimates by type (minutes)") and a footer that states the rule; the value shows its unit after it ("120 min", "25 %"). iOS: borderless trailing number field inside a row of at least 44 pt (the whole row focuses it, the label moves above the value at large text sizes). Android: outlined fields with a `scheme.outline` border (3:1) and a unit suffix. `lib/features/settings/presentation/planning_defaults_screen.dart` |
| Onboarding steps | first-run flow (UX_FLOWS §2) | `lib/features/onboarding/presentation/`: `OnboardingPage` (a `DetailScaffold` around a `FormPage`), `OnboardingIntro` (headline + one sentence), `CheckRow` (a preset: Material checkbox tile, or a grouped row with a check mark on iOS, read as "label, days, checked"), segmented controls (`AdaptiveSegmentedControl`), `OnboardingActions` (at most `Space.timerMaxWidth` wide, start-aligned; one filled button, 44 pt / 48 dp, an optional text button, the step ("Step 2 of 4", `OnboardingStep`, under the introduction) and, above the buttons, the failure message with its code), `EditStudyTimesLink` on Today. Loose content takes the gutter on iOS and the form page's padding on Android, so headline, groups and buttons share their edges. No animation of its own (the route transition only). Goldens: `test/goldens/onboarding_*.png`. |
| StudyTimesEditor | weekly study times and one-off busy times | `lib/features/availability/presentation/study_times_screen.dart`: seven day rows (name as a heading, a pill per time range, "Add"), "Copy to weekdays" and the busy-time list, in `FormSection`s, so iOS gets inset grouped sections and Android spaced blocks. A pill is a tinted `CupertinoButton` on iOS and an `ActionChip` on Android, each at least 44 pt / 48 dp, start-aligned in a `Wrap`, announced "Monday, 18:00 to 21:00, edit". Add and edit are pushed forms (`study_time_form_screen.dart`, `busy_time_form_screen.dart`) built from `PickerField` rows. The body owns no navigation bar so onboarding can reuse it |
| SubjectRow | swatch, name, course code, open count, next deadline, More actions | `lib/features/subjects/presentation/widgets/subject_tile.dart`; open beside the list it is wrapped in `SelectableRow` (4 dp primary bar at the start, `surfaceContainerHighest` fill, "selected" in semantics) |
| Adaptive dialogs, sheets, segmented control, form fields, pickers | confirm / notice dialogs, action sheet (iOS) or bottom sheet (Android, above the shell), single-choice picker, Tasks \| Subjects segment, labelled text field, picker field, date picker, Undo snackbar (below) | `lib/core/widgets/adaptive_dialogs.dart`, `adaptive_segmented.dart`, `form_widgets.dart`, `adaptive_pickers.dart`, `undo_snackbar.dart`; destructive confirm buttons use the danger color |
| Weekly review card | Today's one secondary card, on the first day of the week (UX_FLOWS §3, §8) | `lib/features/insights/presentation/widgets/weekly_review_card.dart`: outlined surface block, heading, one sentence, "Open review" (secondary) and "Dismiss" (text), never a filled button. After Dismiss a line takes its place, with focus and an announcement |
| Weekly review page | last 7 days, coming up, overdue, "Plan this week" | `lib/features/insights/presentation/weekly_review_screen.dart`: a `DetailScaffold` with Insights' sections and task rows, built lazily (`SliverInsightSection`); "A quiet week" empty state; one filled button under the dates it plans, pinned to the bottom (not when the window is under 320 dp tall per 1.0 of text scale); two columns on expanded windows |
| WarningRow / WarningBadge | the warning taxonomy (§8) | one component everywhere |
| AttentionBanner | single banner slot on Today/Plan (`core/widgets/attention_banner.dart`: attention container (info container for `info`, the backup reminder), icon, title, message, optional secondary action and an optional quieter text action; announced once when it appears: a live region on Android, one announcement on iOS, never again on a rebuild. "Once" is app-wide for a banner two pages can show (`BannerSubject`, `bannerAnnouncementsProvider`): a tab change says nothing, and it is said again only after it cleared and came back; also the stale and failed-generation notice inside the proposal review) | non-modal |
| ProposalSummary | "24 sessions over 3 weeks · 2 tasks don't fit · 1 deadline at risk" and a second line with the added / moved / removed counts (a tonal card; `proposal_review_body.dart`). Change markers are an icon plus a word (Added, Moved, Removed), never colour alone; on a first plan the Added marker is left out of every row | |
| MiniSessionBar | active/paused session above the navigation | `lib/features/sessions/presentation/mini_session_bar.dart`. One row: status icon, task over its tabular minutes line (the task is never truncated, except in a window under 480 dp high, or under 240 dp per step of text scale: there it takes one ellipsized line, still spoken in full, with the minutes beside it, or under it where they do not fit whole, and the text scale is capped at 1.6; and where a word would split beside the button: there the button goes under the text and the task takes one ellipsized line), one Pause/Resume text button (`AppButton`, 48 dp / 44 pt); the rest of the row opens the timer. Hidden on Today and the timer. At most 35% of the window height. Rail and drawer layouts make the content area the shell's one Scaffold (the rail sits outside it), so the app's single messenger shows every snackbar there whichever context raised it, above the bar and with the page reflowed |
| SessionTimer | full-screen timer | `session_timer_screen.dart`. `appText.timer` digits (tabular figures) scaled down to fit, never wrapped, with the unit in words under them; Pause/Resume filled across the panel, then Complete (secondary) and Skip (text); content starts on the page margin and nothing moves between running and paused (the state line keeps room for its longest words); panel at most `Space.timerMaxWidth` (560); state line is a live region |
| SessionDetail / EditTime | session facts and actions; edit form | `session_detail_screen.dart`, `session_edit_time_screen.dart`. Facts as labelled rows; actions chosen by `SessionAllows`: one filled, Complete secondary, Skip as a text button, then tappable rows (grouped rows / list tiles) and Remove session apart, in the danger color; the form uses `PickerField`s, native grouping on iOS |
| EmptyState | headline, one sentence, one primary action | top-start on the gutter where content will appear (no centered block, no icon); headline marked as a heading. Copy in UX_FLOWS.md |
| ErrorState | what happened, Retry / Go to Today, error code | top-start on the page gutter like EmptyState, headline marked as a heading; scrolls when the window is shorter than it; neutral icon, not red: calm even when something failed |
| PrimaryActionButton | the one primary action of a screen | |
| InsightSection / TapRow / Disclosure | Insights sections and the rows that open | `lib/features/insights/presentation/widgets/insight_parts.dart`. iOS: `GroupedSection` (`inset: false`), tappable rows highlight over the full row and take the keyboard; Android: a heading with hairline-parted rows, no card. `OverdueRow` is Today's task summary; `CapacityLine` is the warning_amber icon in capacity ink beside neutral words (indigo words read as a link) for work beyond the study time |
| EstimateSuggestionSlot | the calibration question | a bordered surface block with one filled and one text button; single-flight; the answer stays as a live line |

Cards are used only for the Today secondary slot, the proposal summary and the Insights estimate suggestion.

## 8. Warning taxonomy

| Warning type | Level | Icon | Label pattern | Placement | Action |
|---|---|---|---|---|---|
| plannedLater | info | schedule | "Planned later (from Mon 14)" | inline on task | none |
| overdue | attention | error_outline | "Overdue since Tue" | inline + Today slot | Plan it now |
| pinnedConflict | attention | push_pin | "Outside your study times" (or limit / after deadline / busy time) | inline on session | Unpin (Details for a session with studied time) |
| taskAlreadyComplete | attention | task_alt | "Task already complete" | inline on session | Remove session |
| sessionAfterDeadline | attention | event_busy | "After the deadline" | inline on session | Update plan |
| deadlineAtRisk | capacity | warning_amber | "About 2 h short before Fri 14" | proposal summary + inline | See what doesn't fit |
| notEnoughTime | capacity | warning_amber | "Doesn't fit before its deadline" | proposal review | Add study time |
| noAvailability | capacity | warning_amber | "No study times set" | proposal review | Add study time |
| overloadedDay | capacity | view_day | "About 90 min over your daily limit" | planner day header | Review this day |
| termOverload | capacity | warning_amber | "About 6 h of work is beyond your study time before Fri 14" | Today slot + proposal | Add study time · Review estimates · See what doesn't fit |
| planNeedsAttention | attention | update | "Your plan needs attention" | Today/Plan banner | Update plan |
| notificationsOff | attention | notifications off | "Notifications are off" | Settings > Reminders | Open system settings · Allow notifications |
| backupReminder | info | backup | "Back up your semester" | Today slot | Back up now · Later |

Info = neutral information; attention = something the student should look at; capacity = there is more work than time. Color is always paired with the icon and the text label. `test/docs/warning_table_test.dart` compares this table with the warning types in code.

## 9. Forms and buttons

- Visible labels (never placeholder-only): above the field on Android; on iOS a small caption above a stacked row (title, description) or the label at the leading edge of a row whose value sits at the trailing edge (numbers, pickers, switches). Where beside it a word would be split at large text, the value or switch goes under the label instead (`SwitchRow` on both platforms and the Android settings rows; the iOS Today / Tomorrow buttons go one under the other). Errors appear under the field in capacity color with an icon, and entered data is kept.
- iOS forms are built from inset grouped sections (`FormSection`), never outlined boxes. Android forms are Material fields. One order on both: the thing that names the task first, then when it is due, then what it is, then the optional details. An optional extra that is rarely used (a time of day) hides behind a switch ("End of day") instead of an always-visible empty field. Typed text and picked values start the same distance into an Android field (`Space.fieldInset`, 16; `test/features/field_inset_test.dart`).
- Busy button (`AppButton.busy`): disabled, a spinner before its words, announced as "Loading" (live region); keyboard focus returns to it when it ends, unless the student moved on.
- Primary button: filled accent. Secondary: outlined. One filled and at most one secondary per block; Skip is a text button of its own where it is the only extra action (it asks in the Skip sheet, so it cannot happen by one tap); it sits under "More" only when "More" also holds something else (Today's paused block: Open timer, Skip). "Remove session" is a danger-colored text button with a delete icon, unlike "Unpin". Destructive actions: text button in the danger color inside a confirmation (capacity is indigo and never used for destructive actions). A delete that offers Undo still asks first, as tasks and subjects do: study times and busy times confirm with "Delete" in the danger color, then show the Undo snackbar. The in-form "Delete study time" row itself is a plain tinted action (`InlineActionButton` has no danger style); the confirmation carries the danger.
- Touch targets ≥ 48 × 48 dp on Android, ≥ 44 × 44 pt on iOS (the sliding segmented control and text fields are padded up to it).
- Pickers and controls follow the platform (BD6): iOS uses Cupertino date/time pickers, the sliding segmented control (selected segment lighter than its track in light and dark) for priority (task type uses a picker: six labels do not fit a segmented control at 360 dp or large text), switches and action sheets; the Cancel / Done bar above a wheel is a bar like the navigation bar and stops growing at the same text scale (1.235); Android uses Material 3 pickers, segmented buttons, switches and bottom sheets. Primary actions on iOS that live in a navigation bar (Add, Done) use the bar, not a FAB.
- A segmented control (`AdaptiveSegmentedControl`) does not cut a label or break inside a word: labels wrap between words, one whose longest word is wider than its segment is scaled down to fit, and the track takes the height of the tallest (`test/core/widgets/adaptive_segmented_test.dart`: every set of labels in the app, 256 to 390 dp wide, up to text scale 3.2).

## 10. Charts

- Flat bars built from widgets (no chart package: less code, and every value is also text). Three styles that differ in shape as well as hue: studied is solid accent, planned a hollow textSecondary outline (in both charts), not planned yet solid textSecondary. A legend names the ones shown, in bar order. One baseline in divider color; a line under the chart says the most planned or studied in one day. No animation. A value above zero is at least 6 dp, so a small planned bar stays hollow; in a split bar the longer part gives up the room, so the shorter one keeps its 6 dp.
- Where a weekday or date label cannot fit its seventh of the width (narrow window, large text), the chart is replaced by one text row per day.
- Each chart has a one-sentence text summary above it that is also its semantics label ("You studied 6 h 10 m of 8 h planned this week").
- Charts appear only with at least one studied session; otherwise the insight's empty state shows.

## 11. States checklist

Every screen defines: loading (none under ~150 ms for local reads; inline progress for plan generation), empty (copy + action), error (ErrorState with code), success (snackbar with Undo where reversible), partial (unscheduled/conflict sections). Session states are shown with icon + label: Planned, Active, Paused, Completed, Skipped, Missed.

**Built (2026-12-22).** One set of state widgets in `lib/core/widgets/`: `DelayedProgress` (loading), `EmptyState` (headline, one sentence, one action), `ErrorState` (calm icon, what happened, "Error code SEM-...", Retry, and "Go to Today" away from Today) and `AsyncValueView`. Screens do not draw their own.

- **Loading.** Nothing for the first 150 ms, then one spinner in a box that has the same 48 dp size from the first frame (no layout jump), a single live region read as "Loading" once. A database read also retries once by itself after 200 ms (`databaseReadRetry`), so a failure shows after about 200 ms, never a forever spinner. Every screen that reads shows it: Today, Plan, Tasks, Subjects, Planning defaults, Study times, session detail, Edit time, the timer, the task and subject forms.
- **Error.** Every screen whose required read fails shows `ErrorState` with the failure's own words and code (`SEM-APP-001` for anything uncoded, ERRORS.md) and "Retry", which asks the database exactly once more (the page's providers are invalidated; the failed one is read once) and shows the content again when it works; "Go to Today" is offered on every screen but Today and onboarding. A deleted task or subject says "That item no longer exists." (SEM-DATA-002) with no Retry that could not help. A failed write keeps its place: a snackbar or in-sheet message with the code, the typed input kept.
- **Empty.** The table in UX_FLOWS §13, word for word; the headline is a heading; the action is the only filled button of the state.
- **Success.** The snackbars UX_FLOWS lists, with Undo where the change is reversible (10 s, longer for a screen reader or switch access, below).
- **Undo snackbar** (`showUndoSnackBar`, the only way to show one). 10 s; while a screen reader or switch access is on it stays until dismissed or the student navigates (ARCHITECTURE §8). It is a live region read once as "{message}. Undo available." and takes no focus. "Undo" is a labelled button reachable by Tab (Shift+Tab is the short way: it is last in the order) and used with Enter or Space; a keyboard alone gets the same 10 s. It lays itself out for the window and text size of now, also after a rotation: above text scale 1.3 in a portrait window narrower than 600 dp Undo goes under the message, and a long message scrolls (at most 40% of the window height).
- **Destructive confirmations.** The destructive button is named by its verb and is never the default: iOS marks "Cancel" as the default action and Android gives it the focus, so Enter cancels on both. In an iOS alert Enter uses the default action only while no action or text field has the focus. The long-session question opens by itself and its Save has no Undo, so it has no default action: Enter does nothing until an action or the field has the focus. The iOS action sheet (a subject with tasks) has no default key: Enter does nothing there. Escape, Back and a tap outside are Cancel on both platforms, iOS alerts included.
- **Where the docs are silent, and what was chosen.** (1) Before the first-run answer (milliseconds) the app shows an empty page in its own background: no launch screen is defined until Phase 9's launch assets. (2) A stream that fails after it delivered data keeps showing the last data; corruption found at run time goes to the recovery screen (SEM-DB-004). (3) Optional reads (the subject picker in the task form, planning defaults in quick add and the Plan, the daily limit on the day strip, the lists behind the proposal review) fall back to "No subject", the standard defaults or an empty list instead of replacing the page, because the required reads of the same page already show the error. (4) Settings itself, the study-time and busy-time forms and the proposal review read nothing at open, so they have no loading or error state of their own (their writes show the code). (5) Insights: the figures share one loading and error state with Retry; the capacity line and the estimate suggestion load and fail on their own without blanking the page.
- Tests: `test/features/states/` (copy, error with Retry and recovery, loading), `test/journey/core_journey_test.dart` (restart journey).

## 12. Accessibility

- Contrast as measured above, enforced by test.
- Text scale tested at 1.0, 1.5, 2.0; planner switches to agenda at ≥ 1.3.
- Semantics labels on session blocks, chips, icon buttons and charts.
- Screen readers hear durations in words everywhere ("45 minutes", never "45 m"): `spokenDurations` (`lib/core/time/civil_format.dart`), applied to the app's own words only, never to a title or subject name someone typed (`test/features/a11y/spoken_durations_test.dart`).
- Logical focus order, and keyboard focus that can be seen. Controls are built on `FocusableActionDetector` or `InkWell` with nothing opaque between the ink and its `Material`; where Flutter's widget draws nothing (iOS rows, tab items, segments, alert actions) they wear the 2 dp accent ring of `lib/core/widgets/keyboard_focus.dart`. Every iOS alert is an `AdaptiveAlert` (`adaptive_dialogs.dart`): Tab reaches each action, Enter and Space use it, Escape cancels. A control that takes focus off screen is scrolled into view (`lib/app/app.dart`): Flutter's Tab traversal scrolls one way only. A text field shows its cursor, not a ring. Checked by real Tab presses in `test/features/a11y/keyboard_focus_test.dart` (each main screen, form, sheet, onboarding step, one confirm dialog) and `keyboard_dialog_test.dart`.
- Not covered: the iOS date and time wheels take no keyboard focus (Flutter's `CupertinoDatePicker` has none; Cancel and Done do, so the value shown cannot be changed by keyboard). Android's pickers, popup menus and snackbar actions are the platform's own and are not walked by a test.
- The selected row's progress track takes the surface color, so it does not vanish into the row fill. An over-limit day breaks its load bar in three, so it does not rest on color.
- The iOS tab bar labels grow to 1.6 times and no further (the bar has a fixed height).
- The guidelines of the Phase 6 Verify step run on Today, every Plan layout, Tasks (with two panes) and the proposal review, light and dark, both platforms (`test/features/a11y/guidelines_test.dart`).
- Status never color-only. Timer announces state changes, not every second (a live region on the state line; the digits are excluded from semantics; tested in `session_timer_test.dart`). Tap target, label and contrast guidelines run on the timer, the mini bar and session detail on both platforms (`session_timer_test.dart`, `mini_session_bar_test.dart`, `session_detail_test.dart`).
- Flutter `meetsGuideline` tests (`androidTapTargetGuideline` on Android, `iOSTapTargetGuideline` on iOS, `labeledTapTargetGuideline`, `textContrastGuideline`) on Today, the Tasks and Subjects lists, quick add, the new and edit task forms, the subject form, Settings and Planning defaults, both platforms (`test/features/design_gate_test.dart`); The Plan page (no plan, generating, upcoming sessions with "Update plan", with the banner) and Today with the banner have the same guideline tests in light and dark, plus a no-overflow and no-cut-off check at text scale 2.0 at 360×800 and 852×393 (`test/features/planner/plan_page_a11y_test.dart`). The proposal review (a rich proposal with added, moved and removed rows, warnings and a long title, in light and dark: `test/features/planner/proposal_review_layout_test.dart`) were added with the planning UI; that file also checks widths 360, 700, 1024 and 852×393, text scale 2.0, the semantics of the week headers and "Why here?" (button, expanded or collapsed), and the compact to expanded resize. Goldens of the review at compact and expanded, light and dark, are in `test/goldens/proposal_review_*.png`. The same file checks that no label is cut off at text scale 2.0 at 360×800 and 852×393. The Plan layouts (day strip, 3-day and 7-day grids, agenda at text 1.3 and 2.0, with a missed session, a session across midnight, a "Study now" overlap and a 15 minute session) have the tap target, label and contrast guidelines in light and dark on both platforms (`test/features/planner/plan_layouts_a11y_test.dart`) and goldens in `test/goldens/plan_layout_*.png`. The study-times editor and its two forms (empty, a full week with long notes, a refusal showing) have the guideline tests in light and dark, both platforms, at 360, 700, 1024 and 852×393, text scale 1.0 and 2.0, plus group edges and chip alignment (`test/features/availability/study_times_layout_test.dart`); goldens in `test/goldens/study_times_*.png`. Those goldens showed pills centred on a full line (a bare `Center` inside a `Wrap` fills the line): use `widthFactor: 1`. The guideline tests found: the iOS segmented control (36 pt), iOS text fields (30 pt), the implied iOS back button (unlabeled outer node, replaced by one "Back" button) and the milestone checkbox (unnamed node).

## 13. Platform mapping (BD6)

One shared token set feeds both platforms; structure and controls follow each platform's conventions.

| Need | iOS | Android |
|---|---|---|
| Top-level navigation | Tab bar (all sizes) | NavigationBar → rail → permanent drawer |
| Page title | Large title, collapses on scroll | Pinned small top app bar |
| Pushed screen | Navigation bar, back chevron, edge-swipe back | Top app bar, system Back / predictive back |
| Settings lists | Inset grouped list (13 pt headers), chevrons | List tiles |
| Forms | Inset grouped sections, label-left value-right rows | Material fields, label above |
| Quick add | "+" in the navigation bar of Today, Plan and Tasks; a Cupertino sheet with grouped rows | FAB on Today and Plan (compact; Tasks has its own add FAB there; from 600 dp only its "Add subject" FAB stays), rail or drawer button on every tab; a bottom sheet at most 640 dp wide, date and time on one row |
| Confirmation snackbars (`AppScaffoldMessenger` knows when one shows; `SnackBarReflow` in the shell measures the bar and ends the page area where the bar begins, so Accept and a form's last button are never under it: the page scrolls instead. Guarantee: the visible part of the page ends above the bar's real top edge at any text size, width and platform; when the screen is so small that the space left above the bar and the navigation is shorter than a control, the control is cut off by the page edge and scrolls into view when the bar is gone or swiped away, never covered. A route pushed above the shell has its own Scaffold, which shows the bar itself) | default margin (no FAB) | default margin, Undo included: the bar takes the full width and never lies over a FAB (the shell's "Quick add" is below the bar, a page's FAB moves up with the page area, also when one bar replaces another). Two exceptions, one frame each, because the page area is measured after the bar is laid out: with a screen reader or switch access on (`accessibleNavigation`) a bar arrives without an animation and its first frame can lie over a page's FAB, and so can the first frame after a window resize while a bar shows |
| Pickers, segments, switches | Cupertino controls | Material 3 controls |
| Control font | SF (system) | IBM Plex Sans |
| Content font | IBM Plex Sans | IBM Plex Sans |
| Page gutter | 16 at every size (matches the bar inset) | 16 compact, 24 medium and expanded |

