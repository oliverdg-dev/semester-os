import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/db_guard.dart';
import 'failure.dart';

/// One diagnostics entry. Holds the failure code, the exception type and stack
/// frames only. Never the exception message: foreign messages can contain
/// backup content, task titles or SQL (ARCHITECTURE §10).
class ErrorLogEntry {
  const ErrorLogEntry({
    required this.at,
    required this.code,
    required this.type,
    required this.frames,
  });

  final DateTime at;
  final String code;
  final String type;
  final List<String> frames;

  String format() =>
      '${at.toUtc().toIso8601String()} $code $type${frames.isEmpty ? '' : '\n  ${frames.join('\n  ')}'}';
}

/// Ring buffer of recent errors for Settings > About.
class ErrorLog {
  ErrorLog({this.capacity = 200, Clock? clock})
    : _clock = clock ?? const Clock();

  final int capacity;
  final Clock _clock;
  final List<ErrorLogEntry> _entries = [];

  /// Set once a corruption error (SQLITE_CORRUPT or NOTADB) is recorded after
  /// the database was opened. The app host listens and switches to the
  /// recovery screen (ARCHITECTURE §10).
  final ValueNotifier<Failure?> runtimeFailure = ValueNotifier(null);

  List<ErrorLogEntry> get entries => List.unmodifiable(_entries);
  ErrorLogEntry? get last => _entries.isEmpty ? null : _entries.last;

  /// Records [error] without keeping its message text.
  ErrorLogEntry record(Object error, [StackTrace? stack]) {
    final Failure failure = error is Failure
        ? error
        : DbGuard.isCorruption(error)
        ? const DatabaseRuntimeCorruptFailure()
        : const UnexpectedFailure();
    if (failure is DatabaseRuntimeCorruptFailure) {
      runtimeFailure.value = failure;
    }
    final entry = ErrorLogEntry(
      at: _clock.now(),
      code: failure.code,
      type: error.runtimeType.toString(),
      frames: _frames(stack),
    );
    _entries.add(entry);
    if (_entries.length > capacity) _entries.removeAt(0);
    return entry;
  }

  void clear() => _entries.clear();

  // A member as the VM and package:stack_trace print it: no spaces but these.
  static const _member =
      r'(?:new )?(?:<anonymous closure>|[\w$.&|#<>\[\]=+\-*/%~^])+';

  /// Only lines that look like stack frames of `package:` and `dart:` code
  /// survive; anything else (which could carry message text or a file path) is
  /// dropped. The first is the VM's `#0  member (uri:1:2)`, the second
  /// `package:stack_trace`'s `uri 1:2  member`, which Drift's errors from the
  /// database isolate come as.
  static final _framePatterns = RegExp(
    r'^(?:#\d+ +'
    '$_member'
    r' \((?:package|dart):[^\s)]+\)'
    r'|(?:package|dart):\S+(?: \d+(?::\d+)?)?  +'
    '$_member'
    r')$',
  );

  /// Eight frames: the top ones. When the app's own code is not among them
  /// (a database error starts with that many drift frames), the top four and
  /// the app's first four.
  static List<String> _frames(StackTrace? stack) {
    if (stack == null) return const [];
    final all = stack
        .toString()
        .split('\n')
        .map((l) => l.trim())
        .where(_framePatterns.hasMatch)
        .toList(growable: false);
    bool own(String frame) => frame.contains('package:semester_os/');
    final top = all.take(8).toList(growable: false);
    if (top.any(own) || !all.any(own)) return top;
    return [...all.take(4), ...all.where(own).take(4)];
  }
}

/// App-wide error log. Overridden in main() so global handlers and providers
/// share one instance.
final errorLogProvider = Provider<ErrorLog>((ref) => ErrorLog());
