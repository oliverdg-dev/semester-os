# Phase 7 spike: backup files, local reminders, time zones

Date: 2026-10-13. Toolchain: Flutter 3.47.7 / Dart 3.13.5. Scope: the first checklist item of Phase 7 in `IMPLEMENTATION_PLAN.md`.

Nothing in this document was verified on a physical device or on a running emulator or simulator. What was run is listed in section 9; everything else comes from reading package source and vendor docs, and is marked "unverified" where it matters. Section 8 lists what must be tried on devices.

## 1. Decisions

| Need | Choice | Version | License | Publisher | Pub points | Why |
|---|---|---|---|---|---|---|
| Save backup JSON (system save dialog) and pick a backup to import | `flutter_file_dialog` | 3.3.3 (2026-09-18) | BSD-3-Clause | kineapps.com (verified publisher) | 160/160 | Android: truncates the destination before writing (a shorter backup over a longer file cannot leave a stale tail). `saveFile` returns `null` on cancel, a string on success, throws `PlatformException` on failure. One small Flutter-only dependency. No account, no network. |
| Local reminders | `flutter_local_notifications` | 22.3.2 (2026-10-12) | BSD-3-Clause (LICENSE file: "Copyright 2018 Michael Bui") | dexterx.dev | 150/160, Flutter Favorite | The only maintained option that covers Android alarms + boot reschedule and iOS calendar triggers with a tap payload and cold-start details. No account, no network. |
| Time zone for `zonedSchedule` | `timezone` as a direct dependency (already a transitive dependency of the plugin), UTC only | 0.11.2 | BSD-2-Clause | labs.dart.dev | 160/160 | Schedule absolute instants as `TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, ms)`. The app already produces UTC instants from `OffsetZoneConverter`. |
| Local IANA zone name | **not needed**: do not add `flutter_timezone` | (5.1.1, Apache-2.0, wolverinebeach.net, 160/160, for reference) | | | | See section 4. |
| Share-sheet export | forbidden by the plan | | | | | Not used. |

Rejected or kept as fallback:

| Candidate | Verdict | Reason |
|---|---|---|
| `file_picker` 13.1.0 (MIT, victorcarreras.dev, 160/160) | Fallback, not first choice | Android `saveFile` opens the destination with `openOutputStream(uri)` and the default mode, with no truncate. Overwriting an existing, longer file can leave the old tail behind (upstream issue 1885, closed as stale, reported on Android 15). For a backup that means silent corruption found only at import. Also pulls cross_file, web, linux and windows implementations into `pubspec.lock`. Its iOS code is the more modern of the two (see section 2). |
| `file_selector` 1.1.0 (BSD-3-Clause, flutter.dev, 160/160) | Rejected for export | Its own README feature table marks "Choose a save location" unsupported on Android and iOS. It could only do import. |
| `share_plus` and any share sheet | Forbidden | `IMPLEMENTATION_PLAN.md` Phase 7. |

## 2. Backup files: how each candidate behaves

### Android (Storage Access Framework)

Both `flutter_file_dialog` and `file_picker` launch `ACTION_CREATE_DOCUMENT` for save and `ACTION_OPEN_DOCUMENT` for pick. SAF needs no storage permission and no manifest entry; the app only receives a grant for the document the user chose.

