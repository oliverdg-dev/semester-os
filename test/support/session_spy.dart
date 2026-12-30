import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import 'plan_harness.dart';

/// A session repository that records the writes it is asked for and can fail
/// them, so a double tap and a failing action show in what was written.
class SessionSpy extends StudySessionRepository {
  SessionSpy(PlanHarness h) : super(h.db, clock: h.clock);

  final calls = <String>[];
  bool failPin = false;
  bool failRemove = false;
  bool failEdit = false;

  int count(String name) => calls.where((c) => c == name).length;

  @override
  Future<StudySession> setPinned(String id, bool pinned) {
    calls.add('setPinned');
    if (failPin) throw const DatabaseWriteFailure();
    return super.setPinned(id, pinned);
  }

  @override
  Future<StudySession> remove(String id) {
    calls.add('remove');
    if (failRemove) throw const DatabaseWriteFailure();
    return super.remove(id);
  }

  @override
  Future<StudySession> updateTime(
    String id, {
    required DateTime start,
    required DateTime end,
  }) {
    calls.add('updateTime');
    if (failEdit) throw const DatabaseWriteFailure();
    return super.updateTime(id, start: start, end: end);
  }

  @override
  Future<StudySession> skip(
    String id, {
    int actualMinutes = 0,
    EffortJudged? onEffort,
  }) {
    calls.add('skip');
    return super.skip(id, actualMinutes: actualMinutes, onEffort: onEffort);
  }

  Override get asOverride =>
      studySessionRepositoryProvider.overrideWithValue(this);
}
