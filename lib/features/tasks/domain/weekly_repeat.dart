import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/time/civil_time.dart';

/// "Repeat weekly until {date}" (UX_FLOWS §4): the first task plus one more
/// every 7 days while the date is not after [until]. Each occurrence becomes an
/// independent task.
///
/// Deadlines are civil values (date + minute of day), so every occurrence keeps
/// the first one's local time of day whatever the clock does in between (a
/// daylight saving change moves the instant, never the 09:00). A time that does
/// not exist on some date (02:30 on a spring-forward day) stays 02:30 here and
/// is shifted to the first valid minute only when something converts it to an
/// instant (ARCHITECTURE §6). Pure Dart.
final class WeeklyRepeat {
  const WeeklyRepeat({required this.until});

  /// Last date an occurrence may fall on (inclusive).
  final CivilDate until;

  /// Field name of the end date, for a form's inline error.
  static const untilField = 'repeatUntil';

  /// How many tasks the repeat creates, the first included: 0 when [until] is
  /// before the first deadline's date.
  int count(CivilDateTime first) {
    final from = DateTime.utc(
      first.date.year,
      first.date.month,
      first.date.day,
    );
    final to = DateTime.utc(until.year, until.month, until.day);
    final days = to.difference(from).inDays;
    return days < 0 ? 0 : days ~/ 7 + 1;
  }

  /// Problems with this repeat for a first deadline of [first]: an end before
  /// it, or more than [AppLimits.weeklyRepeatMax] tasks.
  List<FieldIssue> validate(CivilDateTime first) {
    final n = count(first);
    return [
      if (n == 0) const FieldIssue(untilField, IssueKind.invalid),
      if (n > AppLimits.weeklyRepeatMax)
        const FieldIssue(
          untilField,
          IssueKind.outOfRange,
          limit: AppLimits.weeklyRepeatMax,
        ),
    ];
  }

  /// The deadline of every occurrence, in order. Call [validate] first: this
  /// returns [count] entries however many that is.
  List<CivilDateTime> deadlines(CivilDateTime first) => [
    for (var i = 0; i < count(first); i++)
      CivilDateTime(first.date.addDays(7 * i), first.minuteOfDay),
  ];
}
