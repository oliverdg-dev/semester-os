import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/domain/undo_token.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_time.dart';
import '../../onboarding/domain/onboarding.dart';
import '../../planner/data/attention_store.dart';
import '../../planner/domain/plan_attention.dart';
import '../../sessions/data/study_session_repository.dart';
import '../domain/availability.dart';

/// Reads and writes study times (weekly windows) and busy times (one-off
/// exceptions). Every read hides soft-deleted rows; every write runs in one
/// transaction and fails with a coded [Failure]. Any change bumps DataVersion
/// through the schema triggers, so an open proposal goes stale.
class AvailabilityRepository {
  AvailabilityRepository(this._db, {required this._clock, IdGenerator? ids})
    : _ids = ids ?? newId;

  final AppDatabase _db;
  final Clock _clock;
  final IdGenerator _ids;

  /// Any change to the study times ends the "Skip for now" state of
  /// onboarding (its "Edit study times" link): the mark becomes done, inside
  /// the caller's transaction. Does nothing unless onboarding was skipped.
  Future<void> _endSkip() async {
    final now = nowMs(_clock);
    await (_db.update(_db.settings)..where(
          (s) => s.id.equals(1) & s.onboardingCompletedAt.isSmallerThanValue(0),
        ))
        .write(
          SettingsCompanion(
            onboardingCompletedAt: Value(
              OnboardingMark.encode(OnboardingMark.done, now),
            ),
            updatedAt: Value(now),
          ),
        );
  }

  /// One transaction. When what the planner reads from study times or busy
  /// times changed and a plan exists ([planExists]), the reason is recorded in
  /// it.
  Future<T> _write<T>(Future<T> Function() body) => runWrite(_db, () async {
    final oldWindows = windowFingerprint(await windows());
    final oldBusy = busyFingerprint(await busyTimes());
    final result = await body();
    final changed = [
      if (!_same(oldWindows, windowFingerprint(await windows())))
        const AttentionReason(AttentionKind.availabilityChanged),
      if (!_same(oldBusy, busyFingerprint(await busyTimes())))
        const AttentionReason(AttentionKind.busyTimeChanged),
    ];
    if (changed.isNotEmpty) {
      final sessions = await StudySessionRepository(
        _db,
        clock: _clock,
      ).listAll();
      if (planExists(sessions, nowMs(_clock))) {
        await recordAttention(_db, changed);
      }
    }
    return result;
  });

