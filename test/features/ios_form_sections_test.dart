import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/form_widgets.dart' show FieldError;
import 'package:semester_os/core/widgets/grouped_list.dart';

import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// On iOS every group of a form is one inset grouped section: all share the
/// same left and right edges and sit the same distance apart. A group that a
/// helper widget builds (the deadline fields, the milestone editor) must not
/// get extra padding from the page around it.
void _expectEvenSections(WidgetTester tester, String screen) {
  final rects = [
    for (final e in find.byType(GroupedSection).evaluate())
      tester.getRect(find.byWidget(e.widget)),
  ]..sort((a, b) => a.top.compareTo(b.top));
  expect(rects.length, greaterThan(1), reason: '$screen has sections');
  for (final r in rects) {
    expect(r.left, rects.first.left, reason: '$screen left edge');
    expect(r.right, rects.first.right, reason: '$screen right edge');
  }
  final gap = rects[1].top - rects[0].bottom;
  for (var i = 1; i < rects.length; i++) {
    expect(
      rects[i].top - rects[i - 1].bottom,
      gap,
      reason: '$screen gap before section $i',
    );
  }
}

final _screens = <(String, bool, Future<void> Function(WidgetTester))>[
  (
    'quick add',
    false,
    (t) async {
      await goToTab(t, 'Tasks');
      await openQuickAdd(t);
    },
  ),
  (
    'new task form, milestone and repeat on',
    false,
    (t) async {
      await goToTab(t, 'Tasks');
      await openNewTaskForm(t);
      await t.ensureVisible(find.text('Add milestone'));
      await t.tap(find.text('Add milestone'));
      await t.pumpAndSettle();
      await tapSwitch(t, 'Repeat weekly');
    },
  ),
  (
    'edit task form with milestones and progress',
    true,
    (t) async {
      await goToTab(t, 'Tasks');
      await scrollTo(t, find.text('Team project'));
      await t.tap(find.text('Team project'));
      await t.pumpAndSettle();
    },
  ),
  (
    'subject form',
    false,
    (t) async {
      await goToTab(t, 'Tasks');
      await tapSegment(t, 'Subjects');
      await tapAdd(t, 'Add subject');
    },
  ),
  ('planning defaults', false, openPlanningDefaults),
];

void main() {
  for (final (w, h, scale) in [
    (400.0, 1600.0, 1.0),
    (360.0, 800.0, 2.0),
    (852.0, 393.0, 1.0),
    (852.0, 393.0, 2.0),
  ]) {
    for (final (name, seed, open) in _screens) {
      testWidgets('$name: sections share edges and gaps at $w×$h, '
          'text ×$scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = await testDatabase(tester, seed: seed);
        await pumpApp(tester, width: w, height: h, database: db);
        await open(tester);
        expect(tester.takeException(), isNull);
        _expectEvenSections(tester, name);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }
  }

  testWidgets('a failed-save message sits on the same inset as the fields '
      'around it, inside the last section', (tester) async {
    final db = await testDatabase(tester);
    await pumpApp(tester, height: 1600, database: db);
    await tester.runAsync(
      () => db.customStatement(
        'CREATE TRIGGER no_tasks BEFORE INSERT ON tasks '
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      ),
    );
    await goToTab(tester, 'Tasks');
    await openQuickAdd(tester);
    await typeInto(tester, 0, 'Essay');
    await tester.tap(find.text('Choose a date'));
    await tester.pumpAndSettle();
    await confirmDatePicker(tester);
    await tapSave(tester);
    final message = find.text(
      "Couldn't save. Nothing was changed. (SEM-DB-003)",
    );
    expect(message, findsOneWidget);
    _expectEvenSections(tester, 'quick add with a failure');
    final section = tester.getRect(
      find.ancestor(of: message, matching: find.byType(GroupedSection)).first,
    );
    final text = tester.getRect(find.byType(FieldError));
    final label = tester.getRect(find.text('Type'));
    expect(text.left, label.left, reason: 'same text inset as the Type row');
    expect(text.right, lessThanOrEqualTo(section.right));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
