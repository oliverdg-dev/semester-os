import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import '../time/civil_format.dart';
import 'keyboard_focus.dart';

/// A short, mutually exclusive choice shown as a segmented control (BD6): the
/// iOS sliding segmented control, or a Material 3 `SegmentedButton`. Fills the
/// available width; at large text sizes labels wrap between words, and one with
/// a word wider than its segment is scaled down to fit.
class AdaptiveSegmentedControl<T extends Object> extends StatelessWidget {
  const AdaptiveSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.semanticLabel,
  });

  /// Value and label of each segment, in order.
  final List<(T, String)> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final control = isCupertinoPlatform(theme.platform)
        // Nothing asks this control for its intrinsic size, which a
        // `LayoutBuilder` could not answer.
        ? LayoutBuilder(
            builder: (context, box) => CupertinoSlidingSegmentedControl<T>(
              groupValue: selected,
              // iOS: the selected segment is the lighter one. In light that is
              // the surface; in dark the surface is darker than the track, so
              // the thumb is the track lifted toward the outline.
              thumbColor: theme.brightness == Brightness.light
                  ? theme.colorScheme.surface
                  : Color.alphaBlend(
                      theme.colorScheme.outline.withValues(alpha: 0.75),
                      theme.colorScheme.surfaceContainerHighest,
                    ),
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              onValueChanged: (value) {
                if (value != null) onChanged(value);
              },
              children: {
                for (final (value, label) in segments)
                  // At least 44 pt tall: the system control is 32 pt, which
                  // fails the iOS tap-target guideline.
                  value: _SegmentHeight(
                    count: segments.length,
                    total: box.maxWidth,
                    child: _SegmentFocus(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: Space.iosMinTarget,
                        ),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.md,
                              vertical: Space.sm,
                            ),
                            child: _ShrinkToWord(
                              child: Text(
                                label,
                                semanticsLabel: spokenDurations(label),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: kIosSystemFontFamily,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              },
            ),
          )
        : SegmentedButton<T>(
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            segments: [
              for (final (value, label) in segments)
                ButtonSegment<T>(
                  value: value,
                  label: _ShrinkToWord(
                    child: Text(label, semanticsLabel: spokenDurations(label)),
                  ),
                ),
            ],
            selected: {selected},
            onSelectionChanged: (set) => onChanged(set.single),
          );
    return Semantics(
      container: true,
      label: semanticLabel,
      child: SizedBox(width: double.infinity, child: control),
    );
  }
}

/// The iOS sliding control gives each segment the keyboard focus but draws
/// nothing for it: a ring around the segment that has it.
class _SegmentFocus extends StatelessWidget {
  const _SegmentFocus({required this.child});

  final Widget child;

  /// Whether the keyboard is on the segment this sits in. `Focus.of` finds a
  /// nearer node of the control's own that never takes the focus.
  bool _focused(BuildContext context) {
    final manager = FocusManager.instance;
    final node = manager.primaryFocus;
    if (manager.highlightMode != FocusHighlightMode.traditional ||
        node == null ||
        node is FocusScopeNode) {
      return false;
    }
    var mine = false;
    context.visitAncestorElements((e) {
      mine = e == node.context;
      return !mine;
    });
    return mine;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: FocusManager.instance,
    builder: (context, _) => FocusRing(show: _focused(context), child: child),
  );
}

/// Scales its child down when the longest word is wider than the room, rather
/// than let the text break inside the word. Otherwise it does nothing. A render
/// object because both controls ask their labels for intrinsic sizes, which
/// rules out a `LayoutBuilder`.
class _ShrinkToWord extends SingleChildRenderObjectWidget {
  const _ShrinkToWord({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderShrinkToWord();
}

class _RenderShrinkToWord extends RenderProxyBox {
  var _scale = 1.0;

  double _scaleFor(double width) {
    final word = child!.getMinIntrinsicWidth(double.infinity);
    return width > 0 && word > width ? width / word : 1;
  }

  BoxConstraints _inner(BoxConstraints outer, double scale) =>
      scale == 1 ? outer : BoxConstraints(maxWidth: outer.maxWidth / scale);

  @override
  double computeMinIntrinsicHeight(double width) {
    final scale = _scaleFor(width);
    return child!.getMinIntrinsicHeight(width / scale) * scale;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final scale = _scaleFor(width);
    return child!.getMaxIntrinsicHeight(width / scale) * scale;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final scale = _scaleFor(constraints.maxWidth);
    return constraints.constrain(
      child!.getDryLayout(_inner(constraints, scale)) * scale,
    );
  }

  @override
  void performLayout() {
    _scale = _scaleFor(constraints.maxWidth);
    child!.layout(_inner(constraints, _scale), parentUsesSize: true);
    size = constraints.constrain(child!.size * _scale);
  }

  Matrix4 get _transform => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void paint(PaintingContext context, Offset offset) {
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) =>
      transform.multiply(_transform);
}

/// The sliding control lays its segments out at the height each label has at an
/// unbounded width, and takes its own height from the labels at its whole
/// width, so a label that wraps in its segment was cut off. Both are answered
/// with the height at the segment's share of [total], the control's width.
class _SegmentHeight extends SingleChildRenderObjectWidget {
  const _SegmentHeight({
    required this.count,
    required this.total,
    required Widget super.child,
  });

  final int count;
  final double total;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSegmentHeight(count, total);

  @override
  void updateRenderObject(BuildContext context, _RenderSegmentHeight object) =>
      object.update(count, total);
}

class _RenderSegmentHeight extends RenderProxyBox {
  _RenderSegmentHeight(this._count, this._total);

  int _count;
  double _total;
  void update(int count, double total) {
    if (count == _count && total == _total) return;
    _count = count;
    _total = total;
    markNeedsLayout();
  }

  // Less the control's 3 pt padding at each end and its 1 pt separators.
  double get _share => math.max(0, (_total - 6 - (_count - 1)) / _count);

  @override
  double computeMinIntrinsicHeight(double width) =>
      child!.getMinIntrinsicHeight(_share).ceilToDouble();

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child!.getMaxIntrinsicHeight(_share).ceilToDouble();
}
