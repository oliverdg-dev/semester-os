/// Pure Dart scheduling engine for SemesterOS.
///
/// This library must never import Flutter, Drift or platform code; a test in
/// `test/purity_test.dart` enforces it. See docs/SCHEDULING_ALGORITHM.md.
library;

export 'src/begun.dart';
export 'src/civil_time.dart' show CivilDate, CivilDateTime;
export 'src/inputs.dart';
export 'src/outputs.dart';
export 'src/planner.dart' show plan;
export 'src/scheduler_config.dart';
export 'src/task_kind.dart';
export 'src/zone_converter.dart' show OffsetZoneConverter, ZoneConverter;
