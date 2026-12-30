import 'dart:convert';
import 'dart:typed_data';

import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_time.dart';
import '../../planner/domain/scheduling_settings.dart';
import '../../settings/domain/planning_defaults.dart';
import 'backup_document.dart';

// The backup format, version 1 (ARCHITECTURE §11). It is versioned on its own:
// the database schema can change without changing the file.

const backupFormatVersion = 1;

// An id with this value would open the "new task" or "new subject" form
// instead of its row (router.dart).
const _reservedId = 'new';

/// The file bytes for [document]. They are read back with [decodeBackup]
/// first, the check an import makes, so a file that could not be restored is
/// never handed out: [BackupExportFailure] (SEM-BACKUP-020).
Uint8List encodeBackup(BackupDocument document) {
  final bytes = utf8.encode(jsonEncode(_toJson(document)));
  try {
    decodeBackup(bytes);
  } on Failure catch (_, stack) {
    Error.throwWithStackTrace(const BackupExportFailure(), stack);
  }
  return bytes;
}

/// Reads and validates a backup. [bytes] are untrusted: every refusal is a
/// coded [Failure] that carries nothing from the file. Pure and sendable, so an
/// import can run it with `Isolate.run`.
BackupDocument decodeBackup(Uint8List bytes) {
  if (bytes.length > AppLimits.backupMaxBytes) {
    throw const BackupTooLargeFailure();
  }
  final root = _parse(bytes);
  final version = root['schemaVersion'];
  if (version is! int || version < 1) throw const BackupNotBackupFailure();
  if (version > backupFormatVersion) throw BackupNewerFailure(version);

  final row = _Row(root);
  final exportedAt = row.instantOrNull('exportedAt');
  final document = BackupDocument(
    exportedAt: exportedAt,
    planAnsweredAt: row.instantOrNull('planAnsweredAt'),
    subjects: _list(root, 'subjects', _subject),
    tasks: _list(root, 'tasks', _task),
    milestones: _list(root, 'milestones', _milestone),
    windows: _list(root, 'availability', _window),
    busyTimes: _list(root, 'availabilityExceptions', _busyTime),
    sessions: _list(root, 'studySessions', _session),
    settings: _settings(root['settings'], exportedAt ?? 0),
    calibration: root.containsKey('estimateCalibration')
        ? _list(root, 'estimateCalibration', _calibration)
        : const [],
  );
  _checkAcrossRows(document);
  return document;
}

Map<String, Object?> _parse(Uint8List bytes) {
  // A file that starts like one of ours but cannot be read is damaged;
  // anything else is simply not a backup.
  var first = 0;
  if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB) first = 3;
  while (first < bytes.length &&
      const [0x20, 0x09, 0x0A, 0x0D].contains(bytes[first])) {
    first++;
  }
  final Failure unreadable = first < bytes.length && bytes[first] == 0x7B
      ? const BackupDamagedFailure()
      : const BackupNotBackupFailure();
  if (_tooDeep(bytes)) throw unreadable;

  final Object? json;
  try {
    // Drops a leading byte order mark.
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    // Never rethrown: its message quotes the file.
    throw unreadable;
  }
  if (json is! Map<String, Object?>) throw const BackupNotBackupFailure();
  return json;
}

/// Whether brackets outside strings nest deeper than any backup does, checked
/// before the parser builds the tree.
bool _tooDeep(Uint8List bytes) {
  var depth = 0;
  var inString = false;
  for (var i = 0; i < bytes.length; i++) {
    final byte = bytes[i];
    if (inString) {
      if (byte == 0x5C) {
        i++;
      } else if (byte == 0x22) {
        inString = false;
      }
    } else if (byte == 0x22) {
      inString = true;
    } else if (byte == 0x5B || byte == 0x7B) {
      if (++depth > AppLimits.backupMaxDepth) return true;
    } else if (byte == 0x5D || byte == 0x7D) {
      depth--;
    }
  }
  return false;
}

List<T> _list<T>(
  Map<String, Object?> root,
  String key,
  T Function(_Row row) read,
) {
  final list = root[key];
  if (list is! List<Object?>) throw const BackupDamagedFailure();
  return [
    for (final item in list)
      read(
        _Row(
          item is Map<String, Object?>
              ? item
              : throw const BackupDamagedFailure(),
        ),
      ),
  ];
}

