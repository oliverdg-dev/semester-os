# Release

> **Release builds are signed with the Android debug key today. They must not be published.** `android/app/build.gradle.kts` sets this. Change it before any store upload.

No release has been made. An app bundle (signed with the debug key) and an unsigned iOS release app build without errors; neither has been installed or uploaded. No iOS archive has been made.

## Versioning

- The version is `version:` in `pubspec.yaml`, as `name+build` (now `0.1.0+1`).
- The name becomes Android `versionName` and iOS `CFBundleShortVersionString`. The number after `+` becomes `versionCode` and `CFBundleVersion`.
- Raise the build number for every upload. A store refuses a number it has seen.
- Change `AppInfo.version` in `lib/app/app_info.dart` with it. `test/app/app_info_test.dart` fails if they differ.
- Record the release in `CHANGELOG.md`.

The database schema version and the backup format version are separate numbers. See [ARCHITECTURE](ARCHITECTURE.md#11-backup-format).

## Android signing

**To do (owner): none of this is set up yet, and the Gradle change below has not been applied or built.**

The application ID is in `android/app/build.gradle.kts`. It cannot change after the first upload to Google Play, so confirm it first.

1. Create an upload key **outside the repository**. `keytool` asks for the passwords and the certificate name.

   ```bash
   mkdir -p "$HOME/keys"
   keytool -genkeypair -v -keystore "$HOME/keys/semesteros-upload.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. Keep a copy of the keystore and passwords somewhere safe. Enrol in Play App Signing, so Google holds the app signing key and this key only signs uploads.
3. Create a file named `key.properties` in the `android` folder. Git ignores it, as well as `*.jks` and `*.keystore`.

   ```properties
   storeFile=/absolute/path/to/semesteros-upload.jks
   storePassword=...
   keyAlias=upload
   keyPassword=...
   ```

4. In `android/app/build.gradle.kts`, read the file and use it for release. Put the `import` line at the very top of the file, above `plugins {`. Merge the rest into the existing `android { }` block and replace the `signingConfig` line in `release`. Without the file the build falls back to the debug key, so CI still builds.

   ```kotlin
   import java.util.Properties

   val keyPropertiesFile = rootProject.file("key.properties")
   val keyProperties = Properties().apply {
       if (keyPropertiesFile.exists()) keyPropertiesFile.inputStream().use { load(it) }
   }

   android {
       signingConfigs {
           if (keyPropertiesFile.exists()) {
               create("release") {
                   storeFile = file(keyProperties.getProperty("storeFile"))
                   storePassword = keyProperties.getProperty("storePassword")
                   keyAlias = keyProperties.getProperty("keyAlias")
                   keyPassword = keyProperties.getProperty("keyPassword")
               }
           }
       }
       buildTypes {
           release {
               signingConfig = signingConfigs.getByName(
                   if (keyPropertiesFile.exists()) "release" else "debug",
               )
           }
       }
   }
   ```

5. Because of that fallback, **check the certificate of every build before you upload or share it**. If the owner is `CN=Android Debug`, or the command shows no owner at all, stop. For an app bundle:

   ```bash
   keytool -printcert -jarfile build/app/outputs/bundle/release/app-release.aab
   ```

   `keytool` cannot read the signature of an APK. Use `apksigner` from the Android SDK, with the build tools version you have:

   ```bash
   "$ANDROID_HOME/build-tools/<version>/apksigner" verify --print-certs build/app/outputs/flutter-apk/app-release.apk
   ```

## Build commands

Accept the Android licenses once (`flutter doctor --android-licenses`). Then:

```bash
./tool/bootstrap.sh
./tool/check.sh
flutter build appbundle --release
```

The bundle is for Google Play. For an APK to install by hand:

```bash
flutter build apk --release
```

An arm64 release APK has been built and run on an emulator. An app bundle has only been built.

## iOS archive

**To do (owner): no signing team is set. Only an unsigned build has been made (`flutter build ios --release --no-codesign`), no archive.**

1. Join the Apple Developer Program.
2. Open `ios/Runner.xcworkspace` in Xcode. In Runner > Signing & Capabilities, pick the team. Confirm the bundle identifier. It differs in spelling from the Android application ID and cannot change after the first upload.
3. Build the archive:

   ```bash
   flutter build ipa
   ```

4. Open the archive from `build/ios/archive` in Xcode Organizer. Validate it, check its privacy report, then upload.

The deployment target is iOS 15.0, for iPhone and iPad. The app has no privacy manifest of its own. Check whether the privacy report asks for one. App Store Connect also asks about export compliance (encryption). The owner must answer it.

## Pre-release checklist

Code and builds:

- [ ] `./tool/check.sh` passes.
- [ ] `flutter test --tags golden` passes on macOS.
- [ ] `./tool/test_integration.sh <device-id>` passes on a dedicated device. It deletes the app's data there.
- [ ] CI is green for the release commit.
- [ ] Version and build number raised, `CHANGELOG.md` updated.
- [ ] Security review done and findings handled.

Release configuration:

- [ ] Android upload signing set up and the certificate checked.
- [ ] iOS signing set up and the archive validated.
- [x] App icon: drawn by `tool/render_app_icon.swift`; Android 8 and newer use `ic_launcher_foreground.xml`.
- [x] Launch screen: the app's own background, light and dark.
- [x] License: none, all rights reserved (owner, 2026-12-29).
- [ ] Screenshots: **to do**, from the release build.
- [ ] Privacy policy web address: **to do**. Both stores ask for one.
- [ ] Android: with the release build on a device, save and restore a backup and check that logcat (`adb logcat`) shows no line of the app with a file name or document path. Done on the Android 15 emulator on 2026-12-25; Android's own MediaProvider logs the saved file's name once. `android/app/proguard-rules.pro` removes the file dialog plugin's lines.
- [ ] Android: read the merged release manifest and compare its permissions with the table below.

Not yet checked on any build (see [IMPLEMENTATION_PLAN](IMPLEMENTATION_PLAN.md)):

- [ ] A physical Android phone and a physical iPhone, with a release build: reminders, lock screen, reboot, time zone change.
- [ ] VoiceOver and TalkBack.
- [ ] Backup to and restore from Google Drive and iCloud Drive.
- [ ] Android 12 and older. The build allows Android 7.0 and newer (the Flutter default).
- [ ] The remaining iOS screen sizes, and two apps side by side on an iPad in landscape.
- [ ] Restore of a phone from a Google or iCloud backup.

## Store listing notes

Draft text. The owner approves it.

**Name:** SemesterOS

**Short description** (Google Play allows 80 characters):

> Plan study time around your deadlines. Works offline, no account.

**Full description:**

> SemesterOS helps you plan study time for your deadlines.
>
> Add your assignments and exams and the times you can study. SemesterOS proposes study sessions. You check the plan and accept it. Nothing moves on its own.
>
> - See what to do next
> - Time your study sessions
> - Get told early when the work does not fit your time
> - Compare planned and studied time
> - Turn on reminders before a session, if you want them
> - Save a backup file and restore it
>
> No account. No ads. SemesterOS does not send your data anywhere and has no cloud sync. Your phone's own Google or iCloud backup may copy the app's data.

### Privacy answers

- Google Play Data safety: no data collected, no data shared.
- Apple App Privacy: "Data Not Collected". No tracking.
- The Android release build has no internet permission. Debug and profile builds have it for the Flutter tools.
- Data stays on the device, except for copies the user makes (a backup file) or the phone makes (Google or iCloud backup, device transfer).

Check these answers again when a dependency is added.

### Permissions

Android release build:

| Permission | Reason |
|---|---|
| `POST_NOTIFICATIONS` | Session reminders. Asked only when the user turns reminders on. |
| `RECEIVE_BOOT_COMPLETED` | Set reminders again after a restart. |
| `VIBRATE` | Added by the notification plugin, for reminders. |

The merged manifest also has an internal `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` entry that AndroidX adds for the app itself. There is no internet, exact alarm, storage, calendar, camera or location permission. Saving and picking backup files uses the system file dialog.

iOS: only the notification permission, asked when the user turns reminders on.
