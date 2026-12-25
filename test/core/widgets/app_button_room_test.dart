import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/widgets/app_button.dart';

void main() {
  for (final kind in ['filled', 'secondary']) {
    Future<(Rect button, Rect label)> pump(
      WidgetTester tester, {
      required double width,
      required double scale,
    }) async {
      const label = 'Open system settings';
      final button = kind == 'filled'
          ? AppButton.filled(label: label, onPressed: () {})
          : AppButton.secondary(label: label, onPressed: () {});
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Center(
              child: SizedBox(width: width, child: button),
            ),
          ),
        ),
      );
      // What is painted, not the 48 dp touch area.
      final painted = find
          .descendant(
            of: find.byType(AppButton),
            matching: find.byType(Material),
          )
          .first;
      return (tester.getRect(painted), tester.getRect(find.text(label)));
    }

    testWidgets('$kind: one line at normal size keeps 48 dp', (tester) async {
      final (button, _) = await pump(tester, width: 400, scale: 1);
      expect(button.height, 48);
    });

    for (final (width, scale) in [(160.0, 1.0), (240.0, 2.0), (300.0, 3.0)]) {
      testWidgets('$kind: $width dp at text $scale leaves room around the '
          'label', (tester) async {
        final (button, label) = await pump(tester, width: width, scale: scale);
        expect(label.top - button.top, greaterThanOrEqualTo(8));
        expect(button.bottom - label.bottom, greaterThanOrEqualTo(8));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