/// Typed reads of one JSON object. A field with a default may be left out; a
/// field that may not be null is refused when it says null.
extension type _Row(Map<String, Object?> json) {
  static Never _bad() => throw const BackupValueFailure();

  int integer(String key, int min, int max, {int? orElse}) {
    if (orElse != null && !json.containsKey(key)) return orElse;
    final value = json[key];
    if (value is! int || value < min || value > max) _bad();
    return value;
  }

  int? integerOrNull(String key, int min, int max) =>
      json[key] == null ? null : integer(key, min, max);

  int instant(String key, {int? orElse}) => integer(
    key,
    AppLimits.backupMinInstant,
    AppLimits.backupMaxInstant,
    orElse: orElse,
  );

  int? instantOrNull(String key) => integerOrNull(
    key,
    AppLimits.backupMinInstant,
    AppLimits.backupMaxInstant,
  );

  bool flag(String key, {required bool orElse}) {
    if (!json.containsKey(key)) return orElse;
    final value = json[key];
    return value is bool ? value : _bad();
  }

  /// [max] is in code points, like the app's forms. [min] 1 refuses empty text,
  /// and text the database would read as empty (a leading NUL). Half a
  /// surrogate pair is refused: the database would store another character.
  String text(String key, int max, {int min = 1}) {
    final value = json[key];
    if (value is! String) _bad();
    if (min > 0 && (value.isEmpty || value.startsWith('\u0000'))) _bad();
    if (_hasLoneSurrogate(value)) _bad();
    if (textLength(value) > max) throw const BackupTooLongFailure();
    return value;
  }

  String? textOrNull(String key, int max, {int min = 1}) =>
      json[key] == null ? null : text(key, max, min: min);

  String id(String key) {
    final value = text(key, AppLimits.backupIdMax);
    if (value == _reservedId) _bad();
    return value;
  }

  String date(String key) {
    final value = json[key];
    if (value is! String) _bad();
    final year = CivilDate.tryParse(value)?.year;
    if (year == null ||
        year < AppLimits.backupMinYear ||
        year > AppLimits.backupMaxYear) {
      _bad();
    }
    return value;
  }

  T choice<T extends Enum>(String key, List<T> values, {T? orElse}) {
    if (orElse != null && !json.containsKey(key)) return orElse;
    final value = json[key];
    for (final v in values) {
      if (v.name == value) return v;
    }
    _bad();
  }
}

/// Whole pairs read as one code point, so a surrogate left over is a lone one.
bool _hasLoneSurrogate(String text) =>
    text.runes.any((rune) => rune >= 0xD800 && rune <= 0xDFFF);

BackupSubject _subject(_Row r) => (
  id: r.id('id'),
  name: r.text('name', AppLimits.subjectNameMax),
  courseCode: r.textOrNull('courseCode', AppLimits.courseCodeMax),
  colorIndex: r.integer('colorIndex', 0, AppLimits.subjectColors - 1),
  createdAt: r.instant('createdAt'),
  updatedAt: r.instant('updatedAt'),
);

BackupTask _task(_Row r) {
  final status = r.choice(
    'status',
    TaskStatus.values,
    orElse: TaskStatus.incomplete,
  );
  final completedAt = r.instantOrNull('completedAt');
  if ((status == TaskStatus.completed) != (completedAt != null)) {
    throw const BackupValueFailure();
  }
  return (
    id: r.id('id'),
    subjectId: r.json['subjectId'] == null ? null : r.id('subjectId'),
    title: r.text('title', AppLimits.taskTitleMax),
    description: r.textOrNull(
      'description',
      AppLimits.taskDescriptionMax,
      min: 0,
    ),
    type: r.choice('type', TaskType.values),
    deadlineDate: r.date('deadlineDate'),
    deadlineMinute: r.integer('deadlineMinute', 0, AppLimits.lastMinuteOfDay),
    estimatedMinutes: r.integer(
      'estimatedMinutes',
      AppLimits.estimateMinMinutes,
      AppLimits.estimateMaxMinutes,
    ),
    priority: r.choice(
      'priority',
      TaskPriority.values,
      orElse: TaskPriority.medium,
    ),
    gradeWeightPct: r.integerOrNull(
      'gradeWeightPct',
      0,
      AppLimits.gradeWeightMaxPct,
    ),
    status: status,
    completedAt: completedAt,
    createdAt: r.instant('createdAt'),
    updatedAt: r.instant('updatedAt'),
  );
}

