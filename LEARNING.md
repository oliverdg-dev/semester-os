# Learning log

Lessons from earlier work on SemesterOS. Agents read this before starting and add to it after a run (newest last under each heading). Lessons, not a diary: each bullet should save the next run time or prevent a mistake.

## Toolchain

- 2026-10-12: Flutter is not on the default PATH. Prefix commands with `PATH="$HOME/development/flutter/bin:$PATH"`.
- 2026-10-12: `build_runner` ignores `--delete-conflicting-outputs` now. Use `dart run build_runner build`.
- 2026-10-12: iOS simulator builds need the iOS platform that matches Xcode (26.5 for Xcode 26.6). `tool/bootstrap.sh` reports it when missing.
- 2026-10-12: The Pixel Fold emulator has two displays. `adb exec-out screencap` needs `-d <display id>` from `adb shell dumpsys SurfaceFlinger --display-id`.

- 2026-10-13: `bmgr backupnow` answers "Backup is not allowed" for a force-stopped app; launch it first. With the local transport, `adb install` auto-restores backed-up files.
- 2026-10-13: In the agent worktree, the shell guard refuses compound git, adb or inline-heredoc commands. Run plain single commands, or put multi-step logic in a script under the scratchpad.

## Database

- 2026-10-12: Drift only records CHECK constraints in the schema snapshot when they are literal strings. `test/core/database/schema_test.dart` checks the literals against `AppLimits`; update both together.
- 2026-10-12: The schema snapshot test must open a fresh `AppDatabase.memory()`. Opening the verifier's own snapshot connection compares the snapshot with itself and always passes. Prove a schema test can fail with a planted change before trusting it.

- 2026-10-13: Widget tests start from fresh in-memory databases, so a bug that only hits a file written by an earlier build never shows. When a build changes what it writes, add a fixture of the old file shape (raw sqlite3, as `test/core/database/tableless_v1_test.dart` does) and open it through the real path.
- 2026-10-13: `db.customStatement(...)` does not notify Drift streams. A widget test that changes the database behind a live screen must use `customUpdate(sql, updates: {db.table})` or the screen never refreshes.
- 2026-10-13: Drift runs no `onCreate` for a file already stamped with the current `user_version`. If an earlier build ever stamped the version without creating the tables (the Phase 1 build did), every query fails. When a schema version is "reserved" before its tables exist, treat a file with no user tables as fresh (`AppDatabase.beforeOpen`), and send a partly-built file to recovery instead of creating over it. Test with a raw-sqlite3 fixture of the old shape, not only `AppDatabase.memory()`.
- 2026-10-13: A fixture that opens a `createHealthyDb` file (table `t` only) through Drift now needs `schemaTables: true`, or the partial-schema check sends it to recovery.

- 2026-10-13: Prove "this ran on another isolate" with a probe, not timing. `test/support/isolate_probe_zone.dart` is a zone whose `offsetAt` answers UTC+8 on the isolate that built it and UTC+9 elsewhere; the planner builds the engine converter from `zone.offsetAt`, so the first proposed start (10:00Z vs 09:00Z) says where `plan()` ran. A synchronous runner fails that test; a timer-tick test cannot tell.
- 2026-10-13: `dart format <dir>` also rewrites files other agents are editing in the same worktree. Format only your own paths (`dart format lib/features/planner ...`), never `lib` or `test` as a whole when another agent is working.
- 2026-10-13: `container.read(streamProvider.future)` on a Drift-backed `StreamProvider` can hang in a plain `test`; `container.listen(..., fireImmediately: true)` plus `await pumpEventQueue()` works.
- 2026-10-13: Simulate a failure inside a repository transaction by subclassing the repository and overriding the per-row insert (`StudySessionRepository.insertInTransaction`), or with a real foreign-key violation (a proposal for a task id that does not exist). Compare a dump of every table before and after, `data_version` included: equal dumps prove the rollback.

