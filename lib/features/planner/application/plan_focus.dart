import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/civil_time.dart';

/// The day the Plan tab is looking at (the selected chip of the day strip, the
/// first day of the 3-day view, the week of the 7-day grid), or null for
/// "today", which follows the clock past midnight. It lives in a provider, so
/// it survives a tab switch and a window resize between layouts.
final planFocusDayProvider = NotifierProvider<PlanFocusDay, CivilDate?>(
  PlanFocusDay.new,
);

class PlanFocusDay extends Notifier<CivilDate?> {
  @override
  CivilDate? build() => null;

  void select(CivilDate day) => state = day;

  void followToday() => state = null;
}