BackupMilestone _milestone(_Row r) => (
  id: r.id('id'),
  taskId: r.id('taskId'),
  title: r.text('title', AppLimits.milestoneTitleMax),
  isCompleted: r.flag('isCompleted', orElse: false),
  sortOrder: r.integer('sortOrder', 0, AppLimits.backupMaxCount, orElse: 0),
  createdAt: r.instant('createdAt'),
  updatedAt: r.instant('updatedAt'),
);

/// `startMinute` and `endMinute` of a study or busy time.
(int, int) _range(_Row r) {
  final start = r.integer('startMinute', 0, AppLimits.lastMinuteOfDay);
  final end = r.integer('endMinute', 0, AppLimits.minutesPerDay);
  if (end <= start) throw const BackupStudyTimeFailure();
  return (start, end);
}

BackupWindow _window(_Row r) {
  final (start, end) = _range(r);
  return (
    id: r.id('id'),
    dayOfWeek: r.integer('dayOfWeek', DateTime.monday, DateTime.sunday),
    startMinute: start,
    endMinute: end,
    isEnabled: r.flag('isEnabled', orElse: true),
    createdAt: r.instant('createdAt'),
    updatedAt: r.instant('updatedAt'),
  );
}

BackupBusyTime _busyTime(_Row r) {
  final (start, end) = _range(r);
  return (
    id: r.id('id'),
    date: r.date('date'),
    startMinute: start,
    endMinute: end,
    note: r.textOrNull('note', AppLimits.exceptionNoteMax),
    createdAt: r.instant('createdAt'),
    updatedAt: r.instant('updatedAt'),
  );
}

BackupSession _session(_Row r) {
  final start = r.instant('plannedStart');
  final end = r.instant('plannedEnd');
  final status = r.choice(
    'status',
    SessionStatus.values,
    orElse: SessionStatus.planned,
  );
  final reasons = r.json['reasons'];
  if (end <= start ||
      end - start >
          AppLimits.plannedSessionMaxMinutes * Duration.millisecondsPerMinute ||
      (reasons != null && (reasons is! String || _hasLoneSurrogate(reasons)))) {
    throw const BackupValueFailure();
  }
  return (
    id: r.id('id'),
    taskId: r.id('taskId'),
    plannedStart: start,
    plannedEnd: end,
    // A file never restores a running session (§11).
    status: status == SessionStatus.active ? SessionStatus.paused : status,
    isPinned: r.flag('isPinned', orElse: false),
    isAdHoc: r.flag('isAdHoc', orElse: false),
    startedAt: r.instantOrNull('startedAt'),
    endedAt: r.instantOrNull('endedAt'),
    accumulatedSeconds: r.integer(
      'accumulatedSeconds',
      0,
      AppLimits.backupMaxSeconds,
      orElse: 0,
    ),
    actualMinutes: r.integerOrNull(
      'actualMinutes',
      0,
      AppLimits.backupMaxMinutes,
    ),
    // Unreadable reasons show nothing, so their content is not checked.
    reasons: reasons as String?,
    createdAt: r.instant('createdAt'),
    updatedAt: r.instant('updatedAt'),
  );
}

/// The factory settings, dated [updatedAt].
BackupSettings defaultBackupSettings(int updatedAt) =>
    _settings(null, updatedAt);

