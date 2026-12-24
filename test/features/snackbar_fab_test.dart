import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/adaptive_shell.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';

import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// Android: a snackbar and a FAB never overlap, on any frame: the bar as it
/// arrives, a taller one replacing it, a queued one following it, and leaving.
/// The page area ends above the bar, so the bar takes its full width.
void main() {
  setUpAll(loadAppFonts);

  const long =
      'Deleted "Comparative literature review on spaced repetition and '
      'retrieval practice". This removes 3 study sessions.';

  /// Frames until nothing moves, checking every one. Returns how many frames
  /// had both a bar and a button.
  Future<int> watch(WidgetTester tester, String when) async {
    var both = 0;
    for (var i = 0; i < 400; i++) {
      final bars = find.descendant(
        of: find.byType(SnackBar),
        matching: find.byType(Material),
      );
      if (bars.evaluate().isNotEmpty) {
        // What shows of the bar: it grows into place inside the SnackBar.
        final shown = tester
            .getRect(bars.first)
            .intersect(tester.getRect(find.byType(SnackBar).first));
        for (final fab in find.byType(FloatingActionButton).evaluate()) {
          final rect = tester.getRect(find.byWidget(fab.widget));
          both++;
          final overlap = shown.intersect(rect);
          expect(
            overlap.width > 0.5 && overlap.height > 0.5,
            isFalse,
            reason: '$when, frame $i: bar $shown over button $rect',
          );
        }
      }
      if (!tester.binding.hasScheduledFrame) break;
      await tester.pump(const Duration(milliseconds: 16));
    }
    return both;
  }

  for (final (width, height) in [
    (360.0, 640.0),
    (390.0, 844.0),
    (599.0, 900.0),
    (600.0, 900.0),
    (900.0, 479.0),
  ]) {
    for (final scale in [1.0, 2.0]) {
      for (final (tab, segment) in [
        ('Today', null),
        ('Tasks', 'Tasks'),
        ('Tasks', 'Subjects'),
      ]) {
        testWidgets('${segment ?? tab} at $width x $height, scale $scale', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pumpApp(tester, width: width, height: height);
          addTearDown(() => tester.pumpWidget(const SizedBox()));
          await goToTab(tester, tab);
          if (segment == 'Subjects') {
            await tester.tap(find.text('Subjects'));
            await tester.pumpAndSettle();
          }
          final messenger = ScaffoldMessenger.of(
            tester.element(find.byType(AdaptiveShell)),
          );
          final context = tester.element(find.byType(AdaptiveShell));

          showConfirmationSnackBar(context, 'Saved');
          await tester.pump();
          var seen = await watch(tester, 'arriving');
          // A taller bar takes its place.
          showConfirmationSnackBar(context, long);
          await tester.pump();
          seen += await watch(tester, 'replaced');
          // And a queued one, taller again, follows when this one leaves.
          messenger.hideCurrentSnackBar();
          messenger.showSnackBar(const SnackBar(content: Text('Short')));
          messenger.showSnackBar(const SnackBar(content: Text('$long Twice.')));
          await tester.pump();
          seen += await watch(tester, 'queued');
          messenger.hideCurrentSnackBar();
          await tester.pump();
          seen += await watch(tester, 'following');
          expect(find.text('$long Twice.'), findsOneWidget);
          final bar = tester.getRect(
            find.descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            ),
          );
          final window = tester.getRect(find.byType(SnackBar));
          expect(
            window.right - bar.right,
            lessThanOrEqualTo(16),
            reason: 'no room kept at the side: $bar in $window',
          );
          messenger.hideCurrentSnackBar();
          await tester.pump();
          seen += await watch(tester, 'leaving');
          if (find.byType(FloatingActionButton).evaluate().isNotEmpty) {
            expect(seen, greaterThan(0));
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
