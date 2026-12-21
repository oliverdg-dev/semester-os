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
