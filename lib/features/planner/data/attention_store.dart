import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/repository_support.dart';
import '../../tasks/data/task_repository.dart' show taskFromRow;
import '../../tasks/domain/task.dart';
import '../domain/plan_attention.dart';

/// The outstanding "Your plan needs attention" reasons (ARCHITECTURE §9), one
/// row each in `attention_reasons`, so a restart cannot make an outdated plan
/// look up to date.
///
/// The repository that makes a change records its reason inside the same
/// transaction, so the two are committed together or not at all: there is no
/// moment when the change is stored and the reason is not.

/// The kind of the one row that is no reason: its `subject_id` is when a plan
/// was last accepted or acknowledged, in UTC milliseconds.
const answeredKind = 'answeredAt';

/// Every stored reason, oldest first. A kind this build does not know reads as
/// [AttentionKind.unknown]: something asked for a new plan.
Future<List<AttentionReason>> readAttention(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT kind, subject_id FROM attention_reasons '
        "WHERE kind IS NOT '$answeredKind' ORDER BY rowid",
      )
      .get();
  final kinds = AttentionKind.values.asNameMap();
  return [
    for (final r in rows)
      AttentionReason(
        kinds[r.data['kind']] ?? AttentionKind.unknown,
        switch (r.data['subject_id']) {
          final String id when id.isNotEmpty => id,
          _ => null,
        },
      ),
  ];
}

/// Stores [reasons], each once, in a transaction of its own, which inside a
/// repository's write is a savepoint. A reason that cannot be stored is rolled
/// back to it and never undoes what the student did: the banner still shows in
/// this run, because `PlanAttentionNotifier` sees the change itself.
Future<void> recordAttention(
  AppDatabase db,
  Iterable<AttentionReason> reasons,
) async {
  if (reasons.isEmpty) return;
  try {
    await db.transaction(() async {
      for (final r in reasons) {
        await db
            .into(db.attentionReasons)
            .insert(
              AttentionReasonsCompanion.insert(
                kind: r.kind.name,
                subjectId: Value(r.subjectId ?? ''),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    });
  } on Object catch (error, stack) {
    db.onReasonNotStored?.call(error, stack);
  }
}

/// Sessions that ended by this instant were answered: the later of the mark
/// Accept left and, for a file upgraded from version 1 (which has no mark), the
/// newest plan whose sessions have since been deleted. An instant after [nowMs]
/// was written with the clock ahead and is ignored while it is later. The limit:
/// if the app is not opened again until after that instant, it looks genuine,
/// and sessions that ended at or before it are not raised. Null when there is
/// none.
Future<int?> readAnswered(AppDatabase db, int nowMs) async {
  final row = await db
      .customSelect(
        'SELECT MAX(at) AS at FROM ('
        'SELECT CAST(subject_id AS INTEGER) AS at FROM attention_reasons '
        "WHERE kind = '$answeredKind' "
        'UNION ALL SELECT created_at FROM study_sessions '
        'WHERE deleted_at IS NOT NULL AND is_ad_hoc = 0) WHERE at <= ?1',
        variables: [Variable.withInt(nowMs)],
      )
      .getSingle();
  return row.readNullable<int>('at');
}

/// A plan was accepted or acknowledged at [atMs]: every reason is answered,
/// except the [outstanding] ones the new plan does not solve. Runs inside the
/// Accept transaction; unlike [recordAttention], a failure here rolls the
/// Accept back, or the banner would be lost.
Future<void> markAnswered(
  AppDatabase db,
  int atMs, {
  Iterable<AttentionReason> outstanding = const [],
}) async {
  await clearAttention(db);
  for (final r in outstanding) {
    await db
        .into(db.attentionReasons)
        .insert(
          AttentionReasonsCompanion.insert(
            kind: r.kind.name,
            subjectId: Value(r.subjectId ?? ''),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }
  await db
      .into(db.attentionReasons)
      .insert(
        AttentionReasonsCompanion.insert(
          kind: answeredKind,
          subjectId: Value('$atMs'),
        ),
      );
}

/// Forgets every row.
Future<void> clearAttention(AppDatabase db) =>
    db.delete(db.attentionReasons).go();

/// Runs a task write and records the reasons that follow from it
/// ([taskChanges]). Call inside the write's transaction.
Future<T> recordingTaskChanges<T>(
  AppDatabase db,
  Future<T> Function() body,
) async {
  Future<Map<String, Task>> read() async => {
    for (final r in await db.selectLive(db.tasks).get()) r.id: taskFromRow(r),
  };
  final before = await read();
  final result = await body();
  await recordAttention(db, taskChanges(before, (await read()).values));
  return result;
}
