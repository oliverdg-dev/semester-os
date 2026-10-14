import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/domain/undo_token.dart';
import '../../../core/domain/validation.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/civil_time.dart';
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

  Future<StudyWindow> addWindow(StudyWindowInput input) async {
    _requireValid(input.validate());
    return runWrite(_db, () async {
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
    });
  }

  Future<StudyWindow> updateWindow(String id, StudyWindowInput input) async {
    _requireValid(input.validate());
    return runWrite(_db, () async {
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
      return _window(changed.single);
    });
  }

  /// Soft-deletes the window. The token restores it (and only it).
  Future<UndoToken> deleteWindow(String id) async {
    await runWrite(_db, () async {
      final now = nowMs(_clock);
      final changed =
          await (_db.update(
            _db.availability,
          )..where((w) => w.id.equals(id) & w.deletedAt.isNull())).write(
            AvailabilityCompanion(deletedAt: Value(now), updatedAt: Value(now)),
          );
      if (changed == 0) throw const NotFoundFailure();
    });
    return UndoToken(
      'Study time deleted',
      () => runWrite(_db, () async {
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
    return runWrite(_db, () async {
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
    return runWrite(_db, () async {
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
    await runWrite(_db, () async {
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
      () => runWrite(_db, () async {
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
