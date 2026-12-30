import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/config/app_limits.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/db_guard.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/errors/failure.dart';
import '../../onboarding/domain/onboarding.dart';
import '../../planner/data/attention_store.dart';
import '../../sessions/data/study_session_repository.dart';
import '../../sessions/domain/session_timing.dart';
import '../domain/backup_codec.dart';
import '../domain/backup_document.dart';
import '../domain/backup_nudge.dart';

/// Turns a document into the file bytes. [BackupRepository] takes one so a
/// test can swap it; production uses [encodeBackupInIsolate].
typedef BackupEncoder = Future<Uint8List> Function(BackupDocument document);

/// [encodeBackup] in a short-lived isolate: a large semester is encoded and
/// read back without freezing the screen.
Future<Uint8List> encodeBackupInIsolate(BackupDocument document) =>
    Isolate.run(() => encodeBackup(document));

/// Reads and validates the file at [path] for an import. [BackupRepository]
/// does not need it; it is swapped in tests like the encoder.
typedef BackupDecoder = Future<BackupDocument> Function(String path);

/// [decodeBackup] in a short-lived isolate, which also reads the file: its
/// bytes are held once and never copied between isolates.
Future<BackupDocument> decodeBackupInIsolate(String path) => Isolate.run(() {
  final Uint8List bytes;
  try {
    bytes = File(path).readAsBytesSync();
  } on FileSystemException {
    throw const BackupOpenFailure();
  }
  return decodeBackup(bytes);
});

/// Reads everything a backup holds (ARCHITECTURE §11), replaces it on import,
/// and notes on this device when one was saved.
class BackupRepository {
  BackupRepository(
    this._db, {
    required this._clock,
    this._encode = encodeBackupInIsolate,
  });

  final AppDatabase _db;
  final Clock _clock;
  final BackupEncoder _encode;

  /// The file bytes, already validated ([encodeBackup]). Anything that goes
  /// wrong is [BackupExportFailure] (SEM-BACKUP-020), except corruption, which
  /// passes through to the recovery screen. [onRead] gets the instant the data
  /// was read at, the file's `exportedAt`.
  Future<Uint8List> export({void Function(int exportedAt)? onRead}) async {
    try {
      final document = await read();
      onRead?.call(document.exportedAt!);
      return await _encode(document);
    } on Failure {
      rethrow;
    } on Object catch (error, stack) {
      if (DbGuard.isCorruption(error)) rethrow;
      Error.throwWithStackTrace(const BackupExportFailure(), stack);
    }
  }

  /// Replaces everything with [document], all or nothing (ARCHITECTURE §11).
  /// The last export date of this device stays; the reminder's "Later" date
  /// becomes now, so it waits after a restore. Any failed write is
  /// [BackupRestoreFailure] (SEM-BACKUP-014); corruption passes through to the
  /// recovery screen.
  /// [finishSetup], for an import from the first setup page: a file that says
  /// setup was never finished must not send the student back to it.
  Future<void> restore(
    BackupDocument document, {
    bool finishSetup = false,
  }) async {
    try {
      await _db.transaction(() => _replace(document, finishSetup));
    } on Object catch (error, stack) {
      if (DbGuard.isCorruption(error)) rethrow;
      Error.throwWithStackTrace(const BackupRestoreFailure(), stack);
    }
  }

