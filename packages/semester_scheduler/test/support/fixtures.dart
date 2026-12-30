import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

var _initialized = false;

/// A [ZoneConverter] with the real rules of [name] (an IANA zone), so no test
/// depends on the host time zone. The DST handling itself is the package's
/// [OffsetZoneConverter]; only the offsets come from `package:timezone`.
ZoneConverter tzZone(String name) {
  if (!_initialized) {
    tz_data.initializeTimeZones();
    _initialized = true;
  }
  final location = tz.getLocation(name);
  return OffsetZoneConverter((ms) => location.timeZone(ms).offset);
}

ZoneConverter newYork() => tzZone('America/New_York');
ZoneConverter london() => tzZone('Europe/London');
ZoneConverter manila() => tzZone('Asia/Manila');

/// A fixed UTC+8 zone (Manila has no DST) that can cross isolates.
Duration _manilaOffset(int utcMs) => const Duration(hours: 8);
const ZoneConverter sendableManila = OffsetZoneConverter(_manilaOffset);

/// UTC epoch milliseconds of a UTC wall time.
int utcMs(int year, int month, int day, [int hour = 0, int minute = 0]) =>
    DateTime.utc(year, month, day, hour, minute).millisecondsSinceEpoch;

CivilDate date(int year, int month, int day) => CivilDate(year, month, day);

CivilDateTime civil(
  int year,
  int month,
  int day, [
  int hour = 0,
  int minute = 0,
]) => CivilDateTime(CivilDate(year, month, day), hour * 60 + minute);

SchedulerSettings defaultSettings({
  int preferred = 60,
  int breakMinutes = 10,
  int dailyLimit = 240,
  int examRevisionDays = 7,
}) => SchedulerSettings(
  preferredSessionMinutes: preferred,
  breakMinutes: breakMinutes,
  dailyLimitMinutes: dailyLimit,
  examRevisionDays: examRevisionDays,
);

PlanTask task(
  String key, {
  CivilDateTime? deadline,
  TaskType type = TaskType.assignment,
  TaskPriority priority = TaskPriority.medium,
  int? gradeWeightPct,
  int effort = 60,
  int createdAtUtcMs = 0,
}) => PlanTask(
  key: key,
  type: type,
  priority: priority,
  gradeWeightPct: gradeWeightPct,
  deadline: deadline ?? civil(2026, 10, 20, 23, 59),
  remainingEffortMinutes: effort,
  createdAtUtcMs: createdAtUtcMs,
);

ExistingSession session(
  String key,
  String taskKey, {
  required int start,
  int minutes = 60,
  SessionStatus status = SessionStatus.planned,
  bool pinned = false,
  bool adHoc = false,
  int? segmentStartedAt,
  int accumulatedSeconds = 0,
  int? startedAt,
  int? endedAt,
  int? studied,
}) => ExistingSession(
  key: key,
  taskKey: taskKey,
  plannedStartUtcMs: start,
  plannedEndUtcMs: start + minutes * 60000,
  status: status,
  isPinned: pinned,
  isAdHoc: adHoc,
  segmentStartedAtUtcMs: segmentStartedAt,
  accumulatedSeconds: accumulatedSeconds,
  startedAtUtcMs: startedAt,
  endedAtUtcMs: endedAt,
  studiedMinutes: studied,
);

/// Enabled windows for the given ISO weekdays.
List<AvailabilityWindow> weekly(
  Iterable<int> days,
  int startMinute,
  int endMinute,
) => [
  for (final d in days)
    AvailabilityWindow(
      dayOfWeek: d,
      startMinute: startMinute,
      endMinute: endMinute,
    ),
];

SchedulerInput input({
  required int now,
  ZoneConverter? zone,
  List<PlanTask> tasks = const [],
  List<ExistingSession> sessions = const [],
  List<AvailabilityWindow> availability = const [],
  List<AvailabilityException> exceptions = const [],
  CivilDate? horizonStart,
  CivilDate? horizonEnd,
  SchedulerConfig config = const SchedulerConfig(),
  SchedulerSettings? settings,
}) => SchedulerInput(
  nowUtcMs: now,
  zone: zone ?? sendableManila,
  tasks: tasks,
  sessions: sessions,
  availability: availability,
  exceptions: exceptions,
  settings: settings ?? defaultSettings(),
  horizonStart: horizonStart,
  horizonEnd: horizonEnd,
  config: config,
);
