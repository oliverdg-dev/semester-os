import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/backup/domain/backup_codec.dart';
import 'package:semester_os/features/backup/domain/backup_document.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';

/// The hand-written version 1 file, with every optional field left out.
Map<String, dynamic> fixtureJson() =>
    jsonDecode(File('test/fixtures/backup_v1.json').readAsStringSync())
        as Map<String, dynamic>;

/// The fixture after [change].
Map<String, dynamic> changed(void Function(Map<String, dynamic> json) change) {
  final json = fixtureJson();
  change(json);
  return json;
}

/// The row [index] of the table [key].
Map<String, dynamic> rowOf(
  Map<String, dynamic> json,
  String key, [
  int i = 0,
]) => (json[key] as List)[i] as Map<String, dynamic>;

Uint8List textBytes(String text) => utf8.encode(text);

Uint8List jsonBytes(Object? json) => textBytes(jsonEncode(json));

/// The failure [bytes] are refused with; fails the test when they are read.
Failure failureOf(Uint8List bytes) {
  try {
    decodeBackup(bytes);
  } on Failure catch (failure) {
    return failure;
  }
  fail('the backup was accepted');
}

/// Writes [d] into the empty database [db], all or nothing. A stand-in for the
/// import that is not built yet, and its seed.
Future<void> importBackup(AppDatabase db, BackupDocument d) =>
    db.transaction(() async {
      for (final s in d.subjects) {
        await db
            .into(db.subjects)
            .insert(
              SubjectsCompanion.insert(
                id: s.id,
                name: s.name,
                courseCode: Value(s.courseCode),
                colorIndex: s.colorIndex,
                createdAt: s.createdAt,
                updatedAt: s.updatedAt,
              ),
            );
      }
      for (final t in d.tasks) {
        await db
            .into(db.tasks)
            .insert(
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
            );
      }
      for (final m in d.milestones) {
        await db
            .into(db.milestones)
            .insert(
              MilestonesCompanion.insert(
                id: m.id,
                taskId: m.taskId,
                title: m.title,
                isCompleted: Value(m.isCompleted),
                sortOrder: m.sortOrder,
                createdAt: m.createdAt,
                updatedAt: m.updatedAt,
              ),
            );
      }
      for (final w in d.windows) {
        await db
            .into(db.availability)
            .insert(
              AvailabilityCompanion.insert(
                id: w.id,
                dayOfWeek: w.dayOfWeek,
                startMinute: w.startMinute,
                endMinute: w.endMinute,
                isEnabled: Value(w.isEnabled),
                createdAt: w.createdAt,
                updatedAt: w.updatedAt,
              ),
            );
      }
      for (final b in d.busyTimes) {
        await db
            .into(db.availabilityExceptions)
            .insert(
              AvailabilityExceptionsCompanion.insert(
                id: b.id,
                date: b.date,
                startMinute: b.startMinute,
                endMinute: b.endMinute,
                note: Value(b.note),
                createdAt: b.createdAt,
                updatedAt: b.updatedAt,
              ),
            );
      }
      for (final s in d.sessions) {
        await db
            .into(db.studySessions)
            .insert(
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
            );
      }
      final s = d.settings;
      await (db.update(db.settings)..where((r) => r.id.equals(1))).write(
        SettingsCompanion(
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
          onboardingCompletedAt: Value(s.onboardingCompletedAt),
          updatedAt: Value(s.updatedAt),
        ),
      );
      for (final c in d.calibration) {
        await db
            .into(db.estimateCalibration)
            .insert(
              EstimateCalibrationCompanion.insert(
                taskType: c.taskType,
                lastAppliedAt: Value(c.lastAppliedAt),
                dismissedAtQualifyingCount: Value(c.dismissedAtQualifyingCount),
              ),
            );
      }
      await clearAttention(db);
      if (d.planAnsweredAt case final at?) await markAnswered(db, at);
    });
