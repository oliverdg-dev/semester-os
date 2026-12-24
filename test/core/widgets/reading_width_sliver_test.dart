import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/reading_width_sliver.dart';

/// No app code around it: a lazy list whose rows and header grow with the text
/// while it is scrolled. Flutter's `SliverConstrainedCrossAxis` in place of
/// [SliverReadingWidth] drops the list's scroll offset correction here.
/// A sliver that asks once for its scroll offset to be moved by [by].
class _Corrects extends SingleChildRenderObjectWidget {
  const _Corrects(this.by);

  final ValueNotifier<double> by;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCorrects(by);
}

class _RenderCorrects extends RenderSliver {
  _RenderCorrects(this.by) {
    by.addListener(markNeedsLayout);
  }

  final ValueNotifier<double> by;
  double _asked = 0;

  @override
  void performLayout() {
    if (by.value != _asked) {
      final correction = by.value - _asked;
      _asked = by.value;
      geometry = SliverGeometry(scrollOffsetCorrection: correction);
      return;
    }
    geometry = SliverGeometry(
      scrollExtent: 4000,
      paintExtent: constraints.remainingPaintExtent,
      maxPaintExtent: 4000,
    );
  }
}

Widget _scroll(ScrollController controller, double width, Widget sliver) =>
    MaterialApp(
      home: CustomScrollView(
        controller: controller,
        slivers: [SliverReadingWidth(maxExtent: width, sliver: sliver)],
      ),
    );

void main() {
  testWidgets('a new maximum width is laid out', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const list = SliverToBoxAdapter(
      child: SizedBox(key: Key('row'), height: 9),
    );
    for (final width in [600.0, 300.0, 500.0]) {
      await tester.pumpWidget(_scroll(controller, width, list));
      expect(tester.getSize(find.byKey(const Key('row'))).width, width);
    }
  });

  for (final correction in [137.0, -137.0]) {
    testWidgets('a correction of $correction moves the list by just that', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final by = ValueNotifier<double>(0);
      addTearDown(by.dispose);
      await tester.pumpWidget(_scroll(controller, 600, _Corrects(by)));
      controller.jumpTo(600);
      await tester.pump();
      by.value = correction;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.offset, 600 + correction);
    });
  }

  testWidgets('a scrolled list keeps its rows through text size changes', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          slivers: [
            SliverToBoxAdapter(
              child: Builder(
                builder: (context) => SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(200),
                ),
              ),
            ),
            SliverReadingWidth(
              maxExtent: 600,
              sliver: SliverList.builder(
                itemCount: 100,
                itemBuilder: (_, i) =>
                    Text('row $i', style: const TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
    controller.jumpTo(600);
    await tester.pumpAndSettle();
    for (final scale in [3.0, 1.0, 3.0, 1.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$scale');
      final sliver = tester.renderObject<RenderSliver>(
        find.byType(SliverList, skipOffstage: false),
      );
      expect(sliver.geometry!.scrollOffsetCorrection, isNull, reason: '$scale');
      expect(find.textContaining('row '), findsWidgets, reason: '$scale');
      expect(controller.offset, greaterThan(0), reason: '$scale');
    }
    expect(tester.getSize(find.byType(Text).first).width, 600);
  });
}
