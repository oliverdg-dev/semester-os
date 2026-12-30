import 'package:flutter_test/flutter_test.dart';

import '../../support/load_fonts.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// The paused block keeps its three buttons on one line on a phone. Its own
/// file: the real fonts it needs stay loaded for the whole file.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  for (final width in [360.0, 390.0]) {
    testWidgets('one line of buttons at $width', (tester) async {
      final h = todayHarness();
      await pausedSession(tester, h, await seedEssay(tester, h));
      await pumpToday(tester, h, width: width, settle: true);
      final rows = {
        for (final label in ['Resume', 'Complete', 'More'])
          tester.getCenter(blockText(label)).dy,
      };
      expect(rows, hasLength(1));
    }, variant: bothPlatforms);
  }
}