  Future<void> _replace(BackupDocument d, bool finishSetup) async {
    // Children first (foreign keys). Soft-deleted rows go too.
    for (final TableInfo<Table, Object?> table in [
      _db.attentionReasons,
      _db.studySessions,
      _db.milestones,
      _db.tasks,
      _db.subjects,
      _db.availability,
      _db.availabilityExceptions,
      _db.estimateCalibration,
    ]) {
      await _db.delete(table).go();
    }
    await _db.batch((batch) {
      batch.insertAll(_db.subjects, [
        for (final s in d.subjects)
          SubjectsCompanion.insert(
            id: s.id,
            name: s.name,
            courseCode: Value(s.courseCode),
            colorIndex: s.colorIndex,
            createdAt: s.createdAt,
            updatedAt: s.updatedAt,
          ),
      ]);
      batch.insertAll(_db.tasks, [
        for (final t in d.tasks)
          TasksCompanion.insert(
            id: t.id,
            subjectId: Value(t.subjectId),
            title: t.title,
            description: Value(t.description),
            type: t.type,
            deadlineDate: t.deadlineDate,
            deadlineMinute: t.deadlineMinute,
            estimatedMinutes: t.estimatedMinutes,
            priority: Value(t.priority),
            gradeWeightPct: Value(t.gradeWeightPct),
            status: Value(t.status),
            completedAt: Value(t.completedAt),
            createdAt: t.createdAt,
            updatedAt: t.updatedAt,
          ),
      ]);
      batch.insertAll(_db.milestones, [
        for (final m in d.milestones)
          MilestonesCompanion.insert(
            id: m.id,
            taskId: m.taskId,
            title: m.title,
            isCompleted: Value(m.isCompleted),
            sortOrder: m.sortOrder,
            createdAt: m.createdAt,
            updatedAt: m.updatedAt,
          ),
      ]);
      batch.insertAll(_db.availability, [
        for (final w in d.windows)
          AvailabilityCompanion.insert(
            id: w.id,
            dayOfWeek: w.dayOfWeek,
            startMinute: w.startMinute,
            endMinute: w.endMinute,
            isEnabled: Value(w.isEnabled),
            createdAt: w.createdAt,
            updatedAt: w.updatedAt,
          ),
      ]);
      batch.insertAll(_db.availabilityExceptions, [
        for (final e in d.busyTimes)
          AvailabilityExceptionsCompanion.insert(
            id: e.id,
            date: e.date,
            startMinute: e.startMinute,
            endMinute: e.endMinute,
            note: Value(e.note),
            createdAt: e.createdAt,
            updatedAt: e.updatedAt,
          ),
      ]);
      batch.insertAll(_db.studySessions, [
        for (final s in d.sessions)
          StudySessionsCompanion.insert(
            id: s.id,
            taskId: s.taskId,
            plannedStart: s.plannedStart,
            plannedEnd: s.plannedEnd,
            status: Value(s.status),
            isPinned: Value(s.isPinned),
            isAdHoc: Value(s.isAdHoc),
            startedAt: Value(s.startedAt),
            endedAt: Value(s.endedAt),
            accumulatedSeconds: Value(s.accumulatedSeconds),
            actualMinutes: Value(s.actualMinutes),
            reasons: Value(s.reasons),
            createdAt: s.createdAt,
            updatedAt: s.updatedAt,
          ),
      ]);
      batch.insertAll(_db.estimateCalibration, [
        for (final c in d.calibration)
          EstimateCalibrationCompanion.insert(
            taskType: c.taskType,
            lastAppliedAt: Value(c.lastAppliedAt),
            dismissedAtQualifyingCount: Value(c.dismissedAtQualifyingCount),
          ),
      ]);
    });
    final s = d.settings;
    final mark = OnboardingMark.decode(s.onboardingCompletedAt);
    final setupDone =
        finishSetup &&
        (mark == OnboardingMark.notStarted || mark == OnboardingMark.started);
    // An upsert, so a missing row is made again; the column not named here
    // (last export) keeps this device's value.
    await _db
        .into(_db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            id: const Value(1),
            preferredSessionMinutes: Value(s.preferredSessionMinutes),
            breakMinutes: Value(s.breakMinutes),
            dailyLimitMinutes: Value(s.dailyLimitMinutes),
            themeMode: Value(s.themeMode),
            notificationsEnabled: Value(s.notificationsEnabled),
            showTaskNamesInNotifications: Value(s.showTaskNamesInNotifications),
            weekStartDay: Value(s.weekStartDay),
            defaultEstimateAssignment: Value(s.defaultEstimateAssignment),
            defaultEstimateProject: Value(s.defaultEstimateProject),
            defaultEstimateQuiz: Value(s.defaultEstimateQuiz),
            defaultEstimateExam: Value(s.defaultEstimateExam),
            defaultEstimateReading: Value(s.defaultEstimateReading),
            defaultEstimateOther: Value(s.defaultEstimateOther),
            significantDiffPct: Value(s.significantDiffPct),
            significantDiffMinutes: Value(s.significantDiffMinutes),
            examRevisionDays: Value(s.examRevisionDays),
            onboardingCompletedAt: Value(
              setupDone
                  ? OnboardingMark.encode(OnboardingMark.done, nowMs(_clock))
                  : s.onboardingCompletedAt,
            ),
            updatedAt: Value(s.updatedAt),
            // Imported tasks keep their old dates: the reminder waits anew.
            backupNudgeDismissedAt: Value(nowMs(_clock)),
          ),
        );
    if (d.planAnsweredAt case final at?) await markAnswered(_db, at);
    // The triggers bump it for most files; a plan or form made before the
    // import must be refused after an empty one too.
    await _db.customUpdate(
      'UPDATE data_version SET value = value + 1 WHERE id = 1',
      updates: {_db.dataVersion},
    );
  }

  /// When the last backup was saved (UTC milliseconds), or null when never.
  Stream<int?> watchLastExport() =>
      (_db.select(_db.settings)..where((s) => s.id.equals(1))).watch().map(
        (rows) => rows.isEmpty ? null : rows.single.lastSuccessfulExportAt,
      );

  /// What the backup reminder on Today reads (and whether there ever was a
  /// task).
  Stream<BackupNudgeFacts> watchNudgeFacts() => _db
      .customSelect(
        // scan:allow-deleted: a deleted task still says when the student
        // started.
        'SELECT '
        '(SELECT last_successful_export_at FROM settings WHERE id = 1) AS e, '
        '(SELECT backup_nudge_dismissed_at FROM settings WHERE id = 1) AS d, '
        '(SELECT MIN(created_at) FROM tasks) AS t',
        readsFrom: {_db.settings, _db.tasks},
      )
      .watchSingle()
      .map(
        (row) => (
          lastExportAt: row.read<int?>('e'),
          dismissedAt: row.read<int?>('d'),
          firstTaskAt: row.read<int?>('t'),
        ),
      );

  /// "Later" on the backup reminder. A fact about this device, like
  /// [markExported].
  Future<void> dismissNudge() => _noteOnDevice(
    SettingsCompanion(backupNudgeDismissedAt: Value(nowMs(_clock))),
  );

  /// Records a saved backup. A fact about this device, not a change to the
  /// semester: `updatedAt` and DataVersion stay.
  Future<void> markExported(int at) =>
      _noteOnDevice(SettingsCompanion(lastSuccessfulExportAt: Value(at)));

  Future<void> _noteOnDevice(SettingsCompanion note) => runWrite(_db, () async {
    final changed = await (_db.update(
      _db.settings,
    )..where((s) => s.id.equals(1))).write(note);
    if (changed == 0) throw const NotFoundFailure();
  });

  /// One transaction, so no write lands between two tables. Deleted rows are
  /// left out, and so is whatever belongs to a deleted task; a task of a
  /// deleted subject has no subject. Rows are ordered by id.
  Future<BackupDocument> read() => _db.transaction(() async {
    final now = nowMs(_clock);
    final subjects = await (_db.selectLive(
      _db.subjects,
    )..orderBy([(s) => OrderingTerm.asc(s.id)])).get();
    final tasks = await (_db.selectLive(
      _db.tasks,
    )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    final milestones = await (_db.selectLive(
      _db.milestones,
    )..orderBy([(m) => OrderingTerm.asc(m.id)])).get();
    final windows = await (_db.selectLive(
      _db.availability,
    )..orderBy([(w) => OrderingTerm.asc(w.id)])).get();
    final busyTimes = await (_db.selectLive(
      _db.availabilityExceptions,
    )..orderBy([(e) => OrderingTerm.asc(e.id)])).get();
    final sessions = await (_db.selectLive(
      _db.studySessions,
    )..orderBy([(s) => OrderingTerm.asc(s.id)])).get();
    final settings = await (_db.select(
      _db.settings,
    )..where((s) => s.id.equals(1))).getSingleOrNull();
    final calibration = await (_db.select(
      _db.estimateCalibration,
    )..orderBy([(c) => OrderingTerm.asc(c.taskType)])).get();

    final subjectIds = {for (final s in subjects) s.id};
    final taskIds = {for (final t in tasks) t.id};
    return BackupDocument(
      exportedAt: now,
      planAnsweredAt: await readAnswered(_db, now),
      subjects: [
        for (final s in subjects)
          (
            id: s.id,
            name: s.name,
            courseCode: s.courseCode,
            colorIndex: s.colorIndex,
            createdAt: s.createdAt,
            updatedAt: s.updatedAt,
          ),
      ],
      tasks: [
        for (final t in tasks)
          (
            id: t.id,
            subjectId: subjectIds.contains(t.subjectId) ? t.subjectId : null,
            title: t.title,
            description: t.description,
            type: t.type,
            deadlineDate: t.deadlineDate,
            deadlineMinute: t.deadlineMinute,
            estimatedMinutes: t.estimatedMinutes,
            priority: t.priority,
            gradeWeightPct: t.gradeWeightPct,
            status: t.status,
            completedAt: t.completedAt,
            createdAt: t.createdAt,
            updatedAt: t.updatedAt,
          ),
      ],
      milestones: [
        for (final m in milestones)
          if (taskIds.contains(m.taskId))
            (
              id: m.id,
              taskId: m.taskId,
              title: m.title,
              isCompleted: m.isCompleted,
              sortOrder: m.sortOrder,
              createdAt: m.createdAt,
              updatedAt: m.updatedAt,
            ),
      ],
      windows: [
        for (final w in windows)
          (
            id: w.id,
            dayOfWeek: w.dayOfWeek,
            startMinute: w.startMinute,
            endMinute: w.endMinute,
            isEnabled: w.isEnabled,
            createdAt: w.createdAt,
            updatedAt: w.updatedAt,
          ),
      ],
      busyTimes: [
        for (final e in busyTimes)
          (
            id: e.id,
            date: e.date,
            startMinute: e.startMinute,
            endMinute: e.endMinute,
            note: e.note,
            createdAt: e.createdAt,
            updatedAt: e.updatedAt,
          ),
      ],
      sessions: [
        for (final s in sessions)
          if (taskIds.contains(s.taskId)) _session(s, now),
      ],
      settings: _settings(settings, now),
      calibration: [
        for (final c in calibration)
          (
            taskType: c.taskType,
            lastAppliedAt: c.lastAppliedAt,
            dismissedAtQualifyingCount: c.dismissedAtQualifyingCount,
          ),
      ],
    );
  });

  /// A running session is written as paused, with the running segment added to
  /// its studied time.
  BackupSession _session(StudySessionRow s, int now) {
    final running = s.status == SessionStatus.active;
    final actual = s.actualMinutes;
    return (
      id: s.id,
      taskId: s.taskId,
      plannedStart: s.plannedStart,
      plannedEnd: s.plannedEnd,
      status: running ? SessionStatus.paused : s.status,
      isPinned: s.isPinned,
      isAdHoc: s.isAdHoc,
      startedAt: s.startedAt,
      endedAt: s.endedAt,
      // Capped at what an import accepts: a restored session at the maximum
      // still gains time when resumed, and must not block every later export.
      accumulatedSeconds: math.min(
        elapsedSeconds(sessionFromRow(s), now),
        AppLimits.backupMaxSeconds,
      ),
      actualMinutes: actual == null
          ? null
          : math.min(actual, AppLimits.backupMaxMinutes),
      reasons: s.reasons,
      createdAt: s.createdAt,
      updatedAt: s.updatedAt,
    );
  }

  /// The factory values when the row is missing (a damaged restore).
  BackupSettings _settings(SettingsRow? row, int now) {
    if (row == null) return defaultBackupSettings(now);
    return (
      preferredSessionMinutes: row.preferredSessionMinutes,
      breakMinutes: row.breakMinutes,
      dailyLimitMinutes: row.dailyLimitMinutes,
      themeMode: row.themeMode,
      notificationsEnabled: row.notificationsEnabled,
      showTaskNamesInNotifications: row.showTaskNamesInNotifications,
      weekStartDay: row.weekStartDay,
      defaultEstimateAssignment: row.defaultEstimateAssignment,
      defaultEstimateProject: row.defaultEstimateProject,
      defaultEstimateQuiz: row.defaultEstimateQuiz,
      defaultEstimateExam: row.defaultEstimateExam,
      defaultEstimateReading: row.defaultEstimateReading,
      defaultEstimateOther: row.defaultEstimateOther,
      significantDiffPct: row.significantDiffPct,
      significantDiffMinutes: row.significantDiffMinutes,
      examRevisionDays: row.examRevisionDays,
      onboardingCompletedAt: row.onboardingCompletedAt,
      updatedAt: row.updatedAt,
    );
  }
}