| Question | `flutter_file_dialog` 3.3.3 | `file_picker` 13.1.0 (`android_file_picker` 2.0.1) |
|---|---|---|
| Save returns | `Future<String?>`: `null` on cancel, otherwise `destinationFileUri.path`. | `Future<Uri?>`: `null` on cancel, otherwise `Uri.tryParse(renamedUri.path)`. |
| Is the returned value a readable URI? | No. It is the path part only (for example `/document/primary:Download/x.json`, upstream issue 38), so the app cannot reopen it. | No, same path-only value. |
| Distinguish save from cancel | Yes: null vs string, and `PlatformException` for failures (`save_file_failed`, `security_exception`, `activity_not_found`, `already_active`). | Yes: null vs `Uri`, `PlatformException` for failures. |
| Write mode | Copies a temp file into the stream and calls `channel.truncate(0)` first. Weakness (upstream issue 62, open): providers that return a pipe (some cloud or rclone providers) make `truncate` throw, so the save fails loudly with `save_file_failed`. | Default `openOutputStream(uri)`; a null stream is silently treated as success (`?.use`). No truncate. |
| After writing | Deletes its temp file. | May call `DocumentsContract.renameDocument` on the new file to normalise duplicate names. |
| Read back after save | Not possible from the returned value. | Not possible from the returned value. |
| Pick | `pickFile` returns a path inside `cacheDir/file_dialog-<uuid>/` (copy), or a `content://` string with `copyFileToCacheDir: false`. The copy is complete before the call returns. | `pickFile` returns a `PlatformFile` whose copy lives in `cacheDir/file_picker/<ms>/`; `lengthSync()`/`length()` give the size. Also a complete copy first. |
| Build on this repo's template | Built (debug APK) with a KGP warning: the plugin applies the Kotlin Gradle plugin and "future versions of Flutter will fail to build" with such plugins. | Not built on its own; `android_file_picker` is tagged built-in-kotlin on pub.dev. |

### iOS (UIDocumentPickerViewController)

| Question | `flutter_file_dialog` 3.3.3 | `file_picker` 13.1.0 (`file_picker_darwin` 2.2.0) |
|---|---|---|
| Export API | `UIDocumentPickerViewController(url:in: .exportToService)` (deprecated initializer). | `UIDocumentPickerViewController(forExporting:asCopy: true)`. |
| Save returns | `didPickDocumentsAt` returns `urls[0].path`; cancel returns `nil`. Success and cancel are distinguishable. | `urls.first?.path`; cancel returns `nil`. Distinguishable. |
| Swipe-down dismissal of the export sheet | No `presentationControllerDidDismiss` handler. Whether UIKit still calls `documentPickerWasCancelled` on a swipe is unverified. If it does not, the Dart future never completes. | Handles `presentationControllerDidDismiss` and the half-swipe case explicitly (changelog and issues 2021 and 2243). |
| Window lookup | `UIApplication.shared.keyWindow` (deprecated; works for one scene, which this app has). | Scene-aware through the registrar (13.1.0 "support for UIScene"). |
| Reported path usable for read-back | Unverified. It may be a security-scoped URL outside the sandbox; reading it without `startAccessingSecurityScopedResource` can fail. Do not rely on it. | Same. |
| Pick | Import mode copies the file to the temp directory; returns that path. | `asCopy: true`, copied again into `NSTemporaryDirectory()/<uuid>/`. `clearTemporaryFiles()` deletes everything in the temp directory, not just its own files; do not call it. |
| CocoaPods | Not needed: both are Swift Package Manager plugins. A probe app with both plugins plus `flutter_local_notifications` built for the iOS Simulator with CocoaPods not installed (section 9). | Same. |

### Recommendation: `flutter_file_dialog` behind a small interface

Put both calls behind `BackupFileGateway` in `lib/features/backup/` so the package can be swapped for `file_picker` without touching callers. Switch to `file_picker` if (a) a future Flutter release fails the build because of the KGP warning, or (b) the iOS swipe-down check in section 8 hangs.

Success rule for export: a non-null result and no exception. This is a native write that completed; it is not a read-back. On Android the returned value cannot be reopened, so "read-back where possible" cannot be done there (owner decision D1). `lastSuccessfulExportAt` is written only on a non-null result.

### API sketches (signatures compiled with `flutter analyze` in the throwaway probe, never run)

Save JSON bytes with a suggested name:

```dart
const maxBackupBytes = 10 * 1024 * 1024;

Future<SaveOutcome> saveBackup(Uint8List jsonBytes, String suggestedName) async {
  try {
    final String? where = await FlutterFileDialog.saveFile(
      params: SaveFileDialogParams(
        data: jsonBytes,
        fileName: suggestedName, // e.g. semesteros-backup-2026-10-13-1423.json (at least 3 chars)
        mimeTypesFilter: const ['application/json'], // one entry, so Android appends .json correctly
      ),
    );
    return where == null ? const Cancelled() : const Saved();
  } on PlatformException {
    return const SaveFailed(); // SEM-BACKUP-021; never log the exception text
  }
}
```

