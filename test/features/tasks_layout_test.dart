import 'package:flutter_test/flutter_test.dart';

import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// Every Phase 2 screen and dialog at text scale 2.0 on a narrow portrait
/// phone and a landscape phone (RESPONSIVE_DESIGN §4): nothing may overflow.
void main() {
  for (final (w, h) in [(360.0, 800.0), (852.0, 393.0)]) {
    group('text scale 2.0 at $w×$h', () {
      Future<void> open(WidgetTester tester, {bool seed = true}) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = await testDatabase(tester, seed: seed);
        await pumpApp(tester, width: w, height: h, database: db);
        await goToTab(tester, 'Tasks');
        expect(tester.takeException(), isNull, reason: 'task list');
      }

      testWidgets('task list and subject list', (tester) async {
        await open(tester);
        await tapSegment(tester, 'Subjects');
        expect(find.text('MATH 201'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'subject list');
      }, variant: bothPlatforms);

      testWidgets('empty states', (tester) async {
        await open(tester, seed: false);
        expect(find.text('Nothing due yet'), findsOneWidget);
        await tapSegment(tester, 'Subjects');
        expect(find.text('No subjects yet'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'empty states');
      }, variant: bothPlatforms);

      testWidgets('row menu, task delete confirmation, Undo snackbar', (
        tester,
      ) async {
        await open(tester);
        final more = find.byTooltip('More actions for Problem set 5');
        await tester.ensureVisible(more);
        await tester.pumpAndSettle();
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'row menu');
        await tapSheetAction(tester, 'Delete');
        expect(find.textContaining('This removes'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'confirmation');
        await tapDialogButton(tester, 'Delete');
        expect(find.text('Undo'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'snackbar');
      }, variant: bothPlatforms);

      testWidgets('subject delete: choice and plain confirmation', (
        tester,
      ) async {
        await open(tester);
        await tapSegment(tester, 'Subjects');
        await rowAction(tester, name: 'Calculus II', action: 'Delete');
        expect(find.text('Delete its tasks too'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'choice');
      }, variant: bothPlatforms);

      testWidgets('subject delete without tasks', (tester) async {
        await open(tester, seed: false);
        await tapSegment(tester, 'Subjects');
        await tapAdd(tester, 'Add subject');
        await typeInto(tester, 0, 'Art History');
        await tapSave(tester);
        await rowAction(tester, name: 'Art History', action: 'Delete');
        expect(find.text('This subject has no tasks.'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'plain confirmation');
      }, variant: bothPlatforms);

      testWidgets('task form with errors and the subject form', (tester) async {
        await open(tester, seed: false);
        await tapAdd(tester, 'Add task');
        await tapSave(tester);
        expect(find.text('Enter a title.'), findsOneWidget);
        expect(find.text('Choose a deadline.'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'task form');
        await tester.ensureVisible(find.text('Assignment'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Assignment'));
        await tester.pumpAndSettle();
        expect(find.text('Reading'), findsOneWidget, reason: 'picker opened');
        expect(tester.takeException(), isNull, reason: 'type picker');
      }, variant: bothPlatforms);

      testWidgets('subject form with errors and the palette', (tester) async {
        await open(tester, seed: false);
        await tapSegment(tester, 'Subjects');
        await tapAdd(tester, 'Add subject');
        await tapSave(tester);
        expect(find.text('Enter a name.'), findsOneWidget);
        expect(find.bySemanticsLabel('Brown'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'subject form');
      }, variant: bothPlatforms);
    });
  }
}
