import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/errors/retry_policy.dart';
import '../../../core/time/clock_provider.dart';
import '../data/task_repository.dart';
import '../domain/task.dart';

final taskRepositoryProvider = Provider<TaskRepository>(
  (ref) => TaskRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Every live task with its subject, open ones by deadline then completed
/// ones, kept up to date as tasks and subjects change.
final taskListProvider = StreamProvider<List<TaskListItem>>(
  (ref) => ref.watch(taskRepositoryProvider).watchAll(),
  retry: databaseReadRetry,
);

/// One live task with its checklist and tracked minutes, for the edit form
/// (null when it was deleted meanwhile).
final taskProvider = FutureProvider.autoDispose.family<TaskDetail?, String>(
  (ref, id) => ref.watch(taskRepositoryProvider).findDetail(id),
  retry: databaseReadRetry,
);
