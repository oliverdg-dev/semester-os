import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/load_fonts.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// The Tasks | Subjects control in the 360 dp list pane of an iPad in
/// landscape, at the largest text: each word is whole and inside its segment.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  for (final size in const [Size(1024, 768), Size(1366, 1024)]) {
    for (final bold in [false, true]) {
      testWidgets('$size${bold ? ', bold text' : ''}', (tester) async {
        if (bold) {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(boldText: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(tester, width: size.width, height: size.height);
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        await goToTab(tester, 'Tasks');
        final control = find.byWidgetPredicate(
          (w) => w is CupertinoSlidingSegmentedControl || w is SegmentedButton,
        );
        // iOS goes to 3.12 and Android to 2; past both for good measure.
        for (final scale in [1.0, 2.0, 3.0, 3.12, 3.5]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpAndSettle();
          final box = tester.getRect(control);
          for (final (i, label) in const ['Tasks', 'Subjects'].indexed) {
            final word = find.descendant(
              of: control,
              matching: find.text(label),
            );
            final paragraph = tester.renderObject<RenderParagraph>(
              find.descendant(of: word, matching: find.byType(RichText)),
            );
            final lines = paragraph
                .getBoxesForSelection(
                  TextSelection(baseOffset: 0, extentOffset: label.length),
                )
                .map((b) => b.top)
                .toSet();
            expect(lines, hasLength(1), reason: '$label at $scale');
            final drawn = tester.getRect(word);
            final left = box.left + box.width / 2 * i;
            expect(
              drawn.left >= left - 0.5 &&
                  drawn.right <= left + box.width / 2 + 0.5,
              isTrue,
              reason: '$label at $scale: $drawn in half $i of $box',
            );
          }
          expect(tester.takeException(), isNull, reason: '$scale');
        }
      }, variant: bothPlatforms);
    }
  }
}
