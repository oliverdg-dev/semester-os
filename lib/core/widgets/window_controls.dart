import 'package:flutter/material.dart';

import '../../app/theme/tokens.dart';

/// iPadOS 26 draws its window controls over the top left corner of an app in a
/// window, and Flutter reports no inset for them. So an iPad whose view is not
/// the size of its screen is taken to be in such a window. A split view on an
/// older iPadOS reads the same and gets the same harmless inset.
///
/// [view] and [display] are in physical pixels; either may be reported for the
/// other orientation, so their sorted sides are compared. A display of no size
/// means "not windowed". [displayRatio] turns the display into points, which
/// tells an iPad from an iPhone.
bool isWindowedPad({
  required TargetPlatform platform,
  required Size view,
  required Size display,
  required double displayRatio,
}) {
  // A few pixels of rounding between the two reports.
  const tolerance = 4.0;
  // Every iPad is at least this wide in points and every iPhone narrower.
  const padShortestSide = 600.0;
  if (platform != TargetPlatform.iOS || display.isEmpty || displayRatio <= 0) {
    return false;
  }
  if (display.shortestSide / displayRatio < padShortestSide) return false;
  return (view.shortestSide - display.shortestSide).abs() > tolerance ||
      (view.longestSide - display.longestSide).abs() > tolerance;
}

/// The extra room the leading end of an iOS top bar needs to clear the window
/// controls: 0 unless [isWindowedPad]. Follows the window as it is resized.
///
/// [sheet] is for the bar of a Cupertino sheet, which starts part way down the
/// window and is clear of the controls when that is below them.
double windowControlsInset(BuildContext context, {bool sheet = false}) {
  // Asked for so that a resize rebuilds the caller.
  final window = MediaQuery.sizeOf(context);
  final view = View.of(context);
  final windowed = isWindowedPad(
    platform: Theme.of(context).platform,
    view: view.physicalSize,
    display: view.display.size,
    displayRatio: view.display.devicePixelRatio,
  );
  // CupertinoSheetRoute leaves this share of the height above the sheet.
  const sheetTopGap = 0.08;
  if (!windowed ||
      (sheet && window.height * sheetTopGap >= Space.windowControlsBottom)) {
    return 0;
  }
  return Space.windowControlsInset;
}

/// A title or button label in an iOS bar. [inset] ([windowControlsInset]) takes
/// room from it, and a second line would not fit the bar, so it is then drawn on
/// one line, smaller if it has to be.
Widget barTitle(String title, {required double inset}) => inset == 0
    ? Text(title)
    : FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(title, maxLines: 1, softWrap: false),
      );
