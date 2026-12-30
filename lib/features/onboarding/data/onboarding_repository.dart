import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/errors/failure.dart';
import '../../availability/data/availability_repository.dart';
import '../../planner/domain/scheduling_settings.dart';
import '../domain/onboarding.dart';

/// First-run onboarding writes (UX_FLOWS §2). Every method that writes runs in
/// one transaction and checks the stored [OnboardingMark] inside it, so a
/// double tap, Back and a restart can never write a second time.
class OnboardingRepository {
  OnboardingRepository(
    this._db, {
    required this._clock,
    required this._availability,
  });

  final AppDatabase _db;
  final Clock _clock;
  final AvailabilityRepository _availability;

  SimpleSelectStatement<$SettingsTable, SettingsRow> _row() =>
      _db.select(_db.settings)..where((s) => s.id.equals(1));

  /// The stored mark. A missing settings row (a damaged restore) reads as
  /// done, so it never traps the student in onboarding; the writes below
  /// refuse it instead ([_stored]).
  Future<OnboardingMark> mark() async => await _stored() ?? OnboardingMark.done;

  Future<OnboardingMark?> _stored() async {
    final rows = await _row().get();
    return rows.isEmpty
        ? null
        : OnboardingMark.decode(rows.single.onboardingCompletedAt);
  }

  Future<OnboardingMark> _required() async =>
      await _stored() ?? (throw const NotFoundFailure());

  /// Emits again whenever the settings row changes.
  Stream<OnboardingMark> watchMark() => _row().watch().map(
    (rows) => rows.isEmpty
        ? OnboardingMark.done
        : OnboardingMark.decode(rows.single.onboardingCompletedAt),
  );

  /// Whether the install holds anything the student made, deleted rows
  /// included: a student who emptied the app is still not a first run.
  Future<bool> hasData() async {
    final row = await _db
        .customSelect(
          // scan:allow-deleted: a deleted row still means the student has
          // used the app.
          'SELECT '
          'EXISTS (SELECT 1 FROM availability) '
          'OR EXISTS (SELECT 1 FROM availability_exceptions) '
          'OR EXISTS (SELECT 1 FROM subjects) '
          'OR EXISTS (SELECT 1 FROM tasks) '
          'OR EXISTS (SELECT 1 FROM study_sessions) AS has_data',
        )
        .getSingle();
    return row.read<bool>('has_data');
  }

  /// Whether onboarding opens at start. A missing settings row (a damaged
  /// restore) never traps the student in onboarding.
  Future<bool> needed() async =>
      onboardingNeeded(await mark(), hasData: await hasData());

  /// Marks onboarding as started. Writes only while nothing was recorded.
  Future<void> begin() => _write(() async {
    if (await _required() != OnboardingMark.notStarted) return;
    await _setMark(OnboardingMark.started);
  });

  /// Gives the chosen presets' days exactly their windows. Choosing again
  /// writes nothing new.
  Future<void> applyPresets(Set<StudyPreset> presets) => _write(() async {
    if (presets.isEmpty) return;
    await _availability.setDays(StudyPreset.daysOf(presets));
  });

  /// "Skip for now": Monday to Friday 18:00 to 21:00 when the student has no
  /// study times yet (times they set are kept), and the skipped mark. A second
  /// call, after the mark is set, writes nothing.
  Future<void> skip() => _write(() async {
    final current = await _required();
    if (current == OnboardingMark.skipped || current == OnboardingMark.done) {
      return;
    }
    if ((await _availability.windows()).isEmpty) {
      await _availability.setDays(
        StudyPreset.daysOf([StudyPreset.skipDefault]),
      );
    }
    await _setMark(OnboardingMark.skipped);
  });

  /// Saves the planning choices and marks onboarding done, all or nothing. A
  /// second call, after the mark is set, writes nothing. Refused with
  /// SEM-DATA-001 for a value outside its range.
  Future<void> finish(SchedulingSettings choices, ThemePreference theme) async {
    final issues = choices.validate();
    if (issues.isNotEmpty) throw InvalidInputFailure(issues);
    await _write(() async {
      if (await _required() == OnboardingMark.done) return;
      await _setMark(
        OnboardingMark.done,
        extra: SettingsCompanion(
          preferredSessionMinutes: Value(choices.preferredSessionMinutes),
          breakMinutes: Value(choices.breakMinutes),
          dailyLimitMinutes: Value(choices.dailyLimitMinutes),
          themeMode: Value(theme),
        ),
      );
    });
  }

  /// Using "Edit study times" on Today ends the skipped state, so the link
  /// goes away for good.
  Future<void> acknowledgeSkip() => _write(() async {
    if (await _required() == OnboardingMark.skipped) {
      await _setMark(OnboardingMark.done);
    }
  });

  Future<void> _write(Future<void> Function() body) => runWrite(_db, body);

  Future<void> _setMark(OnboardingMark mark, {SettingsCompanion? extra}) async {
    final now = nowMs(_clock);
    final changed =
        await (_db.update(_db.settings)..where((s) => s.id.equals(1))).write(
          (extra ?? const SettingsCompanion()).copyWith(
            onboardingCompletedAt: Value(OnboardingMark.encode(mark, now)),
            updatedAt: Value(now),
          ),
        );
    if (changed == 0) throw const NotFoundFailure();
  }
}
