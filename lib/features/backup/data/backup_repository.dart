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
import '../../planner/data/attention_store.dart';
import '../../sessions/data/study_session_repository.dart';
import '../../sessions/domain/session_timing.dart';
import '../domain/backup_codec.dart';
import '../domain/backup_document.dart';

/// Turns a document into the file bytes. [BackupRepository] takes one so a
/// test can swap it; production uses [encodeBackupInIsolate].
typedef BackupEncoder = Future<Uint8List> Function(BackupDocument document);

/// [encodeBackup] in a short-lived isolate: a large semester is encoded and
/// read back without freezing the screen.
Future<Uint8List> encodeBackupInIsolate(BackupDocument document) =>
    Isolate.run(() => encodeBackup(document));

/// Reads everything a backup holds (ARCHITECTURE §11), and notes on this device
/// when one was saved.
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

  /// When the last backup was saved (UTC milliseconds), or null when never.
  Stream<int?> watchLastExport() =>
      (_db.select(_db.settings)..where((s) => s.id.equals(1))).watch().map(
        (rows) => rows.isEmpty ? null : rows.single.lastSuccessfulExportAt,
      );

  /// Records a saved backup. A fact about this device, not a change to the
  /// semester: `updatedAt` and DataVersion stay.
  Future<void> markExported(int at) => runWrite(_db, () async {
    final changed =
        await (_db.update(_db.settings)..where((s) => s.id.equals(1))).write(
          SettingsCompanion(lastSuccessfulExportAt: Value(at)),
        );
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
