# SemesterOS

> Know what matters. Know what to do next. Stay in control of your semester.

SemesterOS is an offline study planner for Android and iOS, on phones and tablets. You add your deadlines and the times you can study. It proposes a plan, shows what to work on next, tracks study sessions and tells you early when the work does not fit.

There is no account and no cloud sync. Your data lives on your device. One exception matters: your phone's own Google or iCloud backup may copy the database (see [Privacy and your data](#privacy-and-your-data)).

The app is not released yet. It is version 0.1.0 and is in no app store.

## Features

- **Tasks and subjects.** Quick add, deadlines, type, estimate, priority, grade weight, description, milestones and weekly repeat. Delete can be undone for a short time.
- **Study times.** Weekly windows and one-off busy times.
- **Plans you accept.** The app proposes sessions and you review them. Nothing changes until you press Accept. A session can show why it is there ("Why here?").
- **Today.** The next action, today's sessions, progress and coming deadlines.
- **Sessions.** Start, pause, resume, complete, skip, a timer, "Study now", pin and edit time. A running session survives a restart.
- **Insights and weekly review.** Planned against studied time, work by subject, deadlines by week, estimates against actual time, and a suggested default estimate that you choose to use or not.
- **Reminders.** Optional, 10 minutes before a session. Off until you turn them on.
- **Backup and restore.** A file you save and pick yourself.
- **Platform style.** iOS uses iOS navigation and controls. Android uses Material 3. Light and dark themes.

## Screenshots

From the running app on an iPhone SE simulator (2026-12-29), with sample data.

| Today | Plan | Review a plan | Insights |
|---|---|---|---|
| <img src="docs/screenshots/iphone-today.png" width="200" alt="Today: a paused session with Resume, Complete and More, a backup reminder and today's sessions"> | <img src="docs/screenshots/iphone-plan.png" width="200" alt="Plan: the week as a strip of days and tomorrow's study sessions"> | <img src="docs/screenshots/iphone-review.png" width="200" alt="Review plan: what the new plan changes, what does not fit, Accept and Reject"> | <img src="docs/screenshots/iphone-insights.png" width="200" alt="Insights: a suggested estimate and the last seven days, planned against studied"> |

## Architecture

| Part | Choice |
|---|---|
| App | Flutter 3.47.7, Dart 3.13.5 |
| State | Riverpod 3, without code generation |
| Navigation | go_router |
| Database | Drift over SQLite |
| Scheduling | `packages/semester_scheduler`, a pure Dart package |

```
lib/
  app/        app entry, router, theme
  core/       database, errors, time, limits, shared widgets
  features/   one folder per feature, with up to four layers:
              presentation, application, domain, data
packages/semester_scheduler/   the scheduling engine
test/         unit, widget, database and golden tests
drift_schemas/ saved database schema snapshots
tool/         bootstrap, check, gen, test_integration
docs/         design documents
```

Screens never import the data layer or Drift. The scheduling package never imports Flutter or Drift. Tests check both rules. Details are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Database

- One SQLite file, `semesteros.db`, in the app's private support folder. Drift reads and writes it. The app does not encrypt it.
- Schema version 2. Version 2 added the stored "Why here?" reasons and the reasons behind "Your plan needs attention".
- **Migration.** Before an upgrade, the app copies the database to `semesteros.db.bak`. The upgrade runs in one transaction. If the copy cannot be written, the upgrade does not run.
- **Recovery.** The app checks the file before it opens it. If the file is damaged, too new or cannot be upgraded, a recovery screen appears. It can restore the `.bak` copy, start fresh (the old files are moved aside, not deleted) or try the upgrade again, depending on the problem.
- The `.bak` copy is written only before an upgrade, so it can be months old. It does not replace your own backups.

## Scheduling

The engine takes your open tasks, study times, busy times and existing sessions, and returns proposed sessions and warnings. The same input gives the same output. It scores tasks by how close the deadline is, priority, importance and how much free time is left, then fills your study times day by day within your daily limit. It does not move pinned sessions. When work does not fit, it says how much is left over. The weights are chosen by judgment, not measured.

Full rules: [docs/SCHEDULING_ALGORITHM.md](docs/SCHEDULING_ALGORITHM.md).

## Offline behaviour

Every feature works without a network. Planning runs on the device. Fonts are bundled. The Android release build does not ask for the internet permission. Debug builds do, because the Flutter tools need it.

Reminders are scheduled by the phone. Only the next 50 within 30 days are set, so open the app now and then.

## Privacy and your data

- No account, no ads, no analytics. The app sends no data anywhere.
- There is **no cloud sync**.
- **Your phone's own backup may copy the database.** Android Auto Backup or device transfer can copy it to your Google account or a new phone. An iCloud or computer backup of an iPhone or iPad includes the app's data too. The operating system does this, under your account and your phone's settings. To stop the cloud copies, turn off the phone's backup in system settings.
- A backup file you save goes where you pick. If you pick a cloud drive, that service gets the file. The file is not encrypted.
- With reminders on, notifications can show task names. You can turn names off.
- "Copy diagnostics" holds error codes and code locations, not the text you typed.