  bool _same(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  // Study windows ---------------------------------------------------------

  /// Live windows by weekday, then start.
  Future<List<StudyWindow>> windows() async => [
    for (final r in await _windowQuery().get()) _window(r),
  ];

  Stream<List<StudyWindow>> watchWindows() =>
      _windowQuery().watch().map((rows) => [for (final r in rows) _window(r)]);

  SimpleSelectStatement<$AvailabilityTable, AvailabilityRow> _windowQuery() =>
      _db.selectLive(_db.availability)..orderBy([
        (w) => OrderingTerm.asc(w.dayOfWeek),
        (w) => OrderingTerm.asc(w.startMinute),
        (w) => OrderingTerm.asc(w.endMinute),
        (w) => OrderingTerm.asc(w.id),
      ]);

  /// Adds a window. Refused (SEM-DATA-001) when it is too short, overlaps
  /// another window of the day, or the day already holds the most allowed.
  Future<StudyWindow> addWindow(StudyWindowInput input) async {
    _requireValid(input.validate());
    return _write(() async {
      _requireValid(input.conflictsWith(await windows()));
      final added = await insertWindowInTransaction(input);
      await _endSkip();
      return added;
    });
  }

  /// Inserts one window row inside the caller's transaction. A seam for the
  /// tests that fail a copy half way.
  Future<StudyWindow> insertWindowInTransaction(StudyWindowInput input) async {
    final now = nowMs(_clock);
    final row = await _db
        .into(_db.availability)
        .insertReturning(
          AvailabilityCompanion.insert(
            id: _ids(),
            dayOfWeek: input.dayOfWeek,
            startMinute: input.startMinute,
            endMinute: input.endMinute,
            isEnabled: Value(input.isEnabled),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return _window(row);
  }

  Future<StudyWindow> updateWindow(String id, StudyWindowInput input) async {
    _requireValid(input.validate());
    return _write(() async {
      _requireValid(input.conflictsWith(await windows(), exceptId: id));
      final changed =
          await (_db.update(_db.availability)
                ..where((w) => w.id.equals(id) & w.deletedAt.isNull()))
              .writeReturning(
                AvailabilityCompanion(
                  dayOfWeek: Value(input.dayOfWeek),
                  startMinute: Value(input.startMinute),
                  endMinute: Value(input.endMinute),
                  isEnabled: Value(input.isEnabled),
                  updatedAt: Value(nowMs(_clock)),
                ),
              );
      if (changed.isEmpty) throw const NotFoundFailure();
      await _endSkip();
      return _window(changed.single);
    });
  }

  /// Gives every day of [to] (except [from]) the windows of [from], all or
  /// nothing. A day that already has exactly those windows is left alone; any
  /// other windows of a target day are soft-deleted first. Returns the token
  /// that puts every day back, or null when nothing changed. Refused with
  /// SEM-DATA-001 when [from] has no windows.
  Future<UndoToken?> copyDay({
    required int from,
    required Iterable<int> to,
  }) async {
    final targets = {...to}..remove(from);
    _requireValid([
      for (final d in [from, ...targets])
        if (d < DateTime.monday || d > DateTime.sunday)
          const FieldIssue(
            StudyWindowInput.dayOfWeekField,
            IssueKind.outOfRange,
            limit: DateTime.sunday,
          ),
    ]);
    return _write(() async {
      final all = await windows();
      List<StudyWindow> of(int day) => [
        for (final w in all)
          if (w.dayOfWeek == day) w,
      ];
      final source = of(from);
      if (source.isEmpty) {
        throw const InvalidInputFailure([
          FieldIssue(StudyWindowInput.dayOfWeekField, IssueKind.required),
        ]);
      }
      final removed = <String>[];
      final added = <String>[];
      for (final day in targets) {
        final current = of(day);
        if (sameDayTimes(current, source)) continue;
        removed.addAll([for (final w in current) w.id]);
        for (final w in source) {
          added.add(
            (await insertWindowInTransaction(
              StudyWindowInput(
                dayOfWeek: day,
                startMinute: w.startMinute,
                endMinute: w.endMinute,
                isEnabled: w.isEnabled,
              ),
            )).id,
          );
        }
      }
      if (removed.isEmpty && added.isEmpty) return null;
      await _endSkip();
      final now = nowMs(_clock);
      for (final id in removed) {
        await (_db.update(
          _db.availability,
        )..where((w) => w.id.equals(id))).write(
          AvailabilityCompanion(deletedAt: Value(now), updatedAt: Value(now)),
        );
      }
      return UndoToken(
        'Study times copied',
        () => _write(() async {
          await _endSkip();
          final undoneAt = nowMs(_clock);
          for (final id in added) {
            await (_db.update(
              _db.availability,
            )..where((w) => w.id.equals(id))).write(
              AvailabilityCompanion(
                deletedAt: Value(undoneAt),
                updatedAt: Value(undoneAt),
              ),
            );
          }
          for (final id in removed) {
            await (_db.update(
              _db.availability,
            )..where((w) => w.id.equals(id))).write(
              AvailabilityCompanion(
                deletedAt: const Value(null),
                updatedAt: Value(undoneAt),
              ),
            );
          }
        }),
      );
    });
  }

  /// Gives each day of [days] exactly the given ranges, all or nothing: a day
  /// that already holds exactly those times is left alone, any other times of
  /// the day are soft-deleted first. Every range is checked like the editor
  /// checks it (length, overlap, at most 6 a day). Returns whether anything
  /// changed, so a second call with the same input writes nothing.
  Future<bool> setDays(Map<int, List<MinuteRange>> days) async {
    final inputs = <int, List<StudyWindowInput>>{};
    final issues = <FieldIssue>[];
    for (final MapEntry(key: day, value: ranges) in days.entries) {
      final list = inputs[day] = [];
      final built = <StudyWindow>[];
      for (final r in ranges) {
        final input = StudyWindowInput(
          dayOfWeek: day,
          startMinute: r.startMinute,
          endMinute: r.endMinute,
        );
        issues
          ..addAll(input.validate())
          ..addAll(input.conflictsWith(built));
        list.add(input);
        built.add(_planned(input));
      }
    }
    _requireValid(issues);
    return _write(() async {
      final all = await windows();
      var changed = false;
      final now = nowMs(_clock);
      for (final MapEntry(key: day, value: wanted) in inputs.entries) {
        final current = [
          for (final w in all)
            if (w.dayOfWeek == day) w,
        ];
        if (sameDayTimes(current, [for (final i in wanted) _planned(i)])) {
          continue;
        }
        changed = true;
        for (final w in current) {
          await (_db.update(
            _db.availability,
          )..where((t) => t.id.equals(w.id))).write(
            AvailabilityCompanion(deletedAt: Value(now), updatedAt: Value(now)),
          );
        }
        for (final input in wanted) {
          await insertWindowInTransaction(input);
        }
      }
      if (changed) await _endSkip();
      return changed;
    });
  }

  /// A window as [input] would store it, for comparing and overlap checks.
  StudyWindow _planned(StudyWindowInput input) => StudyWindow(
    id: '',
    dayOfWeek: input.dayOfWeek,
    startMinute: input.startMinute,
    endMinute: input.endMinute,
    isEnabled: input.isEnabled,
    createdAt: _clock.now(),
    updatedAt: _clock.now(),
  );

  /// Soft-deletes the window. The token restores it (and only it), unless the
  /// day has changed so that it would now overlap another window.
  Future<UndoToken> deleteWindow(String id) async {
    late final StudyWindowInput gone;
    await _write(() async {
      final w = (await windows()).where((w) => w.id == id).firstOrNull;
      if (w == null) throw const NotFoundFailure();
      gone = StudyWindowInput(
        dayOfWeek: w.dayOfWeek,
        startMinute: w.startMinute,
        endMinute: w.endMinute,
        isEnabled: w.isEnabled,
      );
      final now = nowMs(_clock);
      await (_db.update(
        _db.availability,
      )..where((w) => w.id.equals(id) & w.deletedAt.isNull())).write(
        AvailabilityCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      await _endSkip();
    });
    return UndoToken(
      'Study time deleted',
      () => _write(() async {
        final issues = gone.conflictsWith(await windows());
        if (issues.isNotEmpty) {
          throw InvalidInputFailure(issues, message: undoOverlapMessage);
        }
        await _endSkip();
        await (_db.update(
          _db.availability,
        )..where((w) => w.id.equals(id) & w.deletedAt.isNotNull())).write(
          AvailabilityCompanion(
            deletedAt: const Value(null),
            updatedAt: Value(nowMs(_clock)),
          ),
        );
      }),
    );
  }

  // Busy times ------------------------------------------------------------

  /// Live busy times by date, then start.
  Future<List<BusyTime>> busyTimes() async => [
    for (final r in await _busyQuery().get()) _busy(r),
  ];

  Stream<List<BusyTime>> watchBusyTimes() =>
      _busyQuery().watch().map((rows) => [for (final r in rows) _busy(r)]);

  SimpleSelectStatement<$AvailabilityExceptionsTable, AvailabilityExceptionRow>
  _busyQuery() => _db.selectLive(_db.availabilityExceptions)
    ..orderBy([
      (e) => OrderingTerm.asc(e.date),
      (e) => OrderingTerm.asc(e.startMinute),
      (e) => OrderingTerm.asc(e.endMinute),
      (e) => OrderingTerm.asc(e.id),
    ]);

  Future<BusyTime> addBusyTime(BusyTimeInput input) async {
    _requireValid(input.validate());
    return _write(() async {
      final now = nowMs(_clock);
      final row = await _db
          .into(_db.availabilityExceptions)
          .insertReturning(
            AvailabilityExceptionsCompanion.insert(
              id: _ids(),
              date: input.date.toIso(),
              startMinute: input.startMinute,
              endMinute: input.endMinute,
              note: Value(input.cleanNote),
              createdAt: now,
              updatedAt: now,
            ),
          );
      return _busy(row);
    });
  }

  Future<BusyTime> updateBusyTime(String id, BusyTimeInput input) async {
    _requireValid(input.validate());
    return _write(() async {
      final changed =
          await (_db.update(_db.availabilityExceptions)
                ..where((e) => e.id.equals(id) & e.deletedAt.isNull()))
              .writeReturning(
                AvailabilityExceptionsCompanion(
                  date: Value(input.date.toIso()),
                  startMinute: Value(input.startMinute),
                  endMinute: Value(input.endMinute),
                  note: Value(input.cleanNote),
                  updatedAt: Value(nowMs(_clock)),
                ),
              );
      if (changed.isEmpty) throw const NotFoundFailure();
      return _busy(changed.single);
    });
  }

  /// Soft-deletes the busy time. The token restores it (and only it).
  Future<UndoToken> deleteBusyTime(String id) async {
    await _write(() async {
      final now = nowMs(_clock);
      final changed =
          await (_db.update(
            _db.availabilityExceptions,
          )..where((e) => e.id.equals(id) & e.deletedAt.isNull())).write(
            AvailabilityExceptionsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      if (changed == 0) throw const NotFoundFailure();
    });
    return UndoToken(
      'Busy time deleted',
      () => _write(() async {
        await (_db.update(
          _db.availabilityExceptions,
        )..where((e) => e.id.equals(id) & e.deletedAt.isNotNull())).write(
          AvailabilityExceptionsCompanion(
            deletedAt: const Value(null),
            updatedAt: Value(nowMs(_clock)),
          ),
        );
      }),
    );
  }

  /// What Undo of a delete says when another study time took its place.
  static const undoOverlapMessage =
      "That study time can't come back: it now overlaps another one.";

  void _requireValid(List<FieldIssue> issues) {
    if (issues.isNotEmpty) throw InvalidInputFailure(issues);
  }
}

StudyWindow _window(AvailabilityRow row) => StudyWindow(
  id: row.id,
  dayOfWeek: row.dayOfWeek,
  startMinute: row.startMinute,
  endMinute: row.endMinute,
  isEnabled: row.isEnabled,
  createdAt: fromEpochMs(row.createdAt),
  updatedAt: fromEpochMs(row.updatedAt),
);

BusyTime _busy(AvailabilityExceptionRow row) => BusyTime(
  id: row.id,
  date: CivilDate.parse(row.date),
  startMinute: row.startMinute,
  endMinute: row.endMinute,
  note: row.note,
  createdAt: fromEpochMs(row.createdAt),
  updatedAt: fromEpochMs(row.updatedAt),
);
