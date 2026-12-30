import '../../../core/config/app_limits.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';

/// What the backup reminder reads (UTC milliseconds; null when it never
/// happened): two facts about this device, and when the first task was created,
/// deleted ones included.
typedef BackupNudgeFacts = ({
  int? lastExportAt,
  int? dismissedAt,
  int? firstTaskAt,
});

/// Whether Today reminds the student to back up (E11, UX_FLOWS §10): there is
/// at least one task, the first one was created 7 or more days ago, the last
/// saved backup is 30 or more days old (or there is none), and "Later" was not
/// tapped in the last 30 days. A restore counts as "Later".
///
/// [tasks] counts every task that is not deleted, completed ones too: they are
/// in a backup and would be lost with the phone.
///
/// Days are calendar days in [zone], like the "Last backup: {date}" line, not
/// periods of 24 hours: daylight saving changes nothing, and the reminder turns
/// up at local midnight. A date after today (the clock was set back) counts as
/// today when it is one day ahead, as a small correction across midnight makes
/// it, and is ignored beyond that, so it can never hide the reminder for long;
/// "Later" then stores a date that holds.
bool backupNudgeDue({
  required int tasks,
  required BackupNudgeFacts facts,
  required int nowUtcMs,
  required ZoneConverter zone,
}) {
  if (tasks < 1) return false;
  final today = _day(zone.fromInstant(nowUtcMs).date);
  bool recent(int? at, [int days = AppLimits.backupNudgeDays]) {
    if (at == null) return false;
    final age = today.difference(_day(zone.fromInstant(at).date)).inDays;
    return age >= -1 && age < days;
  }

  return !recent(facts.firstTaskAt, AppLimits.backupNudgeGraceDays) &&
      !recent(facts.lastExportAt) &&
      !recent(facts.dismissedAt);
}

/// In UTC, where every day is 24 hours.
DateTime _day(CivilDate date) => DateTime.utc(date.year, date.month, date.day);
