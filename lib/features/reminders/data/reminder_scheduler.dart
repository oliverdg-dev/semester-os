import 'dart:math';

import '../../../core/config/app_limits.dart';
import '../domain/reminder.dart';

/// The device's notifications. One instance lives as long as the process.
abstract class ReminderScheduler {
  /// False where there are no notifications: nothing is read or planned.
  bool get isSupported => true;

  /// Payloads of notifications tapped while the app is running.
  Stream<String> get taps;

  /// Whether the system lets the app notify. Asks nothing.
  Future<bool> isAllowed();

  /// Shows the system prompt (when the system still allows one).
  Future<bool> requestPermission();

  /// The system's notification settings for this app.
  Future<void> openSettings();

  /// The payload of the notification that started the app, or null.
  Future<String?> readLaunchPayload();

  Future<void> cancelPending();

  Future<void> schedule(int slot, Reminder reminder);

  bool _launchTaken = false;

  /// [readLaunchPayload], once per process: the system keeps answering it.
  Future<String?> takeLaunchPayload() async {
    if (_launchTaken) return null;
    _launchTaken = true;
    return readLaunchPayload();
  }

  /// Makes [reminders] the only pending ones, in slots 0 up to the cap.
  Future<void> replaceAll(List<Reminder> reminders) => _inTurn(() async {
    await cancelPending();
    final count = min(reminders.length, AppLimits.remindersMax);
    for (var slot = 0; slot < count; slot++) {
      await schedule(slot, reminders[slot]);
    }
  });

  Future<void> cancelAll() => _inTurn(cancelPending);

  Future<void>? _last;

  /// One change at a time, whoever asks: the app is rebuilt by an import while
  /// the old one may still be scheduling.
  Future<void> _inTurn(Future<void> Function() action) {
    final next = _last == null ? action() : _last!.then((_) => action());
    _last = next.then((_) {}, onError: (Object _) {});
    return next;
  }
}

/// Where there are no notifications (and in tests that do not look at them).
class NoReminderScheduler extends ReminderScheduler {
  @override
  bool get isSupported => false;
  @override
  Stream<String> get taps => const Stream.empty();
  @override
  Future<bool> isAllowed() async => false;
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<void> openSettings() async {}
  @override
  Future<String?> readLaunchPayload() async => null;
  @override
  Future<void> cancelPending() async {}
  @override
  Future<void> schedule(int slot, Reminder reminder) async {}
}
