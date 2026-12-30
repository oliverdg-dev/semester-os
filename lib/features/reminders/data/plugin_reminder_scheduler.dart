import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../domain/reminder.dart';
import 'reminder_scheduler.dart';

/// Starting the plugin asks for nothing. While the app is open iOS shows no
/// banner and plays no sound (BD7); the reminder still reaches the list.
const reminderInitSettings = InitializationSettings(
  android: AndroidInitializationSettings('ic_stat_session'),
  iOS: DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
    defaultPresentAlert: false,
    defaultPresentBanner: false,
    defaultPresentSound: false,
    defaultPresentBadge: false,
  ),
);

/// `private`: Android hides the words on a locked screen when the student
/// chose to hide sensitive content, and shows them otherwise. No ticker and no
/// subtext, so a title appears nowhere else.
const reminderDetails = NotificationDetails(
  android: AndroidNotificationDetails(
    'session_reminders',
    NotificationCopy.channelName,
    visibility: NotificationVisibility.private,
  ),
  iOS: DarwinNotificationDetails(),
);

/// `flutter_local_notifications`. Created on Android and iOS only, by
/// `bootstrap`.
class PluginReminderScheduler extends ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();
  Future<void>? _started;

  Future<void> _start() async {
    try {
      await (_started ??= _plugin.initialize(
        settings: reminderInitSettings,
        onDidReceiveNotificationResponse: (response) =>
            _taps.add(response.payload ?? ''),
      ));
    } on Object {
      _started = null;
      rethrow;
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Stream<String> get taps => _taps.stream;

  @override
  Future<bool> isAllowed() async {
    await _start();
    final android = _android;
    if (android != null) {
      return await android.areNotificationsEnabled() ?? false;
    }
    return (await _ios?.checkPermissions())?.isEnabled ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    await _start();
    await _android?.requestNotificationsPermission();
    await _ios?.requestPermissions(alert: true, sound: true);
    return isAllowed();
  }

  @override
  Future<void> openSettings() async {
    await _start();
    await _android?.openAppNotificationSettings();
    await _ios?.openAppNotificationSettings();
  }

  @override
  Future<String?> readLaunchPayload() async {
    await _start();
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch == null || !launch.didNotificationLaunchApp) return null;
    return launch.notificationResponse?.payload ?? '';
  }

  @override
  Future<void> cancelPending() async {
    await _start();
    await _plugin.cancelAllPendingNotifications();
  }

  @override
  Future<void> schedule(int slot, Reminder reminder) async {
    // The plugin throws for a time that has passed since the plan was made.
    if (!reminder.fireAt.isAfter(clock.now())) return;
    await _plugin.zonedSchedule(
      id: slot,
      title: reminder.title,
      body: reminder.body,
      // An instant: the app already placed it across any clock change.
      scheduledDate: tz.TZDateTime.from(reminder.fireAt, tz.UTC),
      notificationDetails: reminderDetails,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: reminder.sessionId,
    );
  }
}
