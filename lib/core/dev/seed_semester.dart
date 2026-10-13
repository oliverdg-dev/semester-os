import 'package:drift/drift.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../database/app_database.dart';
import '../domain/statuses.dart';

/// A small, fully deterministic sample semester: four subjects, twelve open and
/// completed tasks of every type and priority, one deleted task, milestones and
/// study sessions with recorded time. Fixed ids and a fixed "now", so a number
/// asserted in a test is the number the Developer menu shows.
///
/// The test fixture `test/fixtures/seed_semester.dart` re-exports this file and
/// adds the literal expectations tests assert against. It lives in `lib/`
/// because the debug-only Developer menu (Settings > Developer, UX_FLOWS §14)
/// must load the same data and the app cannot import from `test/`; nothing in a
/// release build references it.
abstract final class SeedSemester {
  /// "Now" of the seed: Monday 12 October 2026, 09:00 in Asia/Manila (01:00 UTC).
  static final DateTime now = DateTime.utc(2026, 10, 12, 1);

  // Subject ids.
  static const calculus = '5eed0001-0000-4000-8000-000000000001';
  static const psychology = '5eed0001-0000-4000-8000-000000000002';
  static const software = '5eed0001-0000-4000-8000-000000000003';
  static const writing = '5eed0001-0000-4000-8000-000000000004';

  // Task ids.
  static const problemSet5 = '5eed0002-0000-4000-8000-000000000001';
  static const midterm = '5eed0002-0000-4000-8000-000000000002';
  static const problemSet4 = '5eed0002-0000-4000-8000-000000000003';
  static const readChapters = '5eed0002-0000-4000-8000-000000000004';
  static const memoryQuiz = '5eed0002-0000-4000-8000-000000000005';
  static const researchSummary = '5eed0002-0000-4000-8000-000000000006';
  static const sleepReading = '5eed0002-0000-4000-8000-000000000007';
  static const teamProject = '5eed0002-0000-4000-8000-000000000008';
  static const designDoc = '5eed0002-0000-4000-8000-000000000009';
  static const reviewQuiz = '5eed0002-0000-4000-8000-000000000010';
  static const essayDraft = '5eed0002-0000-4000-8000-000000000011';
  static const libraryCard = '5eed0002-0000-4000-8000-000000000012';

  /// Deleted before the seed's "now" (a soft-deleted tombstone).
  static const oldLabReport = '5eed0002-0000-4000-8000-000000000013';

