/// Field-level validation shared by repositories (as a last line of defence)
/// and forms (inline errors, next checklist batch). Pure Dart.
library;

/// Why a value was refused.
enum IssueKind {
  required,
  tooLong,
  outOfRange,
  invalid,

  /// A range shorter than its minimum ([FieldIssue.limit] minutes).
  tooShort,

  /// A range that overlaps another one of the same day.
  overlaps,

  /// A day already holds [FieldIssue.limit] ranges.
  tooMany,
}

/// One refused field. [field] is a stable name the form maps to its input;
/// [limit] is the bound that was crossed, when there is one.
final class FieldIssue {
  const FieldIssue(this.field, this.kind, {this.limit});

  final String field;
  final IssueKind kind;
  final int? limit;

  @override
  bool operator ==(Object other) =>
      other is FieldIssue &&
      other.field == field &&
      other.kind == kind &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(field, kind, limit);

  @override
  String toString() => 'FieldIssue($field, ${kind.name}, limit: $limit)';
}

/// Length of [text] in Unicode code points, which is what SQLite's `length()`
/// counts in the CHECK constraints (Dart's `String.length` counts UTF-16 units,
/// so an emoji would count twice).
int textLength(String text) => text.runes.length;

/// Validates required text: trimmed, not empty, at most [max] code points.
FieldIssue? requiredTextIssue(String field, String value, int max) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return FieldIssue(field, IssueKind.required);
  if (textLength(trimmed) > max) {
    return FieldIssue(field, IssueKind.tooLong, limit: max);
  }
  return null;
}

/// Validates optional text: null or blank means "not set"; otherwise at most
/// [max] code points.
FieldIssue? optionalTextIssue(String field, String? value, int max) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  if (textLength(trimmed) > max) {
    return FieldIssue(field, IssueKind.tooLong, limit: max);
  }
  return null;
}

/// Trims [value]; blank becomes null (a cleared optional field).
String? blankToNull(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