/// A setting the file leaves out keeps its factory value.
BackupSettings _settings(Object? json, int updatedAt) {
  if (json != null && json is! Map<String, Object?>) {
    throw const BackupDamagedFailure();
  }
  final r = _Row(json as Map<String, Object?>? ?? const {});
  const scheduling = SchedulingSettings.standard;
  const planning = PlanningDefaults.standard;
  int estimate(String key, TaskType type) => r.integer(
    key,
    AppLimits.defaultEstimateMinMinutes,
    AppLimits.defaultEstimateMaxMinutes,
    orElse: planning.estimateFor(type),
  );
  return (
    preferredSessionMinutes: r.integer(
      'preferredSessionMinutes',
      AppLimits.sessionMinMinutes,
      AppLimits.sessionMaxMinutes,
      orElse: scheduling.preferredSessionMinutes,
    ),
    breakMinutes: r.integer(
      'breakMinutes',
      0,
      AppLimits.breakMaxMinutes,
      orElse: scheduling.breakMinutes,
    ),
    dailyLimitMinutes: r.integer(
      'dailyLimitMinutes',
      AppLimits.dailyLimitMinMinutes,
      AppLimits.dailyLimitMaxMinutes,
      orElse: scheduling.dailyLimitMinutes,
    ),
    themeMode: r.choice(
      'themeMode',
      ThemePreference.values,
      orElse: ThemePreference.system,
    ),
    notificationsEnabled: r.flag('notificationsEnabled', orElse: false),
    showTaskNamesInNotifications: r.flag(
      'showTaskNamesInNotifications',
      orElse: true,
    ),
    weekStartDay: r.integer(
      'weekStartDay',
      DateTime.monday,
      DateTime.sunday,
      orElse: planning.weekStartDay,
    ),
    defaultEstimateAssignment: estimate(
      'defaultEstimateAssignment',
      TaskType.assignment,
    ),
    defaultEstimateProject: estimate(
      'defaultEstimateProject',
      TaskType.project,
    ),
    defaultEstimateQuiz: estimate('defaultEstimateQuiz', TaskType.quiz),
    defaultEstimateExam: estimate('defaultEstimateExam', TaskType.exam),
    defaultEstimateReading: estimate(
      'defaultEstimateReading',
      TaskType.reading,
    ),
    defaultEstimateOther: estimate('defaultEstimateOther', TaskType.other),
    significantDiffPct: r.integer(
      'significantDiffPct',
      AppLimits.significantDiffPctMin,
      AppLimits.significantDiffPctMax,
      orElse: planning.significantDiffPct,
    ),
    significantDiffMinutes: r.integer(
      'significantDiffMinutes',
      AppLimits.significantDiffMinutesMin,
      AppLimits.significantDiffMinutesMax,
      orElse: planning.significantDiffMinutes,
    ),
    examRevisionDays: r.integer(
      'examRevisionDays',
      0,
      AppLimits.examRevisionMaxDays,
      orElse: scheduling.examRevisionDays,
    ),
    // An instant, negated for "skipped at" (onboarding.dart).
    onboardingCompletedAt: r.integerOrNull(
      'onboardingCompletedAt',
      -AppLimits.backupMaxInstant,
      AppLimits.backupMaxInstant,
    ),
    updatedAt: r.instant('updatedAt', orElse: updatedAt),
  );
}

BackupCalibration _calibration(_Row r) => (
  taskType: r.choice('taskType', TaskType.values),
  lastAppliedAt: r.instantOrNull('lastAppliedAt'),
  dismissedAtQualifyingCount: r.integerOrNull(
    'dismissedAtQualifyingCount',
    0,
    AppLimits.backupMaxCount,
  ),
);

/// Duplicates, references, the single live session and the study-time rules.
/// Sessions may overlap: the app itself writes overlapping ones (§11).
void _checkAcrossRows(BackupDocument d) {
  Set<T> unique<T>(Iterable<T> keys) {
    final seen = <T>{};
    for (final key in keys) {
      if (!seen.add(key)) throw const BackupDuplicateFailure();
    }
    return seen;
  }

  final subjects = unique(d.subjects.map((s) => s.id));
  final tasks = unique(d.tasks.map((t) => t.id));
  unique(d.milestones.map((m) => m.id));
  unique(d.windows.map((w) => w.id));
  unique(d.busyTimes.map((b) => b.id));
  unique(d.sessions.map((s) => s.id));
  unique(d.calibration.map((c) => c.taskType));

  for (final t in d.tasks) {
    if (t.subjectId != null && !subjects.contains(t.subjectId)) {
      throw const BackupSubjectLinkFailure();
    }
  }
  if (d.sessions.any((s) => !tasks.contains(s.taskId))) {
    throw const BackupSessionLinkFailure();
  }
  if (d.milestones.any((m) => !tasks.contains(m.taskId))) {
    throw const BackupMilestoneLinkFailure();
  }
  if (d.sessions.where((s) => s.status == SessionStatus.paused).length > 1) {
    throw const BackupLiveSessionsFailure();
  }

  // The study times editor's own rules: at most six a day, none overlapping
  // (switched off ones included), touching allowed.
  for (var day = DateTime.monday; day <= DateTime.sunday; day++) {
    final windows = [
      for (final w in d.windows)
        if (w.dayOfWeek == day) w,
    ]..sort((a, b) => a.startMinute.compareTo(b.startMinute));
    if (windows.length > AppLimits.studyWindowsPerDayMax) {
      throw const BackupStudyTimeFailure();
    }
    for (var i = 1; i < windows.length; i++) {
      if (windows[i].startMinute < windows[i - 1].endMinute) {
        throw const BackupStudyTimeFailure();
      }
    }
  }
}

