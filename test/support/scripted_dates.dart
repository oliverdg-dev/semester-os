import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/adaptive_pickers.dart';

/// Stands in for the platform date picker in a widget test: each time a form
/// opens the picker it answers with the next scripted date (ISO text), or with
/// the date the picker opened on when the script is used up. Everything else
/// about the form (platform controls, field state, errors) stays real; the
/// real pickers are exercised by the tests that confirm them by hand.
class ScriptedDates {
  ScriptedDates(Iterable<String> dates)
    : _queue = [for (final d in dates) CivilDate.parse(d)];

  final List<CivilDate> _queue;

  /// Dates the forms have asked the picker about, as their initial value.
  final opened = <CivilDate>[];

  /// The first selectable date each form passed to the picker (null: none).
  final firsts = <CivilDate?>[];

  Future<CivilDate?> pick(
    BuildContext context, {
    required CivilDate initial,
    CivilDate? first,
    CivilDate? last,
  }) async {
    opened.add(initial);
    firsts.add(first);
    return _queue.isEmpty ? initial : _queue.removeAt(0);
  }

  /// Provider override that routes the forms' date picker to this script.
  Override get override => civilDatePickerProvider.overrideWithValue(pick);
}

/// Stands in for the platform time picker the same way: each time a form opens
/// the picker it answers with the next scripted minute of the day (0 to 1439),
/// or with the value it opened on once the script is used up. A script entry
/// of `null` cancels the picker.
class ScriptedMinutes {
  ScriptedMinutes(Iterable<int?> minutes) : _queue = [...minutes];

  final List<int?> _queue;

  /// Values the forms opened the picker on.
  final opened = <int>[];

  Future<int?> pick(BuildContext context, {required int initial}) async {
    opened.add(initial);
    return _queue.isEmpty ? initial : _queue.removeAt(0);
  }

  Override get override => civilTimePickerProvider.overrideWithValue(pick);
}

/// "18:00" as the minute of the day the picker would answer with.
int at(int hour, [int minute = 0]) => hour * 60 + minute;
