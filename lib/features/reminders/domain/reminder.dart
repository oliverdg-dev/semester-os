import '../../../core/config/app_limits.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/zone_converter.dart';
import '../../sessions/domain/study_session.dart';

/// The two reminder switches of Settings.
typedef ReminderPrefs = ({bool enabled, bool showTaskNames});

/// Words of a notification (UX_FLOWS §12). Reminders are inexact and may
/// arrive late, so they name the start time, never "in 10 minutes".
abstract final class NotificationCopy {
  static const genericTitle = 'Study session soon';
  static String startsAt(String time) => 'Starts at $time';
  static const channelName = 'Session reminders';
}

/// One notification to schedule.
final class Reminder {
  const Reminder({
    required this.sessionId,
    required this.fireAt,
    required this.title,
    required this.body,
  });

  final String sessionId;

  /// UTC.
  final DateTime fireAt;
  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is Reminder &&
      other.sessionId == sessionId &&
      other.fireAt == fireAt &&
      other.title == title &&
      other.body == body;

  @override
  int get hashCode => Object.hash(sessionId, fireAt, title, body);
}

/// The reminders that should be pending now, soonest first: one per planned,
/// not begun session of an open task, [AppLimits.reminderLead] before its
/// start, at most [AppLimits.remindersMax] and no further than
/// [AppLimits.reminderHorizon] ahead.
///
/// Pinned and "Study now" rows count like any planned one. A parked session
/// (studied in part) has begun, so it gets none.
///
/// [openTaskTitles] maps the id of every live, not completed task to its
/// title.
List<Reminder> planReminders({
  required Iterable<StudySession> sessions,
  required Map<String, String> openTaskTitles,
  required int nowUtcMs,
  required ZoneConverter zone,
  required bool showTaskNames,
}) {
  final latest = nowUtcMs + AppLimits.reminderHorizon.inMilliseconds;
  final due = <(int, StudySession)>[];
  for (final s in sessions) {
    if (s.status != SessionStatus.planned || s.hasBegun) continue;
    if (!openTaskTitles.containsKey(s.taskId)) continue;
    final fire =
        s.plannedStart.millisecondsSinceEpoch -
        AppLimits.reminderLead.inMilliseconds;
    if (fire <= nowUtcMs || fire > latest) continue;
    due.add((fire, s));
  }
  due.sort((a, b) {
    final byTime = a.$1.compareTo(b.$1);
    return byTime != 0 ? byTime : a.$2.id.compareTo(b.$2.id);
  });
  return [
    for (final (fire, s) in due.take(AppLimits.remindersMax))
      Reminder(
        sessionId: s.id,
        fireAt: DateTime.fromMillisecondsSinceEpoch(fire, isUtc: true),
        title: _title(showTaskNames ? openTaskTitles[s.taskId]! : ''),
        body: NotificationCopy.startsAt(
          formatMinuteOfDay(
            zone.fromInstant(s.plannedStart.millisecondsSinceEpoch).minuteOfDay,
          ),
        ),
      ),
  ];
}

/// Controls and line breaks, which become one space.
final _breaks = RegExp(r'[\u0000-\u001f\u007f-\u009f\u2028\u2029]');

/// Invisible characters that reorder or hide text. The joiners U+200C and
/// U+200D stay: scripts and emoji need them.
final _hidden = RegExp(
  r'[\u00ad\u061c\u200b\u200e\u200f\u202a-\u202e\u2060-\u2064\u2066-\u2069\ufeff]',
);

/// A typed title as one safe, bounded line; the generic title when nothing is
/// left.
String _title(String typed) {
  final line = typed
      .replaceAll(_hidden, '')
      .replaceAll(_breaks, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (line.isEmpty) return NotificationCopy.genericTitle;
  final runes = line.runes;
  if (runes.length <= AppLimits.reminderTitleMax) return line;
  final cut = String.fromCharCodes(runes.take(AppLimits.reminderTitleMax - 1));
  return '${cut.trimRight()}…';
}

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{12}$',
);

/// Whether a notification's payload has the shape of a session id. It comes
/// from outside the app, so nothing else is looked up.
bool isSessionPayload(String payload) => _uuid.hasMatch(payload);
