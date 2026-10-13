import 'civil_time.dart';
import 'horizon.dart';
import 'slots.dart';
import 'zone_converter.dart';

/// Study minutes the whole term offers, day by day: the free slots (after
/// availability, exceptions and busy time) of each civil date, limited by what
/// is left of that day's daily limit (SCHEDULING_ALGORITHM §6).
///
/// The figure is optimistic on purpose: it ignores break spacing and the
/// fragments that cannot be used, so a shortfall it reports is real.
final class TermCapacity {
  TermCapacity({
    required List<FreeSlot> slots,
    required Map<CivilDate, int> countedMinutes,
    required this.dailyLimitMinutes,
  }) : _counted = countedMinutes {
    for (final slot in slots) {
      (_slotsByDate[slot.date] ??= []).add(slot);
    }
    _dates = _slotsByDate.keys.toList()..sort();
    var total = 0;
    for (final date in _dates) {
      total += minutesOn(date);
      _cumulative.add(total);
    }
  }

  final int dailyLimitMinutes;
  final Map<CivilDate, int> _counted;
  final Map<CivilDate, List<FreeSlot>> _slotsByDate = {};
  late final List<CivilDate> _dates;

  /// `_cumulative[i]` is the capacity of `_dates[0..i]`.
  final List<int> _cumulative = [];

  /// What is left of [date]'s daily limit (never negative).
  int budgetOn(CivilDate date) {
    final left = dailyLimitMinutes - (_counted[date] ?? 0);
    return left > 0 ? left : 0;
  }

  /// Usable minutes on [date], optionally only before [untilUtcMs].
  int minutesOn(CivilDate date, {int? untilUtcMs}) {
    final slots = _slotsByDate[date];
    if (slots == null) return 0;
    var free = 0;
    for (final s in slots) {
      final start = roundUpToMinutes(s.startUtcMs, 1);
      var end = floorToMinute(s.endUtcMs);
      if (untilUtcMs != null && end > untilUtcMs) end = untilUtcMs;
      if (end > start) free += (end - start) ~/ msPerMinute;
    }
    final budget = budgetOn(date);
    return free < budget ? free : budget;
  }

  /// Capacity of the dates `from..to` (inclusive); [untilUtcMs] cuts every day
  /// at a deadline (days wholly after it add nothing).
  int between(CivilDate from, CivilDate to, {int? untilUtcMs}) {
    var total = 0;
    final days = to.daysSince(from);
    for (var i = 0; i <= days; i++) {
      total += minutesOn(from.addDays(i), untilUtcMs: untilUtcMs);
    }
    return total;
  }

  /// Capacity from the start of the term to the instant [deadlineUtcMs], which
  /// falls on civil date [deadlineDate].
  int until(CivilDate deadlineDate, int deadlineUtcMs) {
    // Dates strictly before the deadline date count whole.
    var low = 0;
    var high = _dates.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_dates[mid].isBefore(deadlineDate)) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final whole = low == 0 ? 0 : _cumulative[low - 1];
    return whole + minutesOn(deadlineDate, untilUtcMs: deadlineUtcMs);
  }

  /// The last date that has any free slot, or null when there is none.
  CivilDate? get lastDate => _dates.isEmpty ? null : _dates.last;

  /// Capacity of the whole term.
  int get total => _cumulative.isEmpty ? 0 : _cumulative.last;
}

/// [utcMs] rounded down to a whole minute.
int floorToMinute(int utcMs) => (utcMs ~/ msPerMinute) * msPerMinute;
