import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// What a screen reader gets from the Plan tab's upcoming sessions (one node
/// per session, the day a header) and from Today's deadline rows (buttons).
void main() {
  group('Plan: upcoming sessions', () {
    Future<void> openAgenda(WidgetTester tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      final ids = await seedStudent(tester, h);
      await tester.runAsync(() async {
        await h.addSession(ids.essay, '2026-10-13', 16, 0);
        await h.addSession(ids.reading, '2026-10-13', 17, 30, minutes: 45);
        await h.addSession(ids.essay, '2026-10-14', 16, 0, pinned: true);
      });
      // Text at 1.3 and up is the agenda of every upcoming day.
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPlan(tester, h, height: 1600);
    }

    testWidgets('each session is its own node: title, then date and time', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openAgenda(tester);
      final essay = find.bySemanticsLabel(RegExp('^Essay, Tue 13 Oct, '));
      expect(essay, findsOneWidget);
      expect(
        tester.getSemantics(essay).label,
        'Essay, Tue 13 Oct, 16:00 to 17:00, planned',
      );
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(RegExp('^Reading, Tue ')))
            .label,
        'Reading, Tue 13 Oct, 17:30 to 18:15, planned',
      );
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(RegExp('^Essay, Wed 14 Oct, ')))
            .label,
        'Essay, Wed 14 Oct, 16:00 to 17:00, pinned, planned',
      );
      // Nothing is run together: no node names two sessions.
      final merged = find.bySemanticsLabel(RegExp('Essay.*Reading'));
      expect(merged, findsNothing);
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('the day is a header node of its own', (tester) async {
      final handle = tester.ensureSemantics();
      await openAgenda(tester);
      final day = tester.getSemantics(
        find.bySemanticsLabel('Tomorrow, Tue 13 Oct'),
      );
      expect(day.label, 'Tomorrow, Tue 13 Oct');
      expect(day, isSemantics(label: 'Tomorrow, Tue 13 Oct', isHeader: true));
      handle.dispose();
    }, variant: bothPlatforms);
  });

  group('Today: deadline rows', () {
    testWidgets('a row is a button that opens the task', (tester) async {
      final handle = tester.ensureSemantics();
      final db = await testDatabase(tester);
      await tester.runAsync(() async {
        await db.customStatement(
          'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) '
          "VALUES ('t0', 'Lab report', 'assignment', '2026-10-20', 1439, 60, 1, 1)",
        );
      });
      await pumpApp(tester, height: 1600, database: db);
      final row = find.ancestor(
        of: find.text('Lab report').last,
        matching: find.byType(InkWell),
      );
      expect(
        tester.getSemantics(row.first),
        isSemantics(isButton: true, hasTapAction: true),
      );
      handle.dispose();
    }, variant: bothPlatforms);
  });
}