## Backup and restore

- **Back up:** Settings > Backup > "Back up now". You get a JSON file with your subjects, tasks, milestones, study times, busy times, sessions and settings. Deleted items are left out. A running session is saved as paused.
- **Restore:** Settings > Backup > "Restore from a backup". The app checks the whole file first. Then it asks before it **replaces** everything on the device. It does not merge.
- The limit is 10 MB.
- Once you have a task, Today reminds you to back up if you never have, or if your last backup is 30 or more days old. "Later" hides it for 30 days.

Format and checks: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#11-backup-format).

## Getting started

### Prerequisites

- Flutter **3.47.7** (Dart 3.13.5). Use [fvm](https://fvm.app) (`fvm use 3.47.7`) or put that SDK's `bin` folder on your PATH.
- Android: the Android SDK and JDK 17 or newer. Release builds also need the SDK licenses accepted (`flutter doctor --android-licenses`).
- iOS (macOS only): Xcode with its matching iOS platform (tested with Xcode 26.6). CocoaPods was not needed; plugins resolve through Swift Package Manager.
- No account, API key or paid service.

### Setup

```bash
git clone <url>
cd semester-os
./tool/bootstrap.sh
```

Bootstrap checks the Flutter version, gets packages, generates the database code and prints what is still missing on your machine.

### Run

```bash
flutter run
```

### Test

```bash
./tool/check.sh
```

This checks the Flutter version, formatting and analysis, and runs the app tests and the scheduler tests. Golden image tests are separate and run on macOS only:

```bash
flutter test --tags golden
```

`tool/gen.sh` regenerates the database code. The device test, `tool/test_integration.sh`, deletes the installed app's data: read [CONTRIBUTING.md](CONTRIBUTING.md) first.

### Android build

```bash
flutter build apk --debug
```

```bash
flutter build apk --release
```

Release builds are signed with the debug key today. Do not publish them. See [docs/RELEASE.md](docs/RELEASE.md).

### iOS build

```bash
flutter build ios --simulator --no-codesign
```

A real device or a store build needs an Apple signing team. The project has none set.

## Known limitations

- Not checked on a physical phone or tablet. Simulators and emulators only.
- Not checked with VoiceOver or TalkBack.
- Saving to or picking from Google Drive or iCloud Drive is not checked.
- Android 12 and older are not tested.
- Some iOS screen sizes are not checked. Resized iPad windows, and two apps side by side in portrait, were checked on one simulator.
- Reminders can be late. On an Android 15 emulator the delivery window was 1 hour. Android drops them for a force-stopped app until you open it.
- A backup file cannot be larger than 10 MB.
- English only.

Open items are tracked in [TODOS.md](TODOS.md) and [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md).

## Roadmap

These are ideas from [TODOS.md](TODOS.md). None has a date.

- A page that lists all notices.
- Import deadlines from a course calendar (.ics) file, or from pasted syllabus text.
- Export the plan as a calendar file.
- Terms, with an archive for finished ones.
- Home-screen widget.
- Read busy times from the device calendar.
- An optional sample semester during setup.
- A web or desktop build.
- An optional on-device model for parsing and explanations.

## Costs

Developing SemesterOS costs nothing: building, running and testing use free tools. There is no server, paid API or subscription.

Publishing is separate and optional. You do not need it to build or run the app yourself.

- Google Play asks for a one-time developer registration fee.
- The Apple Developer Program asks for an annual fee.

Check the current prices with Google and Apple. Without the Apple program, a free personal team can install on your own iPhone for 7 days at a time.

## License

This project has no open-source license: all rights are reserved. You may read the code here, but not reuse it. The bundled IBM Plex Sans font has its own license in `assets/fonts/OFL.txt`.

## Documentation

| Document | What it covers |
|---|---|
| [CONTRIBUTING.md](CONTRIBUTING.md) | how to work on the code |
| [docs/RELEASE.md](docs/RELEASE.md) | versioning, signing, release checklist, store notes |
| [PRODUCT.md](PRODUCT.md) | users, purpose and principles |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | layers, database, time, planning, backup |
| [docs/SCHEDULING_ALGORITHM.md](docs/SCHEDULING_ALGORITHM.md) | how plans are built |
| [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md) | colours, type, components |
| [docs/UX_FLOWS.md](docs/UX_FLOWS.md) | screens, states and wording |
| [docs/RESPONSIVE_DESIGN.md](docs/RESPONSIVE_DESIGN.md) | layouts by window size |
| [docs/ERRORS.md](docs/ERRORS.md) | error codes and messages |
| [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md) | checklists and recorded results |
| [CHANGELOG.md](CHANGELOG.md) | what changed |
