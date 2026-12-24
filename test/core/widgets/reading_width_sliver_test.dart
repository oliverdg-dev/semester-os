import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/reading_width_sliver.dart';

/// No app code around it: a lazy list whose rows and header grow with the text
/// while it is scrolled. Flutter's `SliverConstrainedCrossAxis` in place of
/// [SliverReadingWidth] drops the list's scroll offset correction here.
void main() {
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
