import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// A text field is one node for a screen reader: label, value and unit
/// together (VoiceOver used to find two: a label with no value and a value
/// with no label). Checked on every kind of field: the Complete sheet's number,
/// planning defaults and the task form.
List<SemanticsNode> _textFieldNodes(WidgetTester tester) {
  final found = <SemanticsNode>[];
  void visit(SemanticsNode node) {
    if (node.flagsCollection.isTextField) found.add(node);
    node.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  // ignore: deprecated_member_use
  visit(tester.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!);
  return found;
}

void expectOneNodePerField(WidgetTester tester) {
  final nodes = _textFieldNodes(tester);
  expect(
    nodes.length,
    find.byType(EditableText).evaluate().length,
    reason:
        'one semantics node per field: '
        '${[for (final n in nodes) '"${n.label}"="${n.value}"']}',
  );
  for (final n in nodes) {
    expect(n.label, isNotEmpty, reason: 'every field has its label');
  }
}

void main() {
  testWidgets('the Complete sheet minutes: one node with label, unit and '
      'value', (tester) async {
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    await runningSession(tester, h, task, minutesAgo: 25);
    await pumpToday(tester, h);
    final handle = tester.ensureSemantics();
    await tapAndSettle(tester, find.text('Complete'));
    expectOneNodePerField(tester);
    final node = _textFieldNodes(tester).single;
    expect(node.label, 'Minutes studied, minutes');
    expect(node.value, '25');
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('planning defaults: one node per number field', (tester) async {
    final h = todayHarness();
    await pumpToday(tester, h, settle: true);
    final handle = tester.ensureSemantics();
    await openPlanningDefaults(tester);
    expect(find.byType(EditableText), findsWidgets);
    expectOneNodePerField(tester);
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('the task form: one node per field', (tester) async {
    final h = todayHarness();
    await pumpToday(tester, h, settle: true);
    final handle = tester.ensureSemantics();
    await goToTab(tester, 'Tasks');
    await openNewTaskForm(tester);
    expect(find.byType(EditableText), findsWidgets);
    expectOneNodePerField(tester);
    handle.dispose();
  }, variant: bothPlatforms);
}
