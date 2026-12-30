import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import '../time/civil_time.dart';
import 'window_controls.dart';

/// Opens a date picker. Forms read it from [civilDatePickerProvider], so a
/// test can script the dates a student would pick (the wheel and the calendar
/// grid cannot be driven to an arbitrary date by a widget test).
typedef CivilDatePicker = Future<CivilDate?> Function(
  BuildContext context, {
  required CivilDate initial,
  CivilDate? first,
  CivilDate? last,
});

/// The date picker the forms use: the platform's ([pickCivilDate]).
final civilDatePickerProvider = Provider<CivilDatePicker>(
  (ref) => pickCivilDate,
);

/// Opens a time-of-day picker ([pickMinuteOfDay]); a test scripts it the same
/// way as the date picker.
typedef MinutePicker = Future<int?> Function(
  BuildContext context, {
  required int initial,
});

final civilTimePickerProvider = Provider<MinutePicker>(
  (ref) => pickMinuteOfDay,
);

/// Picks a calendar date with the platform's picker (BD6): a Cupertino wheel in
/// a bottom popup with Cancel / Done on iOS, the Material 3 date picker dialog
/// on Android. Resolves to null when cancelled.
Future<CivilDate?> pickCivilDate(
  BuildContext context, {
  required CivilDate initial,
  CivilDate? first,
  CivilDate? last,
}) async {
  var firstDate = first ?? CivilDate(2000, 1, 1);
  var lastDate = last ?? CivilDate(2100, 12, 31);
  // A restored date can lie outside the range, and both pickers assert on an
  // initial date they cannot offer.
  if (initial.isBefore(firstDate)) firstDate = initial;
  if (initial.isAfter(lastDate)) lastDate = initial;
  DateTime asDateTime(CivilDate d) => DateTime(d.year, d.month, d.day);

  if (isCupertinoPlatform(Theme.of(context).platform)) {
    var chosen = initial;
    final done = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        return Container(
          color: theme.colorScheme.surface,
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: _popupHeight,
              child: Column(
                children: [
                  _PickerToolbar(top: _popupTop(context)),
                  Expanded(
                    child: CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.date,
                      initialDateTime: asDateTime(initial),
                      minimumDate: asDateTime(firstDate),
                      maximumDate: asDateTime(lastDate),
                      onDateTimeChanged: (value) =>
                          chosen = CivilDate.fromDateTime(value),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    return done == true ? chosen : null;
  }

  final picked = await showDatePicker(
    context: context,
    initialDate: asDateTime(initial),
    firstDate: asDateTime(firstDate),
    lastDate: asDateTime(lastDate),
  );
  return picked == null ? null : CivilDate.fromDateTime(picked);
}

/// Picks a time of day (minutes since midnight, 0..1439) with the platform's
/// picker (BD6): a Cupertino time wheel in a bottom popup with Cancel / Done on
/// iOS, the Material 3 time picker on Android. 24-hour clock on both, as times
/// read everywhere else in the app. Resolves to null when cancelled.
Future<int?> pickMinuteOfDay(
  BuildContext context, {
  required int initial,
}) async {
  if (isCupertinoPlatform(Theme.of(context).platform)) {
    var chosen = initial;
    final done = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        return Container(
          color: theme.colorScheme.surface,
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: _popupHeight,
              child: Column(
                children: [
                  _PickerToolbar(top: _popupTop(context)),
                  Expanded(
                    child: CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.time,
                      use24hFormat: true,
                      initialDateTime: DateTime(
                        2000,
                        1,
                        1,
                        initial ~/ 60,
                        initial % 60,
                      ),
                      onDateTimeChanged: (value) =>
                          chosen = value.hour * 60 + value.minute,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    return done == true ? chosen : null;
  }

  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  return picked == null ? null : picked.hour * 60 + picked.minute;
}

const _popupHeight = 300.0;

/// What `CupertinoNavigationBar` caps its own text at (`_kMaxScaleFactor` in
/// the SDK's nav_bar.dart).
const _barMaxTextScale = 1.235;

/// Where a wheel popup starts, from the top of the window. Read outside the
/// popup's SafeArea, which takes the bottom inset out of what it wraps.
double _popupTop(BuildContext context) =>
    MediaQuery.heightOf(context) -
    MediaQuery.paddingOf(context).bottom -
    _popupHeight;

/// Cancel and Done above a Cupertino wheel. A bar like any other on iOS, so its
/// text stops growing where a navigation bar's does: the labels stay on one
/// line and the wheel keeps its height.
class _PickerToolbar extends StatelessWidget {
  const _PickerToolbar({required this.top});

  /// Where the popup starts: in a short window it reaches the window controls.
  final double top;

  @override
  Widget build(BuildContext context) {
    var inset = top < Space.windowControlsBottom
        ? windowControlsInset(context)
        : 0.0;
    // The inset is measured from a bar's own 16, which this row has not.
    if (inset > 0) inset += Space.lg;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _barMaxTextScale,
      child: Padding(
        padding: EdgeInsets.only(left: inset),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: CupertinoButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: barTitle('Cancel', inset: inset),
              ),
            ),
            Flexible(
              child: CupertinoButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: barTitle('Done', inset: inset),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
