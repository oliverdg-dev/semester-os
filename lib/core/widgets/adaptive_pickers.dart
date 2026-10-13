import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../time/civil_time.dart';

/// Picks a calendar date with the platform's picker (BD6): a Cupertino wheel in
/// a bottom popup with Cancel / Done on iOS, the Material 3 date picker dialog
/// on Android. Resolves to null when cancelled.
Future<CivilDate?> pickCivilDate(
  BuildContext context, {
  required CivilDate initial,
  CivilDate? first,
  CivilDate? last,
}) async {
  final firstDate = first ?? CivilDate(2000, 1, 1);
  final lastDate = last ?? CivilDate(2100, 12, 31);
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
              height: 300,
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      CupertinoButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text('Cancel'),
                      ),
                      CupertinoButton(
                        onPressed: () => Navigator.of(context).pop(true),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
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
