import 'package:flutter/material.dart';

/// How wide [text] comes out in a `Text` with [style] here: [word] is its
/// longest part that cannot break (narrower than that splits a word), [line]
/// is all of it on one line.
({double word, double line}) textWidths(
  BuildContext context,
  String text,
  TextStyle? style,
) {
  var drawn = DefaultTextStyle.of(context).style.merge(style);
  if (MediaQuery.boldTextOf(context)) {
    drawn = drawn.copyWith(fontWeight: FontWeight.bold);
  }
  final painter = TextPainter(
    text: TextSpan(text: text, style: drawn),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final widths = (word: painter.minIntrinsicWidth, line: painter.width);
  painter.dispose();
  return widths;
}
