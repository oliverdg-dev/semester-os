import 'package:clock/clock.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/availability/data/availability_repository.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/application/plan_service.dart';
import 'package:semester_os/features/planner/application/scheduler_runner.dart';
import 'package:semester_os/features/planner/data/plan_repository.dart';
import 'package:semester_os/features/planner/data/scheduling_settings_repository.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/settings/data/settings_repository.dart';
import 'package:semester_os/features/subjects/data/subject_repository.dart';
import 'package:semester_os/features/tasks/data/task_repository.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show SchedulerConfig, TaskPriority, TaskType;

import 'builders.dart';
import 'fake_zones.dart';

/// An in-memory database with every repository the planner needs, a clock the
/// test moves by hand and a [PlanService] on top, all in one explicit time
/// zone (default Asia/Manila) so no assertion depends on the host zone.
class PlanHarness {
  PlanHarness({
    String now = '2026-10-13 07:00',
    ZoneConverter? zone,
    SchedulerRunner? runner,
    SchedulerConfig config = const SchedulerConfig(),
    AppDatabase? database,
    StudySessionRepository Function(
      AppDatabase db,
      Clock clock,
      String Function() ids,
    )?
    sessionRepository,
  }) : zone = zone ?? manila() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = database ?? AppDatabase.memory();
    addTearDown(db.close);
    _now = DateTime.parse('${now.replaceFirst(' ', 'T')}:00Z');
    clock = Clock(() => _now);
    subjects = SubjectRepository(db, clock: clock, ids: _nextId);
    tasks = TaskRepository(db, clock: clock, ids: _nextId);
    settings = SettingsRepository(db, clock: clock);
    scheduling = SchedulingSettingsRepository(db, clock: clock);
    availability = AvailabilityRepository(db, clock: clock, ids: _nextId);
    sessions =
        sessionRepository?.call(db, clock, _nextId) ??
        StudySessionRepository(db, clock: clock, ids: _nextId);
    plans = PlanRepository(
      db,
      clock: clock,
      zone: this.zone,
      sessions: sessions,
      availability: availability,
      settings: scheduling,
    );
    service = PlanService(
      repository: plans,
      clock: clock,
      zone: this.zone,
      config: config,
      runner: runner ?? runSchedulerInIsolate,
      ids: _nextProposalId,
    );
    addTearDown(service.dispose);
  }

  final ZoneConverter zone;
  late final AppDatabase db;
  late final Clock clock;
  late final SubjectRepository subjects;
  late final TaskRepository tasks;
  late final SettingsRepository settings;
  late final SchedulingSettingsRepository scheduling;
  late final AvailabilityRepository availability;
  late final StudySessionRepository sessions;
  late final PlanRepository plans;
  late final PlanService service;

  late DateTime _now;
  int _counter = 0;
  int _proposals = 0;

  DateTime get now => _now;

  /// Sets the clock to the local wall time [date] [hour]:[minute] in [zone].
  void setLocalNow(String date, int hour, [int minute = 0]) =>
      _now = instant(date, hour, minute);

  void advance(Duration by) => _now = _now.add(by);

  String _nextId() =>
      '00000000-0000-4000-8000-${(++_counter).toString().padLeft(12, '0')}';

  String _nextProposalId() => 'proposal-${++_proposals}';

  /// The UTC instant of the local wall time [date] [hour]:[minute] in [zone].
  DateTime instant(String date, int hour, [int minute = 0]) =>
      DateTime.fromMillisecondsSinceEpoch(
        zone.toInstant(
          CivilDateTime(CivilDate.parse(date), hour * 60 + minute),
        ),
        isUtc: true,
      );

  /// Same as [instant], as epoch milliseconds.
  int ms(String date, int hour, [int minute = 0]) =>
      instant(date, hour, minute).millisecondsSinceEpoch;

  Future<Task> addTask(
    String title, {
    TaskType type = TaskType.assignment,
    String date = '2026-10-20',
    int minute = 1439,
    int estimate = 120,
    TaskPriority priority = TaskPriority.medium,
    int? gradeWeight,
    String? subjectId,
  }) => tasks.create(
    taskInput(
      title,
      type: type,
      date: date,
      minute: minute,
      estimate: estimate,
      priority: priority,
      gradeWeight: gradeWeight,
      subjectId: subjectId,
    ),
  );

  /// Study window every day of the week between the two local times.
  Future<void> addDailyWindow(int startMinute, int endMinute) async {
    for (var day = 1; day <= 7; day++) {
      await availability.addWindow(
        StudyWindowInput(
          dayOfWeek: day,
          startMinute: startMinute,
          endMinute: endMinute,
        ),
      );
    }
  }

  /// Puts a session on [taskId] in the local time frame of [zone].
  Future<StudySession> addSession(
    String taskId,
    String date,
    int hour,
    int minute, {
    int minutes = 60,
    SessionStatus status = SessionStatus.planned,
    bool pinned = false,
    bool adHoc = false,
    DateTime? startedAt,
    DateTime? endedAt,
    DateTime? segmentStartedAt,
    int accumulatedSeconds = 0,
    int? actualMinutes,
  }) {
    final start = instant(date, hour, minute);
    return sessions.create(
      NewStudySession(
        taskId: taskId,
        plannedStart: start,
        plannedEnd: start.add(Duration(minutes: minutes)),
        status: status,
        isPinned: pinned,
        isAdHoc: adHoc,
        startedAt: startedAt,
        endedAt: endedAt,
        segmentStartedAt: segmentStartedAt,
        accumulatedSeconds: accumulatedSeconds,
        actualMinutes: actualMinutes,
      ),
    );
  }

  /// Live sessions as (taskId, start, end) triples sorted by start.
  Future<List<(String, int, int)>> liveSessions({
    SessionStatus? status,
  }) async => [
    for (final s in await sessions.listAll())
      if (status == null || s.status == status)
        (
          s.taskId,
          s.plannedStart.millisecondsSinceEpoch,
          s.plannedEnd.millisecondsSinceEpoch,
        ),
  ];
}

/// Every row of every table, byte for byte (tombstones, `updated_at` and the
/// DataVersion counter included): equal dumps mean nothing was written.
Future<Map<String, List<Map<String, Object?>>>> fullDump(AppDatabase db) async {
  final out = <String, List<Map<String, Object?>>>{};
  for (final table in const [
    'subjects',
    'tasks',
    'milestones',
    'availability',
    'availability_exceptions',
    'study_sessions',
    'settings',
    'estimate_calibration',
    'data_version',
    'attention_reasons',
  ]) {
    final orderBy = switch (table) {
      'settings' || 'data_version' => 'id',
      'estimate_calibration' => 'task_type',
      'attention_reasons' => 'kind, subject_id',
      _ => 'id',
    };
    final rows = await db
        .customSelect('SELECT * FROM $table ORDER BY $orderBy')
        .get();
    out[table] = [for (final r in rows) Map<String, Object?>.of(r.data)];
  }
  return out;
}

/// The stored DataVersion.
Future<int> dataVersionOf(AppDatabase db) async =>
    (await db
            .customSelect('SELECT value FROM data_version WHERE id = 1')
            .getSingle())
        .read<int>('value');

/// Fails when two live sessions overlap in time.
Future<void> expectNoOverlap(PlanHarness h) async {
  final live = await h.liveSessions();
  for (var i = 1; i < live.length; i++) {
    expect(
      live[i].$2,
      greaterThanOrEqualTo(live[i - 1].$3),
      reason: 'session ${live[i]} overlaps ${live[i - 1]}',
    );
  }
}
