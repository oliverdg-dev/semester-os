import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// [SliverConstrainedCrossAxis] that keeps its child's scroll offset
/// correction. Flutter's drops it (`SliverGeometry.copyWith` has no such
/// field), so a lazy list scrolled when its text size or items change is left
/// half laid out: blank, scrolled back to the top, and failing layout
/// assertions on the next change. Use this one around anything that scrolls.
/// Not for a `SliverCrossAxisGroup`: it does not set the group's flex.
class SliverReadingWidth extends SingleChildRenderObjectWidget {
  const SliverReadingWidth({
    super.key,
    required this.maxExtent,
    required Widget sliver,
  }) : super(child: sliver);

  final double maxExtent;

  @override
  RenderSliverConstrainedCrossAxis createRenderObject(BuildContext context) =>
      _RenderSliverReadingWidth(maxExtent: maxExtent);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverConstrainedCrossAxis renderObject,
  ) => renderObject.maxExtent = maxExtent;
}

class _RenderSliverReadingWidth extends RenderSliverConstrainedCrossAxis {
  _RenderSliverReadingWidth({required super.maxExtent});

  @override
  void performLayout() {
    super.performLayout();
    final inner = child!.geometry!;
    if (inner.scrollOffsetCorrection != null) geometry = inner;
  }
}
