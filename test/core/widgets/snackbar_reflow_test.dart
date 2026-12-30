import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';

/// [SnackBarReflow] may be told a snackbar is showing before the Scaffold has
/// built it. It looks again on later frames, so the page still moves up.
void main() {
  for (final late in [1, 3]) {
    testWidgets('a bar built $late frames late still clears the page', (
      tester,
    ) async {
      final showing = ValueNotifier<List<Object>>(const []);
      addTearDown(showing.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SnackBarPresence(
            notifier: showing,
            child: const Scaffold(
              body: SnackBarReflow(child: SizedBox.expand(key: Key('page'))),
            ),
          ),
        ),
      );
      final page = find.byKey(const Key('page'));
      final full = tester.getRect(page).bottom;

      showing.value = [Object()];
      for (var i = 0; i < late; i++) {
        await tester.pump();
      }
      expect(tester.getRect(page).bottom, full, reason: 'no bar yet');
      ScaffoldMessenger.of(tester.element(page)).showSnackBar(
        const SnackBar(
          content: Text('Task added.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await tester.pumpAndSettle();
      final bar = find.descendant(
        of: find.byType(SnackBar),
        matching: find.byType(Material),
      );
      expect(
        tester.getRect(page).bottom,
        lessThanOrEqualTo(tester.getRect(bar.first).top + 0.5),
      );
      expect(tester.getRect(page).bottom, lessThan(full));
    });
  }
}
