import 'package:flutter_test/flutter_test.dart';

import '../../support/load_fonts.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Today with open tasks, laid out with the bundled font (the test font is
/// far wider than IBM Plex Sans, so line counts need the real glyphs).
void main() {
  setUpAll(loadAppFonts);

  testWidgets('the supporting text is two lines: the task, then the date with '
      'its distance on one line (no orphaned "Oct")', (tester) async {
    final db = await testDatabase(tester, seed: true);
    await addStudyTimes(tester, db);
    await clearSessions(tester, db);
    await pumpApp(tester, width: 360, height: 1600, database: db);
    final task = find.text('Next deadline: Renew library card');
    final when = find.text('Tue 13 Oct · tomorrow');
    expect(task, findsOneWidget);
    expect(when, findsOneWidget);
    expect(
      tester.getTopLeft(when).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(task).dy),
      reason: 'the date is on its own line under the task',
    );
    // 16/24 type: one line is 24 high.
    expect(tester.getSize(when).height, 24);
    expect(tester.getSize(task).height, 24);
  }, variant: bothPlatforms);

  testWidgets('a long task name wraps in the first line and leaves the date '
      'line alone', (tester) async {
    final db = await testDatabase(tester);
    await addStudyTimes(tester, db);
    await tester.runAsync(
      () => db.customStatement(
        'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
        'estimated_minutes, created_at, updated_at) VALUES '
        "('a', 'Comparative analysis of two sleep studies for the seminar', "
        "'assignment', '2026-10-18', 1439, 60, 1, 1)",
      ),
    );
    await pumpApp(tester, width: 360, height: 1600, database: db);
    final when = find.text('Sun 18 Oct · in 6 days');
    expect(when, findsOneWidget);
    expect(tester.getSize(when).height, 24);
  }, variant: bothPlatforms);
}