- 2026-10-14: `one_live_session` counts paused sessions, so "pause and switch" must free the slot: the old session is parked (back to planned, pinned, keeping its studied time).
- 2026-10-14: A repository method that validates synchronously must be `async`, or `throwsA` sees a sync throw instead of a Future error.
- 2026-10-14: Drift on a real file (`AppDatabase.file`) answers from a background isolate; tests need a polling wait, not `pumpEventQueue`.
- 2026-12-23: With the app mounted, two separate writes inside one `tester.runAsync` can deadlock: the screen's Drift re-query starts in the fake zone between them and holds the lock. Wrap them in one `db.transaction`.
- 2026-12-23: `ref.invalidate` on a Drift-backed `StreamProvider` does not re-read the database (Drift replays its cached stream). A change made without `updates:` stays invisible.
- 2026-12-23: `goBranch(initialLocation: true)` removes a tab's pages without popping them, so `PopScope` never runs and an edited form was lost. Anything that removes routes declaratively (`goNamed` to a tab root too) must ask first: jump with `goToTabRoot`, never `context.goNamed`.
- 2026-12-23: A provider that reads the clock is only right until the next session ends. Give its screen a wake-up (`FiguresClock`), and catch up when a hidden tab shows again: its timer was stopped. Capacity also changes with no session at all, so `FiguresClock` caps its wait at 15 minutes.
- 2026-12-23: Side-by-side sections interleave in screen reader and Tab order. A `Semantics(container, explicitChildNodes)` and a `FocusTraversalGroup` per section are enough; sort keys and an ordered policy added nothing.
- 2026-12-23: A test of "text does not break here" must use real fonts and check `getBoxesForSelection` lines; exact-copy finders need the no-break spaces (`nb()` in `test/support/insights_ui.dart`).
- 2026-12-23: `addTearDown(controller.close)` on a `StreamController` nobody listens to never completes and hangs the test. And a provider with `databaseReadRetry` retries by itself: `pumpAndSettle` can recover an error state before the test taps Retry.

## UI and design

- 2026-10-12: Platform is decided by `Theme.of(context).platform` (`isCupertinoPlatform`). Test UI with `TargetPlatformVariant.only(TargetPlatform.iOS)` and `.android`; the default test platform is Android.
- 2026-10-12: Goldens need real fonts: `setUpAll(loadAppFonts)` from `test/support/load_fonts.dart`. iOS goldens are not useful because the SF font cannot load in tests; verify iOS on the simulator.
- 2026-10-12: Text-scale tests must include landscape heights (852×393, 667×375); `setWindowSize` takes a height. Width-only checks missed real overflows.
- 2026-10-12: Subject swatches must stay apart from the accent and capacity colors (RGB distance > 50) and from each other (> 40); the contrast test enforces it.

- 2026-10-13: go_router 18 builds a page with no transition and no back gesture when the app's `MaterialApp` is not the `material_ui` one (it is not: `package:flutter/material.dart`). Every pushed route needs `pageBuilder` returning a `MaterialPage` (see `_page` in `lib/app/router.dart`); otherwise iOS has no edge swipe. Check `route.runtimeType` in a test.
- 2026-10-13: A `Stack` with only `Positioned.fill` children fills its parent, which made a bottom sheet full-screen. Wrap sheet content so the first child is not positioned. `SingleChildScrollView` shrinks to its content; `ListView(shrinkWrap)` builds lazily and hides fields from `find`.
- 2026-10-13: `PopScope(canPop: false)` disables the iOS native edge swipe, and a sheet's drag-to-dismiss calls `Navigator.pop` and skips `PopScope`. For "Discard changes?" add your own edge-swipe detector and set `enableDrag: false` on sheets.
- 2026-10-13: A snackbar from the root `ScaffoldMessenger` covers a page's FAB and blocks taps on it. Give confirmation snackbars the `fabClearMargin` on Android.
- 2026-10-13: A widget test cannot drive the Material calendar or Cupertino wheel to an arbitrary date. Forms read the picker from `civilDatePickerProvider`; tests script dates with `test/support/scripted_dates.dart`.
- 2026-10-13: A failing widget test can leave the runner hanging for ~3 minutes in teardown. Run single files with `timeout 175` and grep the `[E]` lines instead of waiting.

## Process

- 2026-10-13: A mutation that breaks a dialog can make a widget test wait forever. Wrap mutation runs in `timeout 180`, target single test files, and treat a hang as "caught".

- 2026-10-12: Bulk `sed` across `docs/` also rewrites dated review records in `docs/reviews/`. Exclude that folder; those files are history.
- 2026-10-12: Another Claude session may be working in this repo. Check `git status` and file timestamps before editing shared docs, and coordinate through SendMessage.
- 2026-10-12: The impeccable `detect` command only understands web CSS and HTML. On Flutter code it returns a meaningless clean result; check Flutter by hand and on devices.
- 2026-10-13: graphify's Dart extractor records files, classes and inheritance, not calls or widget usage. Use it as a map (`graphify-out/graph.html`, `graphify explain`), not to trace call paths. Rebuild with `graphify update . --no-cluster && graphify cluster-only . --no-label` (no LLM).