Map<String, Object?> _toJson(BackupDocument d) => {
  'schemaVersion': backupFormatVersion,
  'exportedAt': d.exportedAt,
  'planAnsweredAt': d.planAnsweredAt,
  'subjects': [
    for (final s in d.subjects)
      {
        'id': s.id,
        'name': s.name,
        'courseCode': s.courseCode,
        'colorIndex': s.colorIndex,
        'createdAt': s.createdAt,
        'updatedAt': s.updatedAt,
      },
  ],
  'tasks': [
    for (final t in d.tasks)
      {
        'id': t.id,
        'subjectId': t.subjectId,
        'title': t.title,
        'description': t.description,
        'type': t.type.name,
        'deadlineDate': t.deadlineDate,
        'deadlineMinute': t.deadlineMinute,
        'estimatedMinutes': t.estimatedMinutes,
        'priority': t.priority.name,
        'gradeWeightPct': t.gradeWeightPct,
        'status': t.status.name,
        'completedAt': t.completedAt,
        'createdAt': t.createdAt,
        'updatedAt': t.updatedAt,
      },
  ],
  'milestones': [
    for (final m in d.milestones)
      {
        'id': m.id,
        'taskId': m.taskId,
        'title': m.title,
        'isCompleted': m.isCompleted,
        'sortOrder': m.sortOrder,
        'createdAt': m.createdAt,
        'updatedAt': m.updatedAt,
      },
  ],
  'availability': [
    for (final w in d.windows)
      {
        'id': w.id,
        'dayOfWeek': w.dayOfWeek,
        'startMinute': w.startMinute,
        'endMinute': w.endMinute,
        'isEnabled': w.isEnabled,
        'createdAt': w.createdAt,
        'updatedAt': w.updatedAt,
      },
  ],
  'availabilityExceptions': [
    for (final b in d.busyTimes)
      {
        'id': b.id,
        'date': b.date,
        'startMinute': b.startMinute,
        'endMinute': b.endMinute,
        'note': b.note,
        'createdAt': b.createdAt,
        'updatedAt': b.updatedAt,
      },
  ],
  'studySessions': [
    for (final s in d.sessions)
      {
        'id': s.id,
        'taskId': s.taskId,
        'plannedStart': s.plannedStart,
        'plannedEnd': s.plannedEnd,
        'status': s.status.name,
        'isPinned': s.isPinned,
        'isAdHoc': s.isAdHoc,
        'startedAt': s.startedAt,
        'endedAt': s.endedAt,
        'accumulatedSeconds': s.accumulatedSeconds,
        'actualMinutes': s.actualMinutes,
        'reasons': s.reasons,
        'createdAt': s.createdAt,
        'updatedAt': s.updatedAt,
      },
  ],
  'settings': {
    'preferredSessionMinutes': d.settings.preferredSessionMinutes,
    'breakMinutes': d.settings.breakMinutes,
    'dailyLimitMinutes': d.settings.dailyLimitMinutes,
    'themeMode': d.settings.themeMode.name,
    'notificationsEnabled': d.settings.notificationsEnabled,
    'showTaskNamesInNotifications': d.settings.showTaskNamesInNotifications,
    'weekStartDay': d.settings.weekStartDay,
    'defaultEstimateAssignment': d.settings.defaultEstimateAssignment,
    'defaultEstimateProject': d.settings.defaultEstimateProject,
    'defaultEstimateQuiz': d.settings.defaultEstimateQuiz,
    'defaultEstimateExam': d.settings.defaultEstimateExam,
    'defaultEstimateReading': d.settings.defaultEstimateReading,
    'defaultEstimateOther': d.settings.defaultEstimateOther,
    'significantDiffPct': d.settings.significantDiffPct,
    'significantDiffMinutes': d.settings.significantDiffMinutes,
    'examRevisionDays': d.settings.examRevisionDays,
    'onboardingCompletedAt': d.settings.onboardingCompletedAt,
    'updatedAt': d.settings.updatedAt,
  },
  'estimateCalibration': [
    for (final c in d.calibration)
      {
        'taskType': c.taskType.name,
        'lastAppliedAt': c.lastAppliedAt,
        'dismissedAtQualifyingCount': c.dismissedAtQualifyingCount,
      },
  ],
};
