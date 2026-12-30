import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every text a screen reader can be given now, one entry per node.
List<String> spokenNodes(WidgetTester tester) {
  final out = <String>[];
  bool visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    final words = [
      data.label,
      data.value,
      data.hint,
    ].where((s) => s.isNotEmpty).join(' | ');
    if (words.isNotEmpty) out.add(words);
    node.visitChildren(visit);
    return true;
  }

  for (final view in tester.binding.renderViews) {
    final root = view.owner?.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root);
  }
  return out;
}

/// One Tab (or Shift+Tab) and the frames after it.
Future<void> tab(WidgetTester tester, {bool back = false}) async {
  if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await _frames(tester);
}

/// Long enough for an ink highlight to fade: a ticker starts a frame late.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// The pixels of the window.
Future<(ui.Image, ByteData)> _shot(WidgetTester tester) async {
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  return (await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
    return (image, (await image.toByteData())!);
  }))!;
}

/// Pixels that differ inside [area] (window coordinates, ratio 1).
int _differences(ui.Image image, ByteData a, ByteData b, Rect area) {
  var n = 0;
  final r = area.intersect(
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
  );
  for (var y = r.top.floor(); y < r.bottom.floor(); y++) {
    for (var x = r.left.floor(); x < r.right.floor(); x++) {
      final i = (y * image.width + x) * 4;
      if (a.getUint32(i) != b.getUint32(i)) n++;
    }
  }
  return n;
}

/// What a stop is, for a failure message.
String describeFocus(FocusNode node) {
  final words = <String>[];
  void visit(Element e) {
    final w = e.widget;
    if (words.length > 2) return;
    if (w is Text && w.data != null) words.add(w.data!);
    if (w is Icon) words.add('icon ${w.icon?.codePoint}');
    if (w is Tooltip && w.message != null) words.add(w.message!);
    e.visitChildren(visit);
  }

  (node.context! as Element).visitChildren(visit);
  return '${node.context!.widget.runtimeType} ${words.join('/')} ${node.rect}';
}

/// Tabs through the page [steps] times (Shift+Tab when [back]) and lists what
/// is wrong: a stop outside the window, or one that looks no different with
/// the focus than without it. Returns the stops seen and the problems.
Future<(int, List<String>)> keyboardWalk(
  WidgetTester tester, {
  bool back = false,
  int steps = 60,
}) async {
  final problems = <String>[];
  final seen = <FocusNode>{};
  final window = Offset.zero & tester.view.physicalSize;
  for (var i = 0; i < steps; i++) {
    await tab(tester, back: back);
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode) continue;
    if (!seen.add(node)) break;
    final rect = node.rect;
    final inside = rect.intersect(window);
    if (inside.width < rect.width / 2 || inside.height < rect.height / 2) {
      problems.add('off screen: ${describeFocus(node)}');
      continue;
    }
    // A text field shows its cursor.
    if (node.context!.findAncestorWidgetOfExactType<EditableText>() != null) {
      continue;
    }
    final (image, with_) = await _shot(tester);
    node.unfocus(disposition: UnfocusDisposition.scope);
    await _frames(tester);
    final (_, without) = await _shot(tester);
    if (_differences(image, with_, without, rect.inflate(6)) < 20) {
      problems.add('no visible focus: ${describeFocus(node)}');
    }
    node.requestFocus();
    await _frames(tester);
  }
  return (seen.length, problems);
}
