import '../../availability/domain/availability.dart';
import '../../sessions/domain/study_session.dart';
import '../../tasks/domain/task.dart';
import 'scheduling_settings.dart';

/// Everything the scheduler reads, as stored right now: live rows only, read
/// in one transaction together with the [dataVersion] they belong to. The
/// SchedulerInput builder turns it into engine input.
final class PlanSnapshot {
  const PlanSnapshot({
    required this.dataVersion,
    required this.tasks,
    required this.sessions,
    required this.windows,
    required this.busyTimes,
    required this.settings,
  });

  /// `data_version.value` when the rows were read. Accept refuses when the
  /// stored value is no longer this one.
  final int dataVersion;

  /// Live tasks, completed ones included (the builder leaves them out; their
  /// sessions still count as busy time).
  final List<Task> tasks;

  /// Live sessions of live tasks.
  final List<StudySession> sessions;
  final List<StudyWindow> windows;
  final List<BusyTime> busyTimes;
  final SchedulingSettings settings;
}