Use one `application/json` entry. Without it the plugin sets `*/*`, and Android pickers have been reported to append a second extension or a "(1)" suffix (upstream issues 23, 43). Use a timestamped name so overwriting an existing file is the exception.

Pick a file for import, size check before reading into memory:

```dart
Future<PickResult> pickBackup() async {
  final String? path = await FlutterFileDialog.pickFile(
    params: const OpenFileDialogParams(dialogType: OpenFileDialogType.document),
  ); // null means cancel; PlatformException means the pick or copy failed
  if (path == null) return const PickCancelled();
  final file = File(path);
  try {
    if (await file.length() > maxBackupBytes) return const PickTooLarge(); // SEM-BACKUP-001
    return PickedBytes(await file.readAsBytes()); // then parse in Isolate.run (plan: off the UI isolate)
  } finally {
    // Delete the cache copy; its parent folder is unique per pick.
    try { await file.parent.delete(recursive: true); } on FileSystemException {}
  }
}
```

- Do not pass `fileExtensionsFilter`. Android names duplicates `name.json (1)`, which fails an extension check, and some providers label JSON as `text/plain` or `application/octet-stream`. Let the validator decide: not JSON or no `schemaVersion` gives SEM-BACKUP-002, bad JSON gives SEM-BACKUP-003.
- Detect cancel: the return value is `null` for both pick and save. Failures are `PlatformException`; the plugin reports `file_copy_failed`, `activity_not_found` and `already_active` among others.
- Limit: the 10 MB check happens after the OS-level copy into app cache, because both packages copy first. A multi-gigabyte file is copied before the app can refuse it. Accept and record; the copy is deleted in `finally`. A custom method channel would avoid it but is out of scope.

## 3. Local reminders: `flutter_local_notifications` 22.3.2

Minimums from the package pubspec: Dart ^3.10, Flutter >=3.38.1, Android minSdk 24, `compileSdk` 36, iOS 13. This repo: minSdk resolved to 24 and targetSdk 36 in the probe build; the app's iOS deployment target is 15.0.

### Android setup

1. `android/app/build.gradle.kts`: core library desugaring (required by the plugin even if you do not schedule). Do not add `kotlinOptions`; the template already uses AGP 9 built-in Kotlin.

```kotlin
android {
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }
    defaultConfig {
        multiDexEnabled = true
    }
}
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
```

2. `AndroidManifest.xml`. No `SCHEDULE_EXACT_ALARM`, no `USE_EXACT_ALARM`, no `USE_FULL_SCREEN_INTENT`.

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <application ...>
        <receiver android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
        ...
    </application>
</manifest>
```

   The plugin's own manifest already merges in `VIBRATE` and `POST_NOTIFICATIONS`; declaring `POST_NOTIFICATIONS` in the app as well is harmless and explicit. The existing `MainActivity` already has `launchMode="singleTop"`, which the plugin's `onNewIntent` path expects. The merged manifest of a debug build of the probe with these entries showed both receivers and no other new permissions. `INTERNET` in that merged manifest comes from the template's `debug` and `profile` manifests only; no plugin adds it.

3. Notification icon: add a monochrome drawable (for example `res/drawable/ic_stat_session.xml`) and pass its name to `AndroidInitializationSettings`. For release builds add `res/raw/keep.xml` (`<resources xmlns:tools="http://schemas.android.com/tools" tools:keep="@drawable/ic_stat_session" />`) so R8 does not strip it; otherwise notifications can fail silently (plugin README, release section). Needs a design asset (owner decision D4).

4. Auto Backup interaction (Phase 7 "OS backups" item). The plugin stores every pending notification, including title and body text, as JSON in the app's SharedPreferences files `scheduled_notifications.xml` and `notification_plugin_cache.xml` (read from the plugin source). They should be excluded from cloud backup and device transfer so a restore does not resurrect stale alarms or task names on another phone; reminders are re-planned on app open anyway. The 25 MB Auto Backup cap and the exclusion syntax are in the Android docs.

```xml
<!-- res/xml/data_extraction_rules.xml (Android 12+) -->
<data-extraction-rules>
  <cloud-backup>
    <exclude domain="sharedpref" path="scheduled_notifications.xml"/>
    <exclude domain="sharedpref" path="notification_plugin_cache.xml"/>
  </cloud-backup>
  <device-transfer>
    <exclude domain="sharedpref" path="scheduled_notifications.xml"/>
    <exclude domain="sharedpref" path="notification_plugin_cache.xml"/>
  </device-transfer>
