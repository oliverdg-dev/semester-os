import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/sessions/application/session_providers.dart';
import 'package:semester_os/features/settings/application/settings_providers.dart';
import 'package:semester_os/features/subjects/application/subject_providers.dart';
import 'package:semester_os/features/tasks/application/task_providers.dart';

/// A read that fails until [heal] is called, and counts how often it ran: the
/// number of calls is the number of times the database was asked.
class Flaky {
  Flaky([this.failure = 'unreadable']);

  /// What the read throws (a plain value: the app maps it to SEM-APP-001).
  final Object failure;
  int calls = 0;
  bool failing = true;

  void heal() => failing = false;

  Stream<T> stream<T>(Stream<T> Function() real) {
    calls++;
    return failing ? Stream<T>.error(failure) : real();
  }

  Future<T> future<T>(Future<T> Function() real) {
    calls++;
    return failing ? Future<T>.error(failure) : real();
  }
}

/// A read that never answers: the loading state, held for as long as a test
/// looks at it.
Stream<T> neverStream<T>() => Stream<T>.fromFuture(Completer<T>().future);

/// A read that answers [value] after [delay] of (fake) time.
Stream<T> slowStream<T>(Duration delay, T value) =>
    Stream<T>.fromFuture(Future<T>.delayed(delay, () => value));

/// The task list reads through [flaky] (Today, Tasks, Plan, timer, detail).
Override flakyTasks(Flaky flaky) => taskListProvider.overrideWith(
  (ref) => flaky.stream(() => ref.watch(taskRepositoryProvider).watchAll()),
);

Override flakySessions(Flaky flaky) => studySessionsProvider.overrideWith(
  (ref) =>
      flaky.stream(() => ref.watch(studySessionRepositoryProvider).watchAll()),
);

Override flakyWindows(Flaky flaky) => studyWindowsProvider.overrideWith(
  (ref) => flaky.stream(
    () => ref.watch(availabilityRepositoryProvider).watchWindows(),
  ),
);

Override flakyBusy(Flaky flaky) => busyTimesProvider.overrideWith(
  (ref) => flaky.stream(
    () => ref.watch(availabilityRepositoryProvider).watchBusyTimes(),
  ),
);

Override flakySubjects(Flaky flaky) => subjectSummariesProvider.overrideWith(
  (ref) =>
      flaky.stream(() => ref.watch(subjectRepositoryProvider).watchSummaries()),
);

Override flakyDefaults(Flaky flaky) => planningDefaultsProvider.overrideWith(
  (ref) => flaky.stream(
    () => ref.watch(settingsRepositoryProvider).watchPlanningDefaults(),
  ),
);

Override flakyTask(Flaky flaky) => taskProvider.overrideWith(
  (ref, id) =>
      flaky.future(() => ref.watch(taskRepositoryProvider).findDetail(id)),
);

Override flakySubject(Flaky flaky) => subjectProvider.overrideWith(
  (ref, id) =>
      flaky.future(() => ref.watch(subjectRepositoryProvider).find(id)),
);

/// The words the generic failure shows (ERRORS.md, SEM-APP-001).
const genericMessage = 'Something went wrong on this screen.';
const genericCode = 'Error code SEM-APP-001';
