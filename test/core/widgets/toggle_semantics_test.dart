import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_widgets.dart';
import 'package:semester_os/features/tasks/presentation/widgets/milestone_editor.dart';

import '../../support/ui_helpers.dart';

/// What a screen reader is told about switches and checkboxes. The iOS engine
/// shows a node with a toggled or checked state as a UISwitch and dims it
/// unless the node says it is enabled.
void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light, platform: defaultTargetPlatform),
      home: Scaffold(body: child),
    ),
  );

  testWidgets('a switch is enabled, says its state and toggles', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var value = false;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => SwitchRow(
          label: 'Reminders',
          value: value,
          onChanged: (v) => setState(() => value = v),
        ),
      ),
    );
    for (final expected in [false, true]) {
      final node = tester.getSemantics(find.bySemanticsLabel('Reminders'));
      final flags = node.getSemanticsData().flagsCollection;
      expect(flags.isEnabled, Tristate.isTrue);
      expect(flags.isToggled, expected ? Tristate.isTrue : Tristate.isFalse);
      tester.semantics.tap(find.semantics.byLabel('Reminders'));
      await tester.pumpAndSettle();
      expect(value, !expected);
    }
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('checkboxes are enabled too', (tester) async {
    final handle = tester.ensureSemantics();
    final milestone = MilestoneDraft(title: 'Outline');
    addTearDown(milestone.dispose);
    await pump(
      tester,
      ListView(
        children: [
          CheckRow(
            label: 'Evenings',
            subtitle: 'Every day',
            checked: true,
            onChanged: (_) {},
          ),
          MilestoneEditor(
            drafts: [milestone],
            errors: const {},
            onAdd: () {},
            onChanged: (_) {},
            onMove: (_, _) {},
            onRemove: (_) {},
          ),
        ],
      ),
    );
    final states = <SemanticsData>[];
    bool visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      // A node merged into its parent is not one a screen reader sees.
      if (!node.isMergedIntoParent &&
          data.flagsCollection.isChecked != CheckedState.none) {
        states.add(data);
      }
      node.visitChildren(visit);
      return true;
    }

    visit(
      tester
          .binding
          .renderViews
          .single
          .owner!
          .semanticsOwner!
          .rootSemanticsNode!,
    );
    expect(states, hasLength(2));
    for (final data in states) {
      expect(
        data.flagsCollection.isEnabled,
        Tristate.isTrue,
        reason: data.label,
      );
      expect(data.hasAction(SemanticsAction.tap), isTrue, reason: data.label);
    }
    handle.dispose();
  }, variant: bothPlatforms);
}
