import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// Tab and Shift+Tab through the grid with its days pinned above the hours.
void main() {
  // One title per block, so the focused one can be told apart.
  const sessions = [
    ('2026-10-12', 6), // missed
    ('2026-10-12', 9),
    ('2026-10-12', 13),
    ('2026-10-12', 20),
    ('2026-10-13', 8),
    ('2026-10-13', 15),
    ('2026-10-13', 21),
    ('2026-10-14', 10),
    ('2026-10-14', 18),
  ];
  final blocks = {for (var i = 0; i < sessions.length; i++) 'S$i'};

  Future<void> open(WidgetTester tester, double width, double height) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    h.setLocalNow('2026-10-12', 9);
    await tester.runAsync(() async {
      for (var i = 0; i < sessions.length; i++) {
        final t = await h.addTask('S$i', estimate: 60);
        await h.addSession(t.id, sessions[i].$1, sessions[i].$2, 0);
      }
      // One unplanned task, so the tray has its button.
      await h.addTask('Lab');
    });
    await pumpPlan(tester, h, width: width, height: height);
  }

  /// Every text under the focused control.
  Set<String> focused() {
    final texts = <String>{};
    void visit(Element e) {
      final w = e.widget;
      if (w is Text && w.data != null) texts.add(w.data!);
      if (w is Tooltip && w.message != null) texts.add(w.message!);
      e.visitChildren(visit);
    }

    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return texts;
    visit(context as Element);
    context.visitAncestorElements((e) {
      final w = e.widget;
      if (w is Tooltip && w.message != null) texts.add(w.message!);
      return w is! IconButton;
    });
    return texts;
  }

  /// The block with the focus, or null.
  String? focusedBlock() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context?.findAncestorWidgetOfExactType<CustomPaint>() == null) {
      return null;
    }
    final names = focused().intersection(blocks);
    return names.length == 1 ? names.single : null;
  }

  Future<List<Set<String>>> walk(
    WidgetTester tester, {
    required bool back,
  }) async {
    final seen = [focused()]; // where the walk starts counts
    for (var i = 0; i < 60; i++) {
      if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      seen.add(focused());
      final name = focusedBlock();
      if (name == null) continue;
      // In sight, clear of the pinned days.
      final ink = FocusManager.instance.primaryFocus!.context!;
      final box = ink.findRenderObject()! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      final head = tester.getRect(
        find
            .ancestor(
              of: find.descendant(of: gridFinder, matching: find.text('13')),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(rect.top, greaterThanOrEqualTo(head.bottom - 1), reason: name);
      expect(
        rect.bottom,
        lessThanOrEqualTo(tester.view.physicalSize.height + 1),
        reason: name,
      );
    }
    return seen;
  }

  for (final (width, height) in [
    (700.0, 900.0),
    (1024.0, 768.0),
    (1024.0, 500.0),
  ]) {
    for (final top in [true, false]) {
      testWidgets('Tab and Shift+Tab reach everything, $width x $height, from '
          '${top ? 'the top' : 'where it opened'}', (tester) async {
        await open(tester, width, height);
        if (top) {
          Scrollable.of(
            tester.element(gridFinder),
            axis: Axis.vertical,
          ).position.jumpTo(0);
          await tester.pumpAndSettle();
        }
        for (final back in [false, true]) {
          // Back from the end: the list below the grid is built lazily, so
          // Shift+Tab from the top cannot wrap to a toggle not yet there.
          for (
            var i = 0;
            back && i < 60 && !focused().any((t) => t.startsWith('Missed'));
            i++
          ) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
          }
          final seen = await walk(tester, back: back);
          final all = seen.expand((s) => s).toSet();
          if (!back) {
            // The bar (and the days) before the sessions, scrolled or not.
            final first = seen.indexWhere((t) => t.contains('S0'), 1);
            expect(
              seen[first - 1].any((t) => t.startsWith('Next ')),
              isTrue,
              reason: 'order',
            );
            // Then every session and the tray, before the bar comes round again.
            final tray = seen.indexWhere(
              (t) => t.contains(PlanCopy.addStudyTime),
              first,
            );
            final turn = seen.sublist(first, tray + 1);
            expect(turn.expand((s) => s).toSet(), containsAll(blocks));
            expect(
              turn.expand((s) => s).where((t) => t.startsWith('Next ')),
              isEmpty,
              reason: 'back to the bar too early',
            );
          }
          final way = back ? 'Shift+Tab' : 'Tab';
          expect(all.intersection(blocks), blocks, reason: way);
          expect(all, contains(PlanCopy.addStudyTime), reason: way);
          expect(all.any((t) => t.startsWith('Missed')), isTrue, reason: way);
          // Out of the grid too: nothing holds the focus in.
          expect(all, contains(PlanCopy.updatePlan), reason: way);
          expect(all.any((t) => t.startsWith('Next ')), isTrue, reason: way);
        }
      }, variant: bothPlatforms);
    }
  }

  testWidgets('Shift+Tab reaches the tray beside overlapping sessions', (
    tester,
  ) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    h.setLocalNow('2026-10-12', 9);
    await tester.runAsync(() async {
      for (var day = 12; day <= 18; day++) {
        for (var lane = 0; lane < 3; lane++) {
          final t = await h.addTask('D$day$lane', estimate: 60);
          await h.addSession(t.id, '2026-10-$day', 10, 0);
        }
      }
      await h.addTask('Lab');
    });
    await pumpPlan(tester, h, width: 1024, height: 768);
    final seen = <String>{};
    for (var i = 0; i < 60; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      seen.addAll(focused());
    }
    expect(seen, contains('D120'));
    expect(seen, contains(PlanCopy.addStudyTime));
  }, variant: bothPlatforms);
}
