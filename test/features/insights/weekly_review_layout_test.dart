import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/review_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// Nothing overflows but the iOS tab bar, whose labels already do at 3.0 text
/// on a narrow or short window (not this feature's; the probe showed it with no
/// card on screen).
void _expectNoOverflow(WidgetTester tester) {
  final bad = <String>[];
  for (final e in tester.allElements) {
    final r = e.renderObject;
    if (e is! RenderObjectElement ||
        !r!.toStringShort().contains('OVERFLOWING') ||
        e.findAncestorWidgetOfExactType<CupertinoTabBar>() != null) {
      continue;
    }
    bad.add('${r.debugCreator}');
  }
  expect(bad, isEmpty);
  tester.takeException();
}

Future<PlanHarness> _seeded(WidgetTester tester) async {
  final h = todayHarness();
  await tester.runAsync(() async {
    final essay = await seedReview(h);
    // 1 h 30 m more than planned: a duration with two units on the line.
    await h.tasks.complete(essay);
    await h.addTask(longTitle, date: '2026-10-16');
    await h.addTask('Late', date: '2026-10-09');
  });
  return h;
}

/// Scrolls the review until [f] is built and on screen: its rows are lazy.
Future<void> reach(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.ensureVisible(f);
}

/// No duration is split across two lines.
void _expectDurationsWhole(WidgetTester tester) {
  for (final p in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = p.text.toPlainText();
    for (final m in RegExp('\\d+\u00a0[hm]').allMatches(text)) {
      final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: m.start, extentOffset: m.end),
      );
      expect(
        boxes.map((b) => b.top.round()).toSet(),
        hasLength(1),
        reason: text,
      );
    }
  }
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  for (final (width, height) in [
    (320.0, 568.0),
    (320.0, 640.0),
    (390.0, 844.0),
    (600.0, 900.0),
    (840.0, 900.0),
    (1366.0, 1024.0),
    (852.0, 393.0),
  ]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      testWidgets('$width x $height at $scale: Today card, review and Plan '
          'entry', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = await _seeded(tester);
        await pumpHome(tester, h, width: width, height: height);

        final errors = <String>[];
        final old = FlutterError.onError!;
        FlutterError.onError = (d) {
          errors.add(d.toString());
          old(d);
        };
        addTearDown(() => FlutterError.onError = old);
        await tester.ensureVisible(find.text('Dismiss'));
        await tester.pumpAndSettle();
        for (final e in errors) {
          debugPrint(e);
        }
        FlutterError.onError = old;
        _expectNoOverflow(tester);
        expectNoTruncation(tester);
        _expectDurationsWhole(tester);

        await tapText(tester, 'Open review');
        _expectNoOverflow(tester);
        expectNoTruncation(tester);
        _expectDurationsWhole(tester);
        // Pinned, or in the scroll where the window is too short to pin it.
        await reach(tester, find.text('Plan this week'));
        await tester.pumpAndSettle();
        expect(find.text('Plan this week').hitTestable(), findsOneWidget);
        await reach(tester, find.text('Late'));
        await tester.pumpAndSettle();
        expect(find.text('Late').hitTestable(), findsOneWidget);
        await systemBack(tester);

        await goToTab(tester, 'Plan');
        await tester.ensureVisible(find.text('Weekly review'));
        await tester.pumpAndSettle();
        expect(find.text('Weekly review').hitTestable(), findsOneWidget);
        _expectNoOverflow(tester);
        // The time grid's blocks shorten a subject by design.
        expectNoTruncation(tester, ellipsized: {'Biology'});
      }, variant: bothPlatforms);
    }
  }

  testWidgets('the card has a region of its own only where there is room', (
    tester,
  ) async {
    final h = await _seeded(tester);
    await pumpHome(tester, h, width: 1366, height: 1024);
    // Beside the deadlines column, level with the top of the page.
    expect(
      tester.getTopLeft(find.text('Open review')).dx,
      greaterThan(tester.getTopRight(find.text('Next deadlines')).dx),
    );
    expect(tester.getTopLeft(find.text('Open review')).dy, lessThan(400));
    for (final width in [390.0, 700.0, 840.0]) {
      tester.view.physicalSize = Size(width, 2000);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Open review')).dy,
        greaterThan(tester.getBottomLeft(find.text('Next deadlines')).dy),
        reason: '$width',
      );
    }
  }, variant: bothPlatforms);

  for (final width in [400.0, 1366.0]) {
    testWidgets('focus: Open review then Dismiss, after the page, at $width', (
      tester,
    ) async {
      final h = await _seeded(tester);
      await pumpHome(tester, h, width: width, height: 1400);
      final seen = <String>[];
      for (var i = 0; i < 30; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final context = FocusManager.instance.primaryFocus?.context;
        if (context == null) continue;
        final words = find.descendant(
          of: find.byWidget(context.widget),
          matching: find.byType(Text),
        );
        for (final t in tester.widgetList<Text>(words)) {
          if (t.data != null) seen.add(t.data!);
        }
      }
      final open = seen.indexOf('Open review');
      expect(open, greaterThan(-1), reason: '$seen');
      expect(seen.indexOf('Dismiss'), greaterThan(open));
      expect(seen.indexOf('Late'), inInclusiveRange(0, open - 1));
    }, variant: bothPlatforms);
  }
}
