import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/insights/presentation/widgets/insight_parts.dart';

import '../../support/insights_ui.dart';
import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';

final _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

/// A week with something in every section, and a suggestion.
Future<void> _full(PlanHarness h) async {
  await seedBasic(h);
  await h.addTask('Late', date: '2026-10-09');
  await finishedTasks(h, 3);
  final long = await h.addTask('Long', date: '2026-10-21', estimate: 6000);
  await studiedSession(h, long.id, '2026-10-09', planned: 495, studied: 495);
}

Future<void> _open(WidgetTester tester, List<String> titles) async {
  for (final title in titles) {
    final row = find.text(title);
    if (row.evaluate().isEmpty) continue;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }
}

/// Columns depend on how wide the navigation really is, and line breaks on the
/// real letter widths, so this file loads real fonts.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  // The Android drawer leaves less room than the iOS tab bar does.
  for (final (width, android, ios) in [
    (320.0, 1, 1),
    (390.0, 1, 1),
    (600.0, 2, 2),
    (700.0, 2, 2),
    (1024.0, 2, 3),
    (1366.0, 3, 3),
  ]) {
    testWidgets(
      '$width wide: columns and reading order',
      (tester) async {
        final columns = debugDefaultTargetPlatformOverride == TargetPlatform.iOS
            ? ios
            : android;
        final h = PlanHarness();
        await tester.runAsync(() => seedBasic(h));
        await pumpInsights(tester, h, width: width);
        expect(tester.takeException(), isNull);
        final at = [
          for (final title in [
            'Last 7 days',
            'Work ahead by subject',
            'Deadlines by week',
            'Estimated and studied time',
            'Not planned yet',
          ])
            // The workload legend says the same words above the section.
            tester.getTopLeft(find.text(title).last),
        ];
        expect({for (final p in at) p.dx.round()}, hasLength(columns));
        // Reading order: across a row, then down.
        for (var i = 1; i < at.length; i++) {
          expect(
            at[i].dy > at[i - 1].dy ||
                (at[i].dy == at[i - 1].dy && at[i].dx > at[i - 1].dx),
            isTrue,
            reason: 'section $i',
          );
        }
      },
      variant: TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );
  }

  for (final width in [320.0, 390.0, 700.0, 1366.0]) {
    for (final scale in [1.0, 1.5, 2.0, 3.0]) {
      testWidgets('no duration is split, $width at $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        // The iOS tab bar does not fit its labels at 3.0 on any screen; that
        // is the shell's, not this page's.
        final report = FlutterError.onError!;
        FlutterError.onError = (details) {
          if (!details.toString().contains('CupertinoTabBar')) report(details);
        };
        final h = PlanHarness();
        await tester.runAsync(() => _full(h));
        await pumpInsights(tester, h, width: width, height: 9000);
        await _open(tester, ['Daily values', 'Overdue', 'Week of Mon 12 Oct']);
        expect(tester.takeException(), isNull);
        var checked = 0;
        final duration = RegExp(r'\d+\s[hm]\b(\s\d+\sm\b)?');
        for (final p in tester.renderObjectList<RenderParagraph>(
          find.byType(RichText),
        )) {
          final text = p.text.toPlainText();
          for (final m in duration.allMatches(text)) {
            checked++;
            final lines = {
              for (final box in p.getBoxesForSelection(
                TextSelection(baseOffset: m.start, extentOffset: m.end),
              ))
                box.top.round(),
            };
            expect(lines, hasLength(1), reason: '"${m[0]}" in "$text"');
          }
        }
        expect(checked, greaterThan(10));
        FlutterError.onError = report;
      }, variant: _both);
    }
  }

  for (final width in [700.0, 1366.0]) {
    testWidgets('screen reader order is section by section, $width', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final h = PlanHarness();
      await tester.runAsync(() => _full(h));
      await pumpInsights(tester, h, width: width, height: 2400);
      final labels = [
        for (final n in tester.semantics.simulatedAccessibilityTraversal())
          n.label,
      ];
      var last = -1;
      // Top and bottom of each section, in order. This week is behind, so
      // the unplanned section leads.
      for (final mark in [
        'usually take',
        'Not now',
        'Not planned yet',
        'beyond your study time',
        'Add study time',
        'Open Plan',
        'Last 7 days',
        'Daily values',
        'Work ahead by subject',
        'Biology,',
        'Deadlines by week',
        'Week of Mon 19 Oct',
        'Estimated and studied time',
        'tasks, estimated',
      ]) {
        final at = labels.indexWhere((l) => l.contains(mark));
        expect(at, greaterThan(last), reason: '$mark in $labels');
        last = at;
      }
      semantics.dispose();
    }, variant: _both);

    testWidgets('Tab goes section by section, $width', (tester) async {
      final h = PlanHarness();
      await tester.runAsync(() => _full(h));
      await pumpInsights(tester, h, width: width, height: 2400);
      String? focused() {
        final context = FocusManager.instance.primaryFocus?.context;
        if (context == null) return null;
        return context.findAncestorWidgetOfExactType<TapRow>()?.label ??
            context.findAncestorWidgetOfExactType<AppButton>()?.label;
      }

      final seen = <String>[];
      for (var i = 0; i < 40; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final at = focused();
        if (at != null && !seen.contains(at)) seen.add(at);
      }
      // A full round, from wherever the first Tab landed.
      final start = seen.indexWhere((l) => l.startsWith('Use '));
      expect(start, isNonNegative, reason: '$seen');
      expect(
        [
          for (final l in [...seen.skip(start), ...seen.take(start)])
            l.split(',').first,
        ],
        [
          nb('Use 2 h 45 m'),
          'Not now',
          'Add study time',
          'Open Plan',
          'Daily values',
          'Overdue',
          'Week of Mon 12 Oct',
          'Week of Mon 19 Oct',
        ],
      );
    }, variant: _both);
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('open rows stay open over resizes and new data', (
      tester,
    ) async {
      final h = PlanHarness();
      await tester.runAsync(() => _full(h));
      await pumpInsights(tester, h, width: 1366, height: 3000);
      await _open(tester, ['Daily values', 'Overdue', 'Week of Mon 19 Oct']);
      void expectOpen(Object at) {
        expect(
          find.textContaining('studied, '),
          findsNWidgets(7),
          reason: '$at',
        );
        expect(find.text('Late'), findsOneWidget, reason: '$at');
        expect(find.text('Long'), findsOneWidget, reason: '$at');
        // The week that was never opened stays shut.
        expect(find.text('Essay'), findsNothing, reason: '$at');
      }

      for (final width in [1366.0, 1024.0, 700.0, 390.0, 1366.0]) {
        tester.view.physicalSize = Size(width, 3000);
        await tester.pumpAndSettle();
        expectOpen(width);
      }
      // A new week ahead of the open one moves its place in the list.
      await tester.runAsync(() => h.addTask('Sooner', date: '2026-10-13'));
      await tester.pumpAndSettle();
      expectOpen('a new task');
    }, variant: TargetPlatformVariant.only(platform));
  }
}
