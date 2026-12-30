import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../../../core/database/db_guard.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/zone_converter.dart';
import '../../sessions/domain/study_session.dart';
import '../data/reminder_scheduler.dart';
import '../domain/reminder.dart';

/// Keeps the pending notifications equal to what the data says they should
/// be. [replan] is safe to call as often as anything changes: calls made while
/// one runs are answered by one more run, which reads the data again, and an
/// unchanged answer touches nothing.
class ReminderService {
  ReminderService({
    required this.scheduler,
    required this.readPrefs,
    required this.readSessions,
    required this.readOpenTaskTitles,
    required this._clock,
    required this._zone,
    required this._log,
  });

  final ReminderScheduler scheduler;
  final Future<ReminderPrefs> Function() readPrefs;
  final Future<List<StudySession>> Function() readSessions;
  final Future<Map<String, String>> Function() readOpenTaskTitles;
  final Clock _clock;
  final ZoneConverter _zone;
  final ErrorLog _log;

  /// The last run could not do what it should (SEM-NOTIF-002). Shown in
  /// Settings only; the next change tries again.
  final ValueNotifier<bool> failed = ValueNotifier(false);

  /// What is pending, as far as this run of the app knows; null when unknown.
  List<Reminder>? _pending;
  Future<void>? _running;
  bool _stale = false;
  bool _disposed = false;

  Future<void> replan() {
    if (_disposed || !scheduler.isSupported) return Future.value();
    _stale = true;
    return _running ??= _drain();
  }

  Future<void> _drain() async {
    // Lets a burst of changes in one turn become one run.
    await null;
    while (_stale && !_disposed) {
      _stale = false;
      try {
        await _apply();
        if (!_disposed) failed.value = false;
      } on Object catch (error, stack) {
        _pending = null;
        if (_disposed) break;
        // Corruption keeps its own type, so recovery still starts.
        _log.record(
          DbGuard.isCorruption(error) ? error : const ReminderScheduleFailure(),
          stack,
        );
        failed.value = true;
      }
    }
    _running = null;
  }

  Future<void> _apply() async {
    final prefs = await readPrefs();
    var wanted = const <Reminder>[];
    if (prefs.enabled && await scheduler.isAllowed()) {
      wanted = planReminders(
        sessions: await readSessions(),
        openTaskTitles: await readOpenTaskTitles(),
        nowUtcMs: _clock.now().millisecondsSinceEpoch,
        zone: _zone,
        showTaskNames: prefs.showTaskNames,
      );
    }
    if (_disposed || listEquals(_pending, wanted)) return;
    await (wanted.isEmpty
        ? scheduler.cancelAll()
        : scheduler.replaceAll(wanted));
    _pending = wanted;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    failed.dispose();
  }
}
