import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/reminders/data/plugin_reminder_scheduler.dart';
import 'package:semester_os/features/reminders/domain/reminder.dart';

/// The plugin adapter against a mocked platform channel: what really crosses to
/// Android and iOS. No real plugin, no device.
const _channel = MethodChannel('dexterous.com/flutter/local_notifications');
const _id = '00000000-0000-4000-8000-00000000000a';

Reminder _reminder(DateTime fireAt) => Reminder(
  sessionId: _id,
  fireAt: fireAt,
  title: 'Essay',
  body: 'Starts at 18:00',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    group('on ${platform.name}', () {
      final android = platform == TargetPlatform.android;
      final calls = <MethodCall>[];
      late Map<String, Object?> answers;
      late PluginReminderScheduler scheduler;

      List<String> names() => [for (final c in calls) c.method];
      Map<Object?, Object?> args(String method) =>
          calls.singleWhere((c) => c.method == method).arguments
              as Map<Object?, Object?>;

      setUp(() {
        debugDefaultTargetPlatformOverride = platform;
        android
            ? AndroidFlutterLocalNotificationsPlugin.registerWith()
            : IOSFlutterLocalNotificationsPlugin.registerWith();
        calls.clear();
        answers = {
          'initialize': true,
          'areNotificationsEnabled': false,
          'checkPermissions': {'isEnabled': false},
        };
        messenger.setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          return answers[call.method];
        });
        scheduler = PluginReminderScheduler();
      });
      tearDown(() {
        messenger.setMockMethodCallHandler(_channel, null);
        debugDefaultTargetPlatformOverride = null;
      });

      test('one reminder: slot, words, UTC instant, payload, mode', () async {
        await scheduler.schedule(7, _reminder(DateTime.utc(2100, 3, 4, 9, 50)));
        final sent = args('zonedSchedule');
        expect(sent['id'], 7);
        expect(sent['title'], 'Essay');
        expect(sent['body'], 'Starts at 18:00');
        expect(sent['payload'], _id);
        expect(sent['timeZoneName'], 'Etc/UTC');
        expect(sent['scheduledDateTime'], '2100-03-04T09:50:00');
        if (android) {
          final specifics = sent['platformSpecifics']! as Map;
          expect(specifics['scheduleMode'], 'inexactAllowWhileIdle');
          expect(specifics['channelId'], 'session_reminders');
          expect(specifics['channelName'], 'Session reminders');
          expect(specifics['visibility'], NotificationVisibility.private.index);
          expect(specifics['ticker'], isNull);
          expect(specifics['subText'], isNull);
        }
      });

      test('a time that has passed is skipped, not an error', () async {
        await scheduler.schedule(0, _reminder(DateTime.utc(2000)));
        await scheduler.schedule(1, _reminder(DateTime.now().toUtc()));
        expect(names(), isNot(contains('zonedSchedule')));
      });

      test('cancels pending only, leaving delivered ones', () async {
        await scheduler.cancelAll();
        expect(names(), contains('cancelAllPendingNotifications'));
        expect(names(), isNot(contains('cancelAll')));
      });

      test('starting and reading the state ask for nothing', () async {
        expect(await scheduler.isAllowed(), isFalse);
        answers['areNotificationsEnabled'] = true;
        answers['checkPermissions'] = {'isEnabled': true};
        expect(await scheduler.isAllowed(), isTrue);
        expect(names(), isNot(contains(startsWith('request'))));
        expect(names().where((n) => n == 'initialize'), hasLength(1));
      });

      test('the prompt, then the state the system reports', () async {
        final request = android
            ? 'requestNotificationsPermission'
            : 'requestPermissions';
        // The prompt's own answer is not trusted: the state is.
        answers[request] = true;
        expect(await scheduler.requestPermission(), isFalse);
        expect(names(), contains(request));
        if (!android) {
          final asked = args(request);
          expect(asked['alert'], isTrue);
          expect(asked['sound'], isTrue);
          expect(asked['badge'], isFalse);
        }
      });

      test('system settings', () async {
        await scheduler.openSettings();
        expect(names(), contains('openAppNotificationSettings'));
      });

      test('launch payload: none, not from a reminder, empty, an id', () async {
        Future<String?> read(Object? answer) {
          answers['getNotificationAppLaunchDetails'] = answer;
          return scheduler.readLaunchPayload();
        }

        Map<String, Object?> launched(Map<String, Object?> response) => {
          'notificationLaunchedApp': true,
          'notificationResponse': {'notificationResponseType': 0, ...response},
        };

        expect(await read(null), isNull);
        expect(await read({'notificationLaunchedApp': false}), isNull);
        expect(await read(launched({})), '');
        expect(await read(launched({'payload': ''})), '');
        expect(await read(launched({'payload': _id})), _id);
      });

      test('a tap while running arrives with its payload', () async {
        final tapped = expectLater(scheduler.taps, emits(_id));
        await scheduler.cancelAll(); // starts the plugin
        await messenger.handlePlatformMessage(
          _channel.name,
          _channel.codec.encodeMethodCall(
            const MethodCall('didReceiveNotificationResponse', {
              'notificationId': 0,
              'payload': _id,
              'notificationResponseType': 0,
            }),
          ),
          (_) {},
        );
        await tapped;
      });
    });
  }
}
