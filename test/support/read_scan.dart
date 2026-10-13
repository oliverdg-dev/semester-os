// A per-statement scan of repository source for reads that can return
// soft-deleted rows (ARCHITECTURE §8).

final _read = RegExp(r'(?<![A-Za-z])(select|selectOnly|customSelect)\(');

/// Tables that carry `deleted_at`: every read of them must hide tombstones.
final _softDeletable = RegExp(
  r'\b(tasks|subjects|milestones|studySessions|study_sessions|'
  r'availability|availabilityExceptions|availability_exceptions)\b',
);

final _hidesDeleted = RegExp(r'selectLive|deleted_at|deletedAt');

/// The table a bare `select(...)` reads, e.g. `tasks` for
/// `select(_db.tasks)`.
final _bareSelectTable = RegExp(r'^select\(\s*(?:_?db\.)?(\w+)');

/// The read statements of [source] (each from `select(`, `selectOnly(` or
/// `customSelect(` to the closing `;`) that can return soft-deleted rows:
///
/// - a bare `select(` of a deletable table (use `selectLive`), or
/// - any other read of one that neither goes through `selectLive` nor filters
///   `deleted_at` in the same statement.
///
/// Reads of the settings, data_version and calibration rows have no tombstones
/// and pass. Counting mentions of `deletedAt` per file is not enough: one
/// filtered read would excuse an unfiltered one.
List<String> unfilteredReads(String source) {
  final offenders = <String>[];
  for (final m in _read.allMatches(source)) {
    final end = source.indexOf(';', m.start);
    final statement = source.substring(
      m.start,
      end == -1 ? source.length : end,
    );
    if (!_softDeletable.hasMatch(statement)) continue;
    String? table;
    if (m[1] == 'select') {
      table = _bareSelectTable.firstMatch(statement)?.group(1);
    }
    final bare = table != null && _softDeletable.hasMatch(table);
    if (bare || !_hidesDeleted.hasMatch(statement)) offenders.add(statement);
  }
  return offenders;
}