## Design gate (2026-10-14)

- `CupertinoListSection.insetGrouped` forces a 20 pt bold header, a 17 pt footer and fixed 20 pt margins, and `CupertinoListTile` titles are `maxLines: 1`. Use `GroupedSection` / `GroupedRow` (`lib/core/widgets/grouped_list.dart`) for iOS grouped content.
- The Material 3 text theme merged into `ThemeData` adds tracking (+0.5 body large, +0.4 body small, +0.1 label large) that `buildTheme` does not show: read styles from `Theme.of(context)` inside a widget to measure, and set `letterSpacing: 0` explicitly.
- `meetsGuideline(iOSTapTargetGuideline / labeledTapTargetGuideline)` found real defects at once: the 36 pt sliding segmented control, 30 pt Cupertino text fields, Flutter's implied back button (unlabeled outer node), a checkbox whose label sat on a sibling node. A `Semantics(label)` parent does not merge into a text field's node unless `container: true`; `GestureDetector(excludeFromSemantics: true)` stops a row's tap handler adding an unlabeled node.
- Test text in the test font is far wider than IBM Plex Sans: a "does it wrap" assertion needs `setUpAll(loadAppFonts)` (own file).
- A task id of `new` collides with the `task/new` route; test fixtures must not use route words as ids.
- `showCupertinoSheet` and `showModalBottomSheet` fix `enableDrag` when they open. To change it while the sheet is open, subclass the route (`CupertinoSheetRoute` / `ModalBottomSheetRoute`), override `enableDrag` and call `changedInternalState()` / `changedExternalState()` on change; the Cupertino sheet only drags if its transition rebuilds. Tests need one extra `pump()` after an edit before the drag state follows.
- Another agent's files share `lib/`: `dart format lib` rewrites theirs too. Format only the folders you own.
- 2026-12-21: `FormPage` padded children by runtime type, so widgets that only build a `FormSection` (deadline, milestones) were inset twice. Tests and QA passed; the simulator showed it at once. Never branch layout on a child's type, assert that sibling groups share left and right edges, and look at each changed screen on a device before committing.
- 2026-12-21: `goNamed` to a branch root removes a pushed route, and `PopScope.onPopInvokedWithResult` fires for that removal as if the user went Back. Do not clear state there unless the route is meant to go; navigate to the open route's own name instead.
- 2026-12-21: An async result can arrive after the user left. Give each run an epoch and drop results from an older one.
- 2026-12-21: Tests that seed the database hide dead ends: the plan flow passed every test while a real install had no way to add study times. For each new flow, walk it from an empty install.
- 2026-12-22: A bare `Center` inside a `Wrap` fills the line; use `widthFactor: 1`. Measure the `Text`, not a semantics wrapper, when a test checks alignment.
- 2026-12-22: If a test has to wait for a snackbar before it can tap, the app has the same problem: the root `ScaffoldMessenger` keeps a snackbar across routes and it covers controls at the bottom edge. Fix the screen, not the test.
- 2026-12-22: A widget test that opens `AppDatabase.file` inside the fake-async zone hangs (Drift isolate ports never deliver). Build it in `tester.runAsync`, then poll with real short delays plus pumps, and pump before `db.close()`.
- 2026-12-22: A rule changed in one place ("parked counts as missed" on Today only) made screens contradict each other. Keep one definition per concept in the domain layer and make every screen use it.
- 2026-12-22: A widget test alone does not prove a logic change: revert the logic and check that a domain or service test fails.
- 2026-12-22: A second ScaffoldMessenger inside the shell split snackbars: contexts above it (router builder, quick add) went to the root Scaffold with no bottom bar and no reflow. Keep one messenger and one shell Scaffold per layout, and test snackbars raised from the shell context, not only from pages.
- 2026-12-22: A widget test that fails while a periodic clock or stream is live can hang on DB close. Register a teardown that unmounts the app (`pumpWidget(SizedBox())`) before the DB teardown; teardowns run last-in first.
- 2026-12-22: A childless `DecoratedBox` in a `FractionallySizedBox` with only `widthFactor` is 0 dp tall: all load bars rendered empty while every widget test passed. Assert rendered sizes, not only widget presence, and look at the screen on a device.
- 2026-12-22: A widget test can pass while its tap lands outside the window (Flutter only prints "Warning: A call to tap()"). Treat that warning as a failure when reading test output.
- 2026-12-22: A flag stored as "shown while the data equals the default" comes back when the user restores the default. End such states with an explicit mark written in the same transaction as the change.
- 2026-12-22: `flutter test integration_test -d <simulator>` replaces the installed app (same bundle id) and the app was gone afterwards, with its data. Never run device tests on the simulator that holds the owner's or demo data; use a dedicated device.
- 2026-12-22: A `const` child that reads the clock through a provider does not rebuild when the parent's clock ticks. Pass "now" in as a parameter, and test by stepping the clock past the moment, not by one minute.
- 2026-12-22: `Scrollable.ensureVisible` scrolls every ancestor, so it can push the page header away. Assert that the header is still hit-testable, not only that the target is visible.
- 2026-12-22: A wait loop on `pgrep -f <script>` matches its own command line and never ends. Wait on a PID or run in the foreground.
- 2026-12-22: Two sort keys for one list (sorted by planned start, filtered by the day it began) made "first" hide the right item. Filter first, then take the first.
- 2026-12-22: `test/flutter_test_config.dart` makes a tap that misses its target fail the test. Do not turn it off; scroll the target into view instead.
- 2026-12-22: Walk each flow on a tablet and a foldable, not only a phone: false copy ("this phone") and a wrong clock time passed 3500 tests and two QA rounds.
- 2026-12-22: Protect studied time by what a session holds (`hasBegun`), never by a flag the user can change (pinned). Any query that deletes or replaces sessions must use `planMayReplace`.
- 2026-12-22: When a rule changes, compare the new function with the old one on random inputs and explain every difference. That check separated the intended change from work silently dropping out of plans.
- 2026-12-23: A number beside a list must be computed from the same rule that places the list's rows. A day's load counted live sessions on today while the Plan drew them elsewhere, so a day showed hours with nothing listed.
- 2026-12-23: Check copy like "You can change this later" against the screens that exist; onboarding promised settings that had no row.
- 2026-12-23: Do not store a statement that depends on other rows ("Part 2 of 3"). Clearing it on every path that changes a sibling failed two QA rounds, because a miss writes nothing. Store only facts about the row itself.
- 2026-12-23: When state starts to persist, check every way to clear it. A banner that a restart used to clear became permanent when the review had nothing to accept.
- 2026-12-23: A read-only SQLite open cannot recover a hot `-journal` (error 776). Any code that moves or checks the database must treat `-journal` like `-wal`.
- 2026-12-23: On iOS a grouped row that excludes its own semantics also hid the error under it. Check that every error text is in the semantics tree, not only on screen.
- 2026-12-23: A pinned sliver header breaks Tab order: one reading order over a pinned and a moving part changes as focus scrolls, so controls are skipped. Give each part its own FocusTraversalGroup under an ordered policy, and test with real Tab and Shift+Tab presses, not by requesting focus.
- 2026-12-23: Do not keep "already announced" or "already scrolled" in a widget's State when the widget can be rebuilt or shown on two tabs. It repeats.
- 2026-12-23: In shell scripts, stop when a looked-up path is empty. An empty `simctl get_app_container` result turned a backup into a copy of the Mac's own `/Library/Application Support`.
- 2026-12-23: `CupertinoButton` has no semantics boundary, unlike Material buttons, so inside a container it merges with nearby text into one button. The shared `AppButton` adds one; a bare `CupertinoButton` needs its own.
- 2026-12-23: `Scaffold` removes the body's bottom padding whenever `bottomNavigationBar` is not null, even if that widget builds to nothing. Pages then slide under the Android gesture area. Test shells with a real bottom inset (24 and 48 dp), with the bar shown and hidden.
- 2026-12-23: A test that holds on to a `ScrollableState` keeps reading the old offset after a remount. Look the state up again before every expect.
- 2026-12-23: Keep a device with old, half-finished data (a session left open for a day). It showed a planning bug that 4,500 tests on tidy data missed.
- 2026-12-23: "Time" has two meanings: clock time blocks a slot, studied minutes fill a limit. Name which one a field holds, and never use one for the other.
- 2026-12-23: A plan for part of the horizon leaves things behind. After any Accept, ask what it did not cover before clearing a warning.
- 2026-12-23: The tests' "now" is 07:00 UTC, 15:00 in Manila. Two tests first passed for the wrong reason because their sessions were already past; plant the defect to notice.
- 2026-12-23: Calling the resume hook by hand in a test does not prove the app follows midnight. Test the thing that triggers the work, not only the work.
- 2026-12-23: The iOS `CupertinoTabBar` overflows by 32 px at 3.0 text on 320x640 (seen with no new content on screen), and its 10 pt labels fail `textContrastGuideline` when the SF stand-in font is loaded. Run contrast checks in a file without it.
- 2026-12-24: In a `Wrap`, an optional first button takes over the next button's focus and state unless both have keys.
- 2026-12-24: Moving a section and moving focus into it are two steps. After focus moves, check that the focused control is on screen, on a small window, not only on a 2400 dp test one.
- 2026-12-24: `isLoading` is also true for a recheck that already has a value. Ask `isLoading && !hasValue` for "nothing known yet".
- 2026-12-24: Put a line that arrives late on the side of a button that can move. Holding the whole page for it means a stuck check blocks the page.
- 2026-12-24: Turn numbers into spoken words before a name goes into the sentence, or a subject called "Unit 3 h" is read wrong.
- 2026-12-24: Test a resize as one direct jump (1024 to 390), not only through a middle size, and with a dialog open, the tab hidden and a page on top. The direct jump broke the widget tree while the stepped test passed.
- 2026-12-24: Do not move a GlobalKey subtree between a `LayoutBuilder` and the rest of the tree: one is built during layout. Decide the layout in `build` from a width the shell hands down.
- 2026-12-24: Look for the snackbar and dialog context after an `await`: the widget that opened a sheet can be gone after a rotation. Use the navigator's context.
- 2026-12-24: Do not run the full check and a QA agent at the same time. Load made 11 healthy tests time out.
- 2026-12-24: Agents must stop processes only by the exact pid they started. A filter by name or folder killed four that were not theirs.
- 2026-12-24: Do not delete a guard because its bug cannot be reproduced. The one-frame delay in `master_detail.dart` looked unneeded until the list was scrolled and a page covered it. Search with seeded sequences first.
- 2026-12-24: On iOS, `CupertinoTabBar`, `CupertinoDialogAction` and `CupertinoDatePicker` take no keyboard focus, and the sliding segmented control draws none. Use `KeyboardTarget` and `AdaptiveAlert`.
- 2026-12-24: An opaque fill hides the ink focus highlight. Give the control its own transparent `Material`.
- 2026-12-24: iOS Reduce Motion reaches no `AnimationController`; Android "Remove animations" does.
- 2026-12-24: A `SafeArea` test can pass because `ListTile` guards itself. Check every text on the page, and plant the defect.
- 2026-12-24: Do not put `SliverConstrainedCrossAxis` around a lazy list: it drops `scrollOffsetCorrection` (Flutter 3.47.7). Use `SliverReadingWidth`. A layout assertion can be the late effect of an earlier frame, so check the first frame for blank content too.
- 2026-12-24: Never call `ScaffoldFeatureController.close()` on a snackbar that may still be queued: it asserts, and in release it hides the wrong one. Flutter also reads `persist` and `accessibleNavigation` only once, so `undo_snackbar.dart` keeps its own timer.
- 2026-12-24: Above text scale 1.4 `CupertinoDialogAction` drops its button semantics. Read the accessibility tree on a device at the largest text size; the widget tests had only checked normal text.
- 2026-12-24: `isDefaultAction` is only bold text. Once Enter follows it, check every alert: one that opens by itself must not save on one key.
- 2026-12-24: An agent ran `rm -rf` on the whole scratchpad and deleted simulator backups. Give each agent its own subfolder, and keep backups of user data outside the scratchpad.
- 2026-12-24: A child of a route with `parentNavigatorKey` needs the same key. Without it the child opens in the nested navigator, under its parent: the location changes and nothing shows. `test/app/pushed_pages_test.dart` walks the route tree.
- 2026-12-24: After adding a nested navigator, open every shared page from that tab too. Checks from the other tabs all passed while Settings was broken under Tasks.
- 2026-12-24: `CupertinoSlidingSegmentedControl` measures its segments at infinite width. Test that each paragraph is as tall as its text needs; comparing it with the control's outer box passes while the label is cut.
- 2026-12-24: An `InheritedNotifier` holding a bool says nothing when one snackbar replaces another. Notify on every close.
- 2026-12-25: If a layout change makes an old test fail, find out why before enlarging its window. A taller window hid rows that could not be scrolled clear of the add button.
- 2026-12-25: `CupertinoSliverNavigationBar` hides its border at rest only when it knows the page color. Outside a `CupertinoPageScaffold`, wrap it in `CupertinoPageScaffoldBackgroundColor`.
- 2026-12-25: `ErrorState` adds the page gutter itself. Inside `PageScaffold` pass `gutter: false`.
- 2026-12-25: A raw Escape handler on a sheet runs before Flutter closes a field's cut and paste menu. Close the menu first. A `DismissIntent` does not help on iOS: it stops at the sheet's `Scaffold`.
- 2026-12-25: Run a new golden with `TZ=UTC` too. A page that shows a session time reads the device zone unless the test overrides `zoneConverterProvider`.
- 2026-12-25: A wrapper widget that appears only in one layout rebuilds everything under it and drops keyboard focus. Keep the wrapper always and change its value.
- 2026-12-25: `FittedBox` around text can make it smaller than normal size for people who asked for large text. Test the drawn size, not only that it fits.
- 2026-12-25: `createdAt` of a session means "the plan it came from" (`unresolvedMissed`). A row made by splitting or copying another must keep the original's `createdAt`.
- 2026-12-25: Before writing a validation rule for data the app made, generate states through the app's own repositories and check they all pass. "No overlapping sessions" looked obvious and would have blocked real backups.
- 2026-12-25: "The validator accepts it" is not "the app survives it". Load accepted extremes into the app's reads and actions; bounds that fit the type (int, year 9999) still overflow sums and break date math.
- 2026-12-25: On iOS `getTemporaryDirectory()` is Library/Caches, while plugins write to `NSTemporaryDirectory()`; `Directory.systemTemp` is the latter (checked on a simulator).
- 2026-12-25: After `am force-stop`, the Android system file picker stays on top and `am start` only delivers to it. Press Home or start again, and check which app is in front before trusting a relaunch test.
- 2026-12-25: sqlite3 `createFunction` needs `directOnly: false` to be callable from a trigger (used to fail a chosen statement in tests).
- 2026-12-25: To fix a cosmetic line break, do not measure text with copied platform dialog widths; it goes stale silently. A plain rule on the text scale did it.
- 2026-12-25: A banner chosen by one condition and drawn by another can win the slot and show nothing, hiding the rest. Share one "does it draw" predicate. Test helpers that clear state (`clearAttention`) hid it: test at least one flow without them.
- 2026-12-25: A stream first watched inside the page body arrives a frame late and moves the page. Watch it where the page waits for its data.
- 2026-12-25: A test that dumps the database before pumping the app sees any write the pump helper makes; put that write in the seed step.
- 2026-12-25: iOS turns a semantics node with `toggled` or `checked` (outside a mutually exclusive group) into a switch that reads as disabled unless `enabled: true` is set; buttons read as disabled only with `enabled: false`. Widget tests miss it unless they assert `isEnabled`.
- 2026-12-25: `dumpsys alarm` also lists removed alarms under "Removal history". Count only the "pending alarms" section.
- 2026-12-25: A wait loop that ends without a word looks like success. Print whether the condition was met or the time ran out.
- 2026-12-25: Errors from the database isolate carry a `package:stack_trace` trace (`package:drift/native.dart 434:30  member`), not the VM's `#0` form, and start with about 20 drift frames. Check log output with a file database opened as the app opens it, not only `AppDatabase.memory()`.
- 2026-12-25: A test that lowers the text scale to make a screen fit is hiding a layout bug. Test the real scale first.
- 2026-12-25: Build the Android release APK after any change to the manifest, resources or Gradle files: `lintVitalRelease` and shrinking run only there. A debug build proves nothing about it.
- 2026-12-25: To prove something is absent from a binary, first check that the file exists and that the same search finds a string that must be there. A missing file also counts zero.
- 2026-12-25: Closing a background-isolate database right after the app is taken down can cut off a write still running. Wait for the frame, then for an empty transaction, then close. In-process test databases hide it.
- 2026-12-25: The test font is one em per letter: a label that fits a phone can wrap in a widget test. Give the "one line" case a wide box, or load the real font.
- 2026-12-25: A test that reads a table must fail on a line it cannot read. Skipping "malformed" rows lets a wrong row pass.
- 2026-12-25: A document that says "a test compares this" must name the test; DESIGN_SYSTEM §8 claimed one that did not exist.
- 2026-12-25: `keytool -printcert -jarfile` cannot read an APK's signature and still exits 0. Use `apksigner verify --print-certs`; `keytool` is fine for an app bundle.
- 2026-12-25: iPadOS 26 draws its window controls over the app's top left corner, and Flutter reports no inset for them. Look at every new leading control in a resized iPad window, not only at full screen.
- 2026-12-25: A widget test that changes `view.physicalSize` without `view.display.size` describes an app in a window, not a smaller device. Use `setWindowSize` and `resizeWindow`.
- 2026-12-25: `FittedBox` hides a lack of room: line and overflow checks pass while the label becomes tiny. Assert the drawn size too.
- 2026-12-25: Flutter already shrinks and optimizes Android release builds and picks up `android/app/proguard-rules.pro` by itself. R8 9.1 keeps `Log.e` under `-maximumremovedandroidloglevel` (a class-scoped rule builds without a warning and removes only the lower levels); `-assumenosideeffects` on the exact overload works. Check R8 rules in the dex (`dexdump -d`), and search for a string that must stay.
- 2026-12-25: A floating snackbar must fit above its Scaffold's bars or layout asserts "off screen". A window-only guess was wrong with the keyboard, system insets and large text. Have whoever builds the bars tell the content (`SnackBarBase`), read the keyboard and insets from above the Scaffold (inside it they are zeroed), and sweep window x inset x keyboard x text with the bar already up. A guessed height for another widget's bar is wrong sooner or later: hold the bar to the number, or measure it. A test comparing two runs of the app cannot see a defect both runs share; assert the number too.
- 2026-12-25: A Scaffold keeps a removed FAB laid out while it animates out, and its snackbar rests on it meanwhile. To drop it at once, keep the same widget in the slot and let it build empty.
- 2026-12-29: The property sweep's generator made no running, paused or set-aside sessions, so it held nothing about them. When a rule covers a new session state, add that state to `test/support/generator.dart` and compute it independently in `invariants.dart`.
- 2026-12-29: `elapse()` in `today_ui.dart` pumps one second. A wake timer further off needs `step:` set to the same span, or the test asserts the screen before the timer fired.
- 2026-12-29: Linux draws thin text paler than macOS, so `textContrastGuideline` fails there on correct colors. The app tests run on macOS in CI. Loading real fonts in a widget test does the same to later tests in that file: give such tests their own file.
- 2026-12-29: Text joined so that it cannot wrap (`formatMinuteRange`) splits inside a word when its box is too narrow. Check every narrow container at text 2.0 with a real font when a label changes from spaces to joined text.
- 2026-12-29: Two agents that log to the same file overwrite each other's results. Give each its own log folder.
- 2026-12-29: Text checks at 2.0 miss iOS's largest size (about 3.1). Test bars and rows with a label beside a button there too, and look for words split inside, not only overflow.
- 2026-12-29: The `context` of a `LayoutBuilder` under `withClampedTextScaling` sees the clamped scale. Read window limits (`maxHeightIn`) from the outer context.
- 2026-12-29: Tests of single rows missed split words that one look at the largest text on a small simulator showed at once. For text that must not split, sweep whole screens with real fonts and an explicit allow-list (`big_text_sweep_test.dart`). An 8,000 dp tall window builds every row of a lazy list without scrolling.
- 2026-12-30: GitHub's Mac rasterises a few pixels differently from ours (up to 104 per image), so exact goldens fail there. Only the CI job is tolerant; the exact local run stays the proof.
- 2026-12-30: A failed golden is recorded inside `runAsync` and leaves the app mounted; `db.close` under live Drift streams then never returns and the test hangs for ten minutes. `pumpApp` unmounts first.
- 2026-12-30: A test that swallows an expected error must check its message, not only its type: a missed tap is a `FlutterError` too, and the test stayed green without reaching its page.
- 2026-12-30: Two Flutter builds in one worktree at the same time can fail with "Failed to code sign binary". Run one at a time, or use a scratch copy.