</data-extraction-rules>
<!-- res/xml/backup_rules.xml for android:fullBackupContent (Android 11 and lower): same excludes in <full-backup-content> -->
```

   The rules must also include the database; that belongs to the OS-backups item, not this spike.

### Android runtime behavior (from source and docs)

- Permission (Android 13+): call `requestNotificationsPermission()` only after the in-app pre-prompt in UX_FLOWS §12. With `targetSdk` 36 the app controls the prompt; it is not shown at launch. If the answer is `false` or `areNotificationsEnabled()` is `false`, show SEM-NOTIF-001. The system may stop prompting after repeated denials (the Android page does not say how many); `openAppNotificationSettings()` (added in plugin 22.3.0) opens the settings page.
- Inexact scheduling: `AndroidScheduleMode.inexactAllowWhileIdle` goes to `AlarmManagerCompat.setAndAllowWhileIdle`; plain `inexact` goes to `AlarmManager.set`. Neither calls `canScheduleExactAlarms()`, so neither needs an alarm permission (the exact modes throw `ExactAlarmPermissionException` and the plugin drops the entry). Android docs: on Android 12+ `set()`-style alarms fire within an hour of the trigger unless battery saving applies; in Doze, standard alarms wait for a maintenance window, and `setAndAllowWhileIdle` fires at most once per nine minutes per app. A "10 minutes before" reminder can therefore arrive late (owner decision D2).
- Boot receiver: `ScheduledNotificationBootReceiver` reschedules from the plugin's SharedPreferences cache on `BOOT_COMPLETED`, `MY_PACKAGE_REPLACED` and the two QUICKBOOT actions. Android docs: all alarms are cancelled at shutdown, and the boot broadcast works only if the user launched the app at least once; a force-stopped app is not restored until it is opened. The app's "re-plan on open" is therefore the real safety net. Some OEMs (Xiaomi, Huawei and others) restrict background work; the plugin README says this cannot be fixed by the plugin.
- Caps: the plan's 50 pending is a product cap. iOS keeps 64 pending requests (plugin README). Android's AlarmManager allows about 500 alarms per app (`max_alarms_per_uid`, SecurityException "Too many alarms"; the plugin README mentions it for Samsung). 50 is far below both. Use fixed slot ids 0..49 (ids must fit in 32 bits, `validateId`), call `cancelAllPendingNotifications()` and re-add on each re-plan. `pendingNotificationRequests()` supports the cap test.
- Scheduled text is fixed at schedule time and cached on disk. Changing "Show task names in notifications" must cancel and re-schedule everything; notifications already delivered keep their old text.

### iOS setup

No Info.plist keys are needed for local notifications or for the document picker. Do not add `UIBackgroundModes`. Swift Package Manager is enough (probe build, section 9).

`ios/Runner/AppDelegate.swift`, matching this repo's `FlutterImplicitEngineDelegate` template. The delegate must be set in `didFinishLaunchingWithOptions`, before the first tap can be delivered:

```swift
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
```

This compiled in the probe. `SceneDelegate.swift` stays unchanged. The `setPluginRegistrantCallback` lines in the plugin README apply only to notification actions that run in a background isolate; this app uses none, so skip them. The Flutter framework binary contains the `userNotificationCenter:willPresentNotification:` and `didReceiveNotificationResponse:` selectors, so the `as?` cast has the methods to forward to the plugin. Whether the cast succeeds at runtime is a device check (section 8).

Permission timing: initialize with `requestAlertPermission: false`, `requestBadgePermission: false` and `requestSoundPermission: false` so first launch shows no prompt (checklist: "first launch requests no permission"). Call `IOSFlutterLocalNotificationsPlugin.requestPermissions(alert: true, sound: true)` only after the pre-prompt "Allow notifications?". iOS asks once; afterwards the only route is settings (`openAppNotificationSettings()`). The plugin turns iOS 27 `UNErrorDomain` errors into no-ops (22.3.2), so a denied permission does not throw from `zonedSchedule`; check permission state yourself.

By default iOS shows a notification while the app is in the foreground (plugin default presentation options). Decide whether a reminder should show while the app is open (owner decision D5).

### Cold-start routing and payload validation

- Payload = session id (UUID string). A null payload arrives as an empty string.
- The tap callback `onDidReceiveNotificationResponse` is not called for the tap that launched the app (plugin README). Cold start: after `initialize`, call `getNotificationAppLaunchDetails()`. Android derives this from `mainActivity.getIntent()` (action `SELECT_NOTIFICATION`, ignored when launched from recents history); iOS stores the response until the plugin is initialized. Warm start: Android `onNewIntent`, iOS the delegate callback, both reach `onDidReceiveNotificationResponse`.
- On Android the launch intent stays attached to the activity, so consume the launch details once per process (a flag in a provider) or a later call would route again.
- Validate before routing, for both paths: reject unless the payload matches the canonical UUID pattern (the `uuid` package already in `pubspec.yaml` has `Uuid.isValidUUID(fromString: ...)`; also require lower or upper case hex with hyphens only, length 36), then look the id up in the database and require a non-deleted session. Anything else: drop silently, open Today. Never put the payload into a path or a log. If the database is in recovery (AppHost shows the recovery screen), hold the route in a provider and apply it only after the app opens, or drop it.

```dart
Future<void> initReminders() async {
  await plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_session'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ),
    onDidReceiveNotificationResponse: (r) => routeFromPayload(r.payload),
  );
  final launch = await plugin.getNotificationAppLaunchDetails();
  if (launch != null && launch.didNotificationLaunchApp) {
    routeFromPayload(launch.notificationResponse?.payload); // consume once
  }
}

