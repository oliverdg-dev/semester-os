import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/reminders/data/plugin_reminder_scheduler.dart';

/// The native setup reminders need, and what they must not ask for.
void main() {
  String read(String path) => File(path).readAsStringSync();
  final manifest = read('android/app/src/main/AndroidManifest.xml')
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

  test('asks for notifications and boot, for nothing exact or full screen', () {
    final permissions = RegExp(r'uses-permission android:name="([^"]+)"')
        .allMatches(manifest)
        .map((m) => m.group(1)!.split('.').last)
        .toSet();
    expect(permissions, {'POST_NOTIFICATIONS', 'RECEIVE_BOOT_COMPLETED'});
    for (final m in ['main', 'debug', 'profile']) {
      final text = read('android/app/src/$m/AndroidManifest.xml');
      expect(text, isNot(contains('EXACT_ALARM')));
      expect(text, isNot(contains('USE_FULL_SCREEN_INTENT')));
    }
    // Debug and profile carry INTERNET for the Flutter tool; release does not.
    expect(manifest, isNot(contains('android.permission.INTERNET')));
  });

  test('both receivers, neither exported, the boot one on boot and update', () {
    final receivers = RegExp(r'<receiver[^>]*>')
        .allMatches(manifest)
        .map((m) => m.group(0)!)
        .toList();
    expect(receivers, hasLength(2));
    for (final r in receivers) {
      expect(r, contains('android:exported="false"'));
    }
    expect(receivers.join(), contains('.ScheduledNotificationReceiver"'));
    expect(receivers.join(), contains('.ScheduledNotificationBootReceiver"'));
    expect(manifest, contains('android.intent.action.BOOT_COMPLETED'));
    expect(manifest, contains('android.intent.action.MY_PACKAGE_REPLACED'));
  });

  test('the system prompts and settings call the app SemesterOS', () {
    expect(manifest, contains('android:label="SemesterOS"'));
    final plist = read('ios/Runner/Info.plist');
    expect(
      plist,
      matches(
        RegExp(r'<key>CFBundleDisplayName</key>\s*<string>SemesterOS</string>'),
      ),
    );
    // The display name only: the bundle name stays.
    expect(
      plist,
      matches(
        RegExp(r'<key>CFBundleName</key>\s*<string>semester_os</string>'),
      ),
    );
  });

  test('desugaring is on', () {
    final gradle = read('android/app/build.gradle.kts');
    expect(gradle, contains('isCoreLibraryDesugaringEnabled = true'));
    expect(gradle, contains('coreLibraryDesugaring("com.android.tools:'));
  });

  test('the icon exists and R8 keeps it', () {
    final android = reminderInitSettings.android!;
    final icon = android.defaultIcon;
    expect(
      File('android/app/src/main/res/drawable/$icon.xml').existsSync(),
      isTrue,
    );
    expect(
      read('android/app/src/main/res/raw/keep.xml'),
      contains('tools:keep="@drawable/$icon"'),
    );
  });

  test('iOS: the delegate is set, no background mode', () {
    expect(
      read('ios/Runner/AppDelegate.swift'),
      contains('UNUserNotificationCenter.current().delegate = self'),
    );
    expect(read('ios/Runner/Info.plist'), isNot(contains('UIBackgroundModes')));
  });

  test('starting the plugin asks nothing, and no banner while open', () {
    final ios = reminderInitSettings.iOS!;
    expect(ios.requestAlertPermission, isFalse);
    expect(ios.requestSoundPermission, isFalse);
    expect(ios.requestBadgePermission, isFalse);
    expect(ios.requestProvisionalPermission, isFalse);
    expect(ios.requestCriticalPermission, isFalse);
    expect(ios.defaultPresentAlert, isFalse);
    expect(ios.defaultPresentBanner, isFalse);
    expect(ios.defaultPresentSound, isFalse);
  });

  test('the lock screen follows the student; no ticker or subtext', () {
    final android = reminderDetails.android!;
    expect(android.visibility, NotificationVisibility.private);
    expect(android.ticker, isNull);
    expect(android.subText, isNull);
    expect(android.fullScreenIntent, isFalse);
  });

  test('the plugin is created in one place, for phones only', () {
    final users = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('PluginReminderScheduler()'))
          f.path,
    ];
    expect(users, ['lib/app/bootstrap.dart']);
    expect(
      read('lib/app/bootstrap.dart'),
      matches(
        RegExp(
          r'Platform\.isAndroid \|\| Platform\.isIOS\s*\?\s*PluginReminderScheduler\(\)',
        ),
      ),
    );
  });
}
