import '../../../app/theme/tokens.dart';

/// How the Plan tab lays sessions out (RESPONSIVE_DESIGN §2).
enum PlanLayout {
  /// Sessions as a list of days, upcoming first. The layout at every width
  /// once text is large.
  agenda,

  /// Compact: a strip of seven days above the agenda of the chosen day.
  dayStrip,

  /// Medium: a time grid of three days.
  threeDay,

  /// Expanded: a time grid of seven days beside the unscheduled tray.
  weekGrid;

  /// Days a layout shows at once.
  int get days => switch (this) {
    agenda => 0,
    dayStrip => 7,
    threeDay => 3,
    weekGrid => 7,
  };
}

/// From this text scale up every layout falls back to the agenda (a grid
/// block cannot hold large text).
const agendaTextScale = 1.3;

/// The layout for a window of [width] class at [textScale]: from
/// [agendaTextScale] up the agenda, below it the layout of the width class.
PlanLayout planLayoutFor({
  required WidthClass width,
  required double textScale,
}) {
  if (textScale >= agendaTextScale) return PlanLayout.agenda;
  return switch (width) {
    WidthClass.compact => PlanLayout.dayStrip,
    WidthClass.medium => PlanLayout.threeDay,
    WidthClass.expanded => PlanLayout.weekGrid,
  };
}
