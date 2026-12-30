import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/errors/retry_policy.dart';
import '../../../core/time/clock_provider.dart';
import '../data/subject_repository.dart';
import '../domain/subject.dart';

final subjectRepositoryProvider = Provider<SubjectRepository>(
  (ref) => SubjectRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Subjects with their task counts and next deadline, kept up to date as tasks
/// and subjects change.
final subjectSummariesProvider = StreamProvider<List<SubjectSummary>>(
  (ref) => ref.watch(subjectRepositoryProvider).watchSummaries(),
  retry: databaseReadRetry,
);

/// One live subject for the edit form (null when it was deleted meanwhile).
final subjectProvider = FutureProvider.autoDispose.family<Subject?, String>(
  (ref, id) => ref.watch(subjectRepositoryProvider).find(id),
  retry: databaseReadRetry,
);