  /// Inserts the whole semester. Expects a freshly created database (the
  /// Developer menu resets it first); loading twice fails on the primary keys
  /// and changes nothing.
  static Future<void> load(AppDatabase db) => db.transaction(() async {
    final at = _ms(now);
    final oldDelete = _ms(DateTime.utc(2026, 10, 10, 2));

    Future<void> subject(String id, String name, String code, int color) => db
        .into(db.subjects)
        .insert(
          SubjectsCompanion.insert(
            id: id,
            name: name,
            courseCode: Value(code),
            colorIndex: color,
            createdAt: at,
            updatedAt: at,
          ),
        );
    await subject(calculus, 'Calculus II', 'MATH 201', 0);
    await subject(psychology, 'Intro to Psychology', 'PSY 101', 1);
    await subject(software, 'Software Engineering', 'CS 340', 2);
    await subject(writing, 'Academic Writing', 'ENG 110', 3);

    Future<void> task(
      String id,
      String? subjectId,
      String title,
      TaskType type,
      String date,
      int estimate, {
      int minute = 1439,
      TaskPriority priority = TaskPriority.medium,
      int? gradeWeight,
      DateTime? completedAt,
      DateTime? deletedAt,
      String? description,
    }) => db
        .into(db.tasks)
        .insert(
          TasksCompanion.insert(
            id: id,
            subjectId: Value(subjectId),
            title: title,
            description: Value(description),
            type: type,
            deadlineDate: date,
            deadlineMinute: minute,
            estimatedMinutes: estimate,
            priority: Value(priority),
            gradeWeightPct: Value(gradeWeight),
            status: Value(
              completedAt == null
                  ? TaskStatus.incomplete
                  : TaskStatus.completed,
            ),
            completedAt: Value(completedAt == null ? null : _ms(completedAt)),
            createdAt: at,
            updatedAt: at,
            deletedAt: Value(deletedAt == null ? null : _ms(deletedAt)),
          ),
        );

    await task(
      problemSet5,
      calculus,
      'Problem set 5',
      TaskType.assignment,
      '2026-10-14',
      120,
      priority: TaskPriority.high,
    );
    await task(
      midterm,
      calculus,
      'Midterm exam',
      TaskType.exam,
      '2026-10-21',
      240,
      minute: 540,
      priority: TaskPriority.high,
      gradeWeight: 30,
      description: 'Chapters 1 to 7. Closed book.',
    );
    await task(
      problemSet4,
      calculus,
      'Problem set 4',
      TaskType.assignment,
      '2026-10-07',
      120,
      completedAt: DateTime.utc(2026, 10, 6, 12),
    );
    await task(
      readChapters,
      psychology,
      'Read chapters 5 and 6',
      TaskType.reading,
      '2026-10-15',
      60,
      priority: TaskPriority.low,
    );
    await task(
      memoryQuiz,
      psychology,
      'Memory quiz',
      TaskType.quiz,
      '2026-10-16',
      90,
    );
    await task(
      researchSummary,
      psychology,
      'Research summary',
      TaskType.assignment,
      '2026-10-23',
      120,
    );
    await task(
      sleepReading,
      psychology,
      'Sleep study reading',
      TaskType.reading,
      '2026-10-05',
      60,
      priority: TaskPriority.low,
      completedAt: DateTime.utc(2026, 10, 4, 14),
    );
    await task(
      teamProject,
      software,
      'Team project',
      TaskType.project,
      '2026-11-20',
      360,
      priority: TaskPriority.high,
      gradeWeight: 25,
    );
    await task(
      designDoc,
      software,
      'Design document',
      TaskType.assignment,
      '2026-10-28',
      120,
    );
    await task(
      reviewQuiz,
      software,
      'Code review quiz',
      TaskType.quiz,
      '2026-10-09',
      90,
      priority: TaskPriority.low,
      completedAt: DateTime.utc(2026, 10, 8, 10),
    );
    await task(
      essayDraft,
      writing,
      'Essay draft',
      TaskType.assignment,
      '2026-10-30',
      180,
    );
    await task(
      libraryCard,
      null,
      'Renew library card',
      TaskType.other,
      '2026-10-13',
      15,
      priority: TaskPriority.low,
    );
    await task(
      oldLabReport,
      psychology,
      'Old lab report',
      TaskType.assignment,
      '2026-10-02',
      120,
      deletedAt: DateTime.utc(2026, 10, 10, 2),
    );

    Future<void> milestone(
      String id,
      String taskId,
      String title,
      int order, {
      bool done = false,
      bool deleted = false,
    }) => db
        .into(db.milestones)
        .insert(
          MilestonesCompanion.insert(
            id: id,
            taskId: taskId,
            title: title,
            isCompleted: Value(done),
            sortOrder: order,
            createdAt: at,
            updatedAt: at,
            deletedAt: Value(deleted ? oldDelete : null),
          ),
        );
    await milestone(
      '5eed0003-0000-4000-8000-000000000001',
      teamProject,
      'Pick a topic',
      0,
      done: true,
    );
    await milestone(
      '5eed0003-0000-4000-8000-000000000002',
      teamProject,
      'Wireframes',
      1,
      done: true,
    );
    await milestone(
      '5eed0003-0000-4000-8000-000000000003',
      teamProject,
      'Working prototype',
      2,
    );
    await milestone(
      '5eed0003-0000-4000-8000-000000000004',
      teamProject,
      'Demo video',
      3,
    );
    await milestone(
      '5eed0003-0000-4000-8000-000000000005',
      oldLabReport,
      'Collect data',
      0,
      deleted: true,
    );

    Future<void> session(
      String id,
      String taskId,
      DateTime start,
      int minutes, {
      SessionStatus status = SessionStatus.planned,
      int? actualMinutes,
      bool deleted = false,
    }) => db
        .into(db.studySessions)
        .insert(
          StudySessionsCompanion.insert(
            id: id,
            taskId: taskId,
            plannedStart: _ms(start),
            plannedEnd: _ms(start.add(Duration(minutes: minutes))),
            status: Value(status),
            startedAt: Value(
              status == SessionStatus.completed ? _ms(start) : null,
            ),
            endedAt: Value(
              status == SessionStatus.completed ||
                      status == SessionStatus.skipped
                  ? _ms(start.add(Duration(minutes: minutes)))
                  : null,
            ),
            actualMinutes: Value(actualMinutes),
            createdAt: at,
            updatedAt: at,
            deletedAt: Value(deleted ? oldDelete : null),
          ),
        );
    // Completed work on finished tasks: 60 + 45 minutes on Problem set 4,
    // 50 on the sleep reading.
    await session(
      '5eed0004-0000-4000-8000-000000000001',
      problemSet4,
      DateTime.utc(2026, 10, 5, 10),
      60,
      status: SessionStatus.completed,
      actualMinutes: 60,
    );
    await session(
      '5eed0004-0000-4000-8000-000000000002',
      problemSet4,
      DateTime.utc(2026, 10, 6, 10),
      50,
      status: SessionStatus.completed,
      actualMinutes: 45,
    );
    await session(
      '5eed0004-0000-4000-8000-000000000003',
      sleepReading,
      DateTime.utc(2026, 10, 3, 12),
      50,
      status: SessionStatus.completed,
      actualMinutes: 50,
    );
    // A skipped one, and planned ones this week.
    await session(
      '5eed0004-0000-4000-8000-000000000004',
      readChapters,
      DateTime.utc(2026, 10, 9, 12),
      50,
      status: SessionStatus.skipped,
      actualMinutes: 0,
    );
    await session(
      '5eed0004-0000-4000-8000-000000000005',
      problemSet5,
      DateTime.utc(2026, 10, 13, 10),
      60,
    );
    await session(
      '5eed0004-0000-4000-8000-000000000006',
      midterm,
      DateTime.utc(2026, 10, 14, 10),
      60,
    );
    await session(
      '5eed0004-0000-4000-8000-000000000007',
      midterm,
      DateTime.utc(2026, 10, 15, 10),
      60,
    );
    // The deleted task's session, a tombstone with recorded time.
    await session(
      '5eed0004-0000-4000-8000-000000000008',
      oldLabReport,
      DateTime.utc(2026, 10, 1, 10),
      30,
      status: SessionStatus.completed,
      actualMinutes: 30,
      deleted: true,
    );
  });

  static int _ms(DateTime instant) => instant.millisecondsSinceEpoch;
}
