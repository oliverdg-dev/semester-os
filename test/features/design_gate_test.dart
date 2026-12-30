import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// The BD5 design gate for Phase 2 (impeccable critique 2026-10-13): the form
/// and settings screens meet the platform accessibility guidelines on both
/// platforms, and at text scale 2.0 no label is cut off.

/// One screen to open, from a freshly pumped app.
class _Screen {
  const _Screen(
    this.name,
    this.open, {
    this.seed = false,
    this.labels = const [],
  });

  final String name;

  /// Texts that must be on screen in full, exactly as written.
  final List<String> labels;
  final Future<void> Function(WidgetTester tester) open;
  final bool seed;
}

Future<void> _tasksTab(WidgetTester tester) => goToTab(tester, 'Tasks');

final _screens = [
  _Screen('Today', (tester) async {}, seed: true),
  _Screen('Tasks list', _tasksTab, seed: true),
  _Screen('Subjects list', (tester) async {
    await _tasksTab(tester);
    await tapSegment(tester, 'Subjects');
  }, seed: true),
  _Screen(
    'quick add',
    (tester) async {
      await _tasksTab(tester);
      await openQuickAdd(tester);
    },
    labels: [
      'Title',
      'Deadline',
      'Time (optional)',
      'Type',
      'Plans 2 h. Change in Settings.',
    ],
  ),
  _Screen(
    'full task form',
    (tester) async {
      await _tasksTab(tester);
      await openNewTaskForm(tester);
    },
    labels: [
      'Title',
      'Deadline',
      'End of day',
      'Subject',
      'Type',
      'Estimate',
      'Priority',
      'More details',
      'Grade weight (optional)',
      'Description (optional)',
      'Milestones',
      'Repeat weekly',
    ],
  ),
  _Screen('edit task form', (tester) async {
    await _tasksTab(tester);
    await scrollTo(tester, find.text('Team project'));
    await tester.tap(find.text('Team project'));
    await tester.pumpAndSettle();
  }, seed: true),
  _Screen('subject form', (tester) async {
    await _tasksTab(tester);
    await tapSegment(tester, 'Subjects');
    await tapAdd(tester, 'Add subject');
  }, labels: ['Name', 'Course code (optional)', 'Color']),
  _Screen(
    'Settings',
    (tester) async {
      await tester.tap(
        isIos
            ? find.bySemanticsLabel('Settings').first
            : find.byTooltip('Settings'),
      );
      await tester.pumpAndSettle();
    },
    labels: [
      'Planning defaults',
      'Session length, daily limit, estimates and week start',
      'About & diagnostics',
      'Version, data format and recent error codes',
    ],
  ),
  _Screen(
    'Planning defaults',
    openPlanningDefaults,
    labels: [
      'Estimates by type (minutes)',
      'Assignment',
      'Project',
      'Quiz',
      'Exam',
      'Reading',
      'Other',
      'Week starts on',
      'When to suggest a new plan',
      'Changes by at least',
      'And at least',
    ],
  ),
];

void main() {
  group('accessibility guidelines', () {
    for (final screen in _screens) {
      testWidgets('${screen.name}: tap targets, labels and text contrast', (
        tester,
      ) async {
        final db = await testDatabase(tester, seed: screen.seed);
        await pumpApp(tester, height: 1600, database: db);
        await screen.open(tester);
        final handle = tester.ensureSemantics();
        await expectLater(
          tester,
          meetsGuideline(
            isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
          ),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      }, variant: bothPlatforms);
    }
  });

  group('no label is cut off at text scale 2.0', () {
    for (final (w, h) in [(360.0, 800.0), (852.0, 393.0)]) {
      for (final screen in _screens) {
        testWidgets('${screen.name} at $w×$h', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = 2.0;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final db = await testDatabase(tester, seed: screen.seed);
          await pumpApp(tester, width: w, height: h, database: db);
          await screen.open(tester);
          expect(tester.takeException(), isNull, reason: screen.name);
          expectNoTruncation(tester, reason: screen.name);
          for (final label in screen.labels) {
            // The whole text is there (a label wraps, it is never shortened).
            // A lazy list builds a row only once it is near.
            if (find.text(label).evaluate().isEmpty) {
              await scrollTo(tester, find.text(label));
            }
            await tester.ensureVisible(find.text(label).first);
            expect(find.text(label), findsOneWidget, reason: label);
          }
          expectNoTruncation(tester, reason: '${screen.name} after scrolling');
        }, variant: bothPlatforms);
      }
    }
  });

  group('iOS settings sections', () {
    testWidgets('headers are 13 pt regular system text, sentence case, '
        'announced as headings', (tester) async {
      await pumpApp(tester, height: 1600);
      await tester.tap(find.bySemanticsLabel('Settings').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('About & diagnostics'));
      await tester.pumpAndSettle();
      final handle = tester.ensureSemantics();
      for (final header in ['This app', 'Diagnostics']) {
        final style = tester.widget<Text>(find.text(header)).style!;
        expect(style.fontSize, 13, reason: header);
        expect(style.fontWeight, FontWeight.w400, reason: header);
        expect(style.fontFamily, 'CupertinoSystemText', reason: header);
        expect(find.text(header.toUpperCase()), findsNothing);
        expect(
          tester.getSemantics(find.text(header)).flagsCollection.isHeader,
          isTrue,
          reason: header,
        );
      }
      handle.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a row title wraps at 2.0 instead of truncating', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(tester, width: 360, height: 800);
      await tester.tap(find.bySemanticsLabel('Settings').first);
      await tester.pumpAndSettle();
      const subtitle = 'Session length, daily limit, estimates and week start';
      expect(find.text(subtitle), findsOneWidget);
      final lines =
          tester.getSize(find.text(subtitle)).height /
          tester.getSize(find.text('Planning defaults')).height;
      expect(lines, greaterThan(1), reason: 'the subtitle takes several lines');
      expectNoTruncation(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });
}
