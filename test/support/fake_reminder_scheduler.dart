import 'dart:async';
import 'dart:math';

import 'package:semester_os/features/reminders/data/reminder_scheduler.dart';
import 'package:semester_os/features/reminders/domain/reminder.dart';

/// Stands in for the device's notifications: what would be pending, what was
/// asked of the system, and failures on demand.
class FakeReminderScheduler extends ReminderScheduler {
  FakeReminderScheduler({this.allowed = false, this.grants = true});

  /// What the system says now.
  bool allowed;

  /// What the system prompt answers.
  bool grants;

  /// Times the system prompt was asked for.
  int requests = 0;
  int settingsOpened = 0;
  int cancels = 0;
  int launchReads = 0;
  int allowedReads = 0;

  /// The notification that started the app.
  String? launch;

  final pending = <int, Reminder>{};

  /// The next schedules into this slot throw.
  int? failAtSlot;
  bool failCancel = false;
  bool failAllowed = false;

  /// Scheduling waits here while set.
  Completer<void>? hold;

  int _running = 0;

  /// Most platform calls that were ever under way together.
  int mostAtOnce = 0;

  final _taps = StreamController<String>.broadcast();

  void tap(String payload) => _taps.add(payload);

  List<Reminder> get list => [for (final k in pending.keys) pending[k]!];

  @override
  Stream<String> get taps => _taps.stream;

  @override
  Future<bool> isAllowed() async {
    allowedReads++;
    if (failAllowed) throw StateError('allowed');
    return allowed;
  }

  @override
  Future<bool> requestPermission() async {
    requests++;
    return allowed = grants;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<String?> readLaunchPayload() async {
    launchReads++;
    return launch;
  }

  Future<void> _call(void Function() body) async {
    mostAtOnce = max(mostAtOnce, ++_running);
    try {
      await hold?.future;
      body();
    } finally {
      _running--;
    }
  }

  @override
  Future<void> cancelPending() => _call(() {
    if (failCancel) throw StateError('cancel');
    cancels++;
    pending.clear();
  });

  @override
  Future<void> schedule(int slot, Reminder reminder) => _call(() {
    if (slot == failAtSlot) throw StateError('schedule');
    pending[slot] = reminder;
  });
}
