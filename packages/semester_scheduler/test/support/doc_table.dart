import 'dart:io';

/// The `SchedulerConfig` table of docs/SCHEDULING_ALGORITHM.md §7 as
/// `key -> default text`. Tests run with the package root as the working
/// directory.
Map<String, String> documentedConfigDefaults() {
  final doc = File('../../docs/SCHEDULING_ALGORITHM.md').readAsStringSync();
  final section = doc.split('## 7. Configuration').last.split('\n## ').first;
  final rows = <String, String>{};
  final rowPattern = RegExp(r'^\| `([^`]+)` \| ([^|]+) \|', multiLine: true);
  for (final match in rowPattern.allMatches(section)) {
    rows[match.group(1)!] = match.group(2)!.trim();
  }
  return rows;
}