Future<void> scheduleOne(int slot, int sessionStartUtcMs, String sessionId) {
  final fireAt = tz.TZDateTime.fromMillisecondsSinceEpoch(
    tz.UTC, sessionStartUtcMs - const Duration(minutes: 10).inMilliseconds);
  // zonedSchedule throws ArgumentError for a time in the past: filter first.
  return plugin.zonedSchedule(
    id: slot,
    title: 'Study session soon', // generic text when names are off
    body: 'Starts in 10 minutes',
    scheduledDate: fireAt,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails('session_reminders', 'Session reminders'),
      iOS: DarwinNotificationDetails(),
    ),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    payload: sessionId,
  );
}
```

The package's README examples mix positional and named arguments; the signatures above are the 22.3.2 ones (`initialize({required settings, ...})`, `zonedSchedule({required id, scheduledDate, notificationDetails, androidScheduleMode, title, body, payload, ...})`) and compiled.

Wrap the plugin in a `ReminderScheduler` interface: the plugin class is mockable, and the cap test (200 candidates, at most 50 scheduled, at most 30 days ahead) belongs in a pure Dart planner function.

## 4. Time zones: is `flutter_timezone` needed?

No.

What the plugin does with a `TZDateTime`: it sends the location name, the civil date-time string and the ISO string over the channel. Android stores those in its cache and computes the trigger with `ZonedDateTime.of(LocalDateTime.parse(scheduledDateTime), ZoneId.of(timeZoneName))`, both when scheduling and when the boot receiver re-registers. iOS builds a `UNCalendarNotificationTrigger` from components computed in `NSTimeZone(name: timeZoneName)`. So the trigger is always an exact instant for the zone you named.

Options:

| Option | DST behavior | Cost |
|---|---|---|
| A. Instant in UTC: `TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, ms)` (recommended) | The instant is already DST-resolved by the app's `OffsetZoneConverter` (gap moves forward, overlap takes the earlier time, SCHEDULING_ALGORITHM §8). The plugin does no further zone arithmetic. | No new plugin, no tz database load, no `setLocalLocation`. The `timezone` package becomes a direct dependency (it is already resolved transitively). |
| B. `flutter_timezone` + `initializeTimeZones()` + `setLocalLocation` + `TZDateTime(local, y, m, d, h, min)` | The `timezone` package resolves local times with its own gap/overlap rules (probe: America/New_York 2026-11-01 01:30 gives the first occurrence, 2026-03-08 02:30 gives 03:30), which should match the app rules but are a second implementation to keep in sync. | A native plugin, an async call at startup, the tz database loaded into memory, a failure mode when the OS returns a name the database lacks. |
| C. Fixed-offset `Location` built from `DateTime.timeZoneOffset` | Correct only for the instant it was built at; no DST awareness. | Works, but adds a custom `Location` for no gain over A. |

Why A is enough:
- Reminders are one-shot. A zone change while the app is closed is not followed by option B either: both store a fixed zone at schedule time, so both need the app's re-plan on resume (ARCHITECTURE §6 already requires it).
- Never use `tz.local`: without `setLocalLocation` it is UTC, which silently looks right in tests and wrong for civil-time math.
- Probe results (host test, no database initialised): `TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, ms)` round-trips the instant exactly; the location name is `Etc/UTC`, which Java `ZoneId.of` and iOS `NSTimeZone` both know (unverified on a device).

When `flutter_timezone` would become necessary: recurring reminders with `matchDateTimeComponents` (a daily "plan your day" nudge) that should follow wall-clock time across DST, or showing the zone name to the user. Not planned.

## 5. Limitations and risks

| # | Item | Impact | Mitigation |
|---|---|---|---|
| L1 | Android save returns a path-only value. | No read-back; export success means "native write finished without exception". | Owner decision D1; UX_FLOWS §10 wording update. |
| L2 | `flutter_file_dialog` applies the Kotlin Gradle plugin. | Build warning now; a future Flutter may refuse. | Gateway interface; `file_picker` fallback. Re-check on each Flutter upgrade. |
| L3 | `flutter_file_dialog` Android `truncate(0)` fails on pipe-backed providers (issue 62). | Save to such a location fails with `save_file_failed`, shown as SEM-BACKUP-021 "Choose another location". | Loud, safe failure. |
| L4 | iOS export sheet swipe-down is not explicitly handled. | Possible never-completing future. | Device check V4; do not block the whole screen behind a spinner that cannot be left. |
| L5 | Both packages copy the picked file to app cache before the size check. | Huge file costs time and disk before refusal. | Delete in `finally`; record in README limitations. |
| L6 | Inexact alarms can be late (an hour on Android 12+, nine-minute Doze limit); Android may drop alarms for force-stopped apps or aggressive OEMs. | A "10 minutes before" reminder can arrive after the start. | Owner decision D2; copy "Reminders may arrive a little late"; re-plan on open. |
| L7 | iOS foreground presentation, iOS 64-pending limit. | Cosmetic; 50 cap is below 64. | Decision D5. |
| L8 | Plugin disk cache holds notification text on Android. | Task names in SharedPreferences and in Auto Backup unless excluded. | Exclude rules in section 3; toggle "names off" re-plans. |
| L9 | Transitive packages in `pubspec.lock`: `flutter_local_notifications` adds linux, windows and web implementations (`dbus`, `ffi`, `win32`, `xml`, `web`); `timezone` depends on `http` (used only by its own tooling). | None are compiled into the mobile builds or called. The zero-network rule concerns behavior, not lockfile contents. | Mention in README privacy section. |
| L10 | Packages move fast (four of the six packages looked at released within the last six weeks; `file_picker` changed maintainer in 2026 according to its README). | Breaking majors. | Pin with caret; read changelogs on upgrade. |
| L11 | Missing error code for "could not read the chosen file" (pick failure, `file_copy_failed`). | `ERRORS.md` has no row; a test requires one per `Failure` class. | Decision D3. |

## 6. Setup checklist for the implementing task

1. `flutter pub add flutter_file_dialog flutter_local_notifications timezone` (direct `timezone` dependency satisfies `depend_on_referenced_packages`). Update ARCHITECTURE §4 rows with the resolved versions and licenses above.
2. Android: Gradle desugaring, manifest entries, `res/xml/data_extraction_rules.xml` and `backup_rules.xml`, notification icon and `keep.xml`.
3. iOS: AppDelegate snippet. No plist change.
4. `lib/features/backup/` gateway and `lib/features/reminders/` scheduler interfaces; planner as a pure function; payload validator with unit tests (valid UUID, empty string, `../x`, 37 characters, upper case, SQL-looking text, UUID of a deleted session).
5. Add the new error code(s) to `docs/ERRORS.md` before adding the `Failure` class.
6. Run the verification list in section 8 and record results in the Phase 7 summary.

## 7. Questions for the owner

- D1. Android cannot read back a saved backup. Accept "native write completed without error" as the success signal for `lastSuccessfulExportAt`? UX_FLOWS §10 currently says the timestamp does not change when the platform cannot confirm; that sentence would apply only to a null result or an exception.
- D2. Reminders use inexact alarms (the plan forbids exact ones), so they can be late. Options: accept with honest copy; lengthen the lead time (for example 15 minutes); or revisit `USE_EXACT_ALARM`, which Google Play limits to alarm and calendar apps. Recommendation: accept and add the copy in Settings > Reminders.
- D3. Add `SEM-BACKUP-015` ("Couldn't open that file.") for a pick or copy failure on import? Recommendation: yes.
- D4. A monochrome notification icon (Android status bar) needs to be designed; until then a placeholder drawable is used.
- D5. Show reminders while the app is in the foreground on iOS? Recommendation: no, suppress, because the user is already in the app (needs a small delegate change); default is to show.
- D6. Name suggested for exports: `semesteros-backup-YYYY-MM-DD-HHmm.json`. Fine?

## 8. To verify later on devices (not done here)

Android (a phone on Android 13+ and, if possible, one older):
- V1. Export to Downloads, to Google Drive, and over an existing longer file; open the saved file and confirm it parses and has no tail. Repeat the overwrite case once with `file_picker` if the primary package misbehaves.
- V2. Import: pick the saved file, a file named `*.json (1)`, a 12 MB file (confirm refusal and that the cache copy is deleted), and a non-JSON file.
- V3. Notifications: permission prompt only after the pre-prompt; deny twice and confirm the settings link works; schedule a reminder 11 minutes out and record the actual delay with the screen off and in Doze; reboot and confirm the boot receiver re-registers; force-stop and confirm nothing fires until the app is opened; tap the notification from a killed app and from the background and confirm the route; `taskAffinity=""` does not break the tap.
- V4a. Auto Backup: confirm the exclusions keep reminders from being restored on a second device.

iOS (a physical iPhone; the simulator cannot show real notification delivery or the Files providers):
- V4. Export: save to "On My iPhone" and to iCloud Drive; cancel with the Cancel button and by swiping the sheet down; confirm the future completes both times; confirm the returned path is non-null on save.
- V5. Import: pick from iCloud Drive; cold-start and swipe-dismiss behavior of the document picker.
- V6. Notifications: no prompt on first launch; prompt after the pre-prompt; deny, then confirm the settings link; tap a notification from a killed app and from the background; confirm `as? UNUserNotificationCenterDelegate` is non-nil at runtime (otherwise the delegate is not set and taps are lost); check the UTC instant fires at the right wall-clock time in a non-UTC zone and across a DST change (change the device date).
- V7. Timezone: change the device zone with reminders pending and confirm the documented behavior (stale until re-plan on open).

## 9. What was actually run in this spike

All in `scratchpad/spike/` (throwaway Flutter project `probe`, created with `flutter create --org dev.oliverdg --project-name spike_probe --platforms android,ios probe`; the repository was not modified except this file).

| Command | Result |
|---|---|
| `flutter pub add file_picker flutter_file_dialog flutter_local_notifications timezone` | Resolved `file_picker` 13.1.0, `flutter_file_dialog` 3.3.3, `flutter_local_notifications` 22.3.2, `timezone` 0.11.2 on Flutter 3.47.7. |
| `flutter test test/tz_probe_test.dart` | 3/3 passed. UTC `TZDateTime` without database initialisation round-trips the instant; location name `Etc/UTC`; `AndroidScheduleMode.inexactAllowWhileIdle` exists; New York gap and overlap resolved as described in section 4. |
| `flutter analyze lib/sketch.dart` | Only an `unnecessary_import` info. The API sketches in section 2 and 3 type-check against the real packages. |
| `flutter build ios --simulator --no-codesign` (all four plugins, AppDelegate snippet applied) | Built (`Runner.app`). CocoaPods is not installed on this Mac and no Podfile exists, so all plugins resolved through Swift Package Manager. Not launched. |
| `flutter build apk --debug` (same plugins, desugaring and manifest entries applied) | Built (`app-debug.apk`) in 86 s. Warning: `flutter_file_dialog` applies the Kotlin Gradle plugin. Merged manifest checked for permissions and receivers. Not installed or run. |

Also read: package source of `flutter_file_dialog` 3.3.3, `file_picker` 13.1.0, `android_file_picker` 2.0.1, `file_picker_darwin` 2.2.0, `file_selector` 1.1.0, `flutter_local_notifications` 22.3.2 (Dart, Android Java and iOS Objective-C), `flutter_local_notifications_platform_interface` 12.2.0, `flutter_timezone` 5.1.1; GitHub issues of the two file packages; `flutter doctor` showed Android licenses not accepted and CocoaPods missing (neither blocked these builds).

## 10. Sources

- pub.dev API: https://pub.dev/api/packages/flutter_file_dialog , https://pub.dev/api/packages/file_picker , https://pub.dev/api/packages/file_selector , https://pub.dev/api/packages/flutter_local_notifications , https://pub.dev/api/packages/timezone , https://pub.dev/api/packages/flutter_timezone (each with `/score` and `/publisher`)
- Package pages: https://pub.dev/packages/flutter_file_dialog , https://pub.dev/packages/file_picker , https://pub.dev/packages/file_selector , https://pub.dev/packages/flutter_local_notifications , https://pub.dev/packages/flutter_timezone
- flutter_file_dialog issues: https://github.com/kineapps/flutter_file_dialog/issues/62 (truncate on pipes), /43 (overwrite and mime), /38 (path incomplete after saveFile)
- file_picker issue: https://github.com/vicajilau/flutter_file_picker/issues/1885 (Android saveFile does not replace file content), /2021 and /2243 (iOS swipe dismissal)
- flutter_local_notifications README (Android setup, scheduling, launch details): https://github.com/MaikuB/flutter_local_notifications/tree/master/flutter_local_notifications
- Android alarms: https://developer.android.com/develop/background-work/services/alarms
- Doze and App Standby: https://developer.android.com/training/monitoring-device-state/doze-standby
- Notification runtime permission: https://developer.android.com/guide/topics/ui/notifiers/notification-permission
- Auto Backup: https://developer.android.com/identity/data/autobackup
- Storage Access Framework: https://developer.android.com/training/data-storage/shared/documents-files
- Apple document picker: https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller
- Alarm limit (third-party mirror of AOSP, check against AOSP): https://gitlab.e.foundation/e/os/android_frameworks_base/-/commit/0187de1e096e62aa878b95abd26519cff4118c75

## Owner decisions (2026-10-13)

- D1: accepted. Export success = the platform save returned a location without an exception; `lastSuccessfulExportAt` is written then. A null result (cancel) or an exception changes nothing.
- D2: accepted. Inexact alarms with honest copy in Settings > Reminders: "Reminders may arrive a little late." No exact-alarm permission.
- D3: accepted. New code SEM-BACKUP-015 "Couldn't open that file." for a pick or copy failure on import.
- D4: accepted. Placeholder monochrome notification icon until one is designed.
- D5: accepted. Suppress reminder banners while the app is in the foreground on iOS.
- D6: accepted. Suggested export name `semesteros-backup-YYYY-MM-DD-HHmm.json`.
