import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/undo_token.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:semester_os/features/availability/data/availability_repository.dart';
import 'package:semester_os/features/availability/presentation/study_times_screen.dart';

import '../support/load_fonts.dart';
import '../support/pump_app.dart';
import '../support/session_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// The Undo snackbar on the smallest phone at the largest text, with the real
/// fonts: it fits, Undo can be tapped, and the words are still announced.
void main() {
  setUpAll(loadAppFonts);

  for (final size in const [Size(320, 568), Size(568, 320)]) {
    testWidgets('text 3.0 at $size', (tester) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final handle = tester.ensureSemantics();
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, width: 400, height: 900, database: db);
      await goToTab(tester, 'Tasks');
      await rowAction(tester, name: 'Renew library card', action: 'Delete');
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 3;
      await tester.pumpAndSettle();
      // A landscape phone has no room for the iOS tab bar at this size.
      tester.takeException();
      await tester.ensureVisible(find.text('Delete').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      var node = tester.getSemantics(
        find.bySemanticsLabel('Task deleted. Undo available.').first,
      );
      while (!node.flagsCollection.isLiveRegion && node.parent != null) {
        node = node.parent!;
      }
      expect(node.label, 'Task deleted. Undo available.');
      if (size.height > size.width) {
        expect(tester.takeException(), isNull);
        final bar = tester.getRect(find.byType(SnackBar));
        expect(bar.top, greaterThanOrEqualTo(0));
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
      }
      handle.dispose();
    }, variant: bothPlatforms);
  }

  // Rotated while the bar shows, at large text.
  for (final (from, to) in const [
    (Size(320, 568), Size(568, 320)),
    (Size(360, 740), Size(740, 360)),
    (Size(390, 844), Size(844, 390)),
  ]) {
    for (final message in const [
      "Couldn't save. Nothing was changed. (SEM-DB-003)",
      '${AvailabilityRepository.undoOverlapMessage} (SEM-DATA-001)',
    ]) {
      testWidgets('rotating $from to $to: ${message.length} characters', (
        tester,
      ) async {
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final token = await _bar(tester, message, from, scale: 3);
        for (final size in [to, from, to]) {
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          _expectUsable(tester, size);
          expect(token.isActive, isTrue);
        }
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(token.isActive, isFalse);
        expect(find.byType(SnackBar), findsNothing);
      }, variant: bothPlatforms);
    }
  }

  testWidgets('the text size crossing 1.3 while the bar shows', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final token = await _bar(tester, 'Task deleted', const Size(360, 740));
    bool under() =>
        tester.getTopLeft(find.text('Undo')).dy >
        tester.getBottomLeft(find.text('Task deleted')).dy - 1;
    expect(under(), isFalse);
    for (final scale in [3.0, 1.0, 1.3, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpAndSettle();
      _expectUsable(tester, const Size(360, 740));
      expect(under(), scale > 1.3, reason: '$scale');
      expect(token.isActive, isTrue);
    }
  }, variant: bothPlatforms);

  testWidgets('short landscape: a page pushed in Today above the mini bar', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = todayHarness();
    await pausedSession(tester, h, await seedEssay(tester, h));
    await pumpToday(tester, h);
    await pushRoute(tester, Routes.studyTimes(Routes.today));
    tester.view.physicalSize = const Size(568, 320);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await settleUi(tester);
    expect(barShown(tester), isTrue);
    final page = tester.element(find.byType(StudyTimesScreen));
    final token = UndoToken('x', () async {});
    showUndoSnackBar(
      page,
      tester.allElements.firstWhere((e) => e is WidgetRef) as WidgetRef,
      message: 'Study time deleted',
      token: token,
    );
    await settleUi(tester);
    _expectUsable(tester, const Size(568, 320));
  }, variant: bothPlatforms);

  for (final size in const [Size(800, 1200), Size(900, 700)]) {
    testWidgets('large text at $size: Undo beside the message', (tester) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _bar(tester, 'Task deleted', size, scale: 2);
      _expectUsable(tester, size);
      expect(
        tester.getTopLeft(find.text('Undo')).dy,
        lessThan(tester.getBottomLeft(find.text('Task deleted')).dy - 1),
      );
    }, variant: bothPlatforms);
  }

  // The last rows of a page must stay reachable while the bar stays.
  for (final scale in [1.0, 2.0]) {
    testWidgets('screen reader, text $scale: the page ends at the bar', (
      tester,
    ) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      void screenReader(bool on) =>
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(accessibleNavigation: on);
      double pageBottom() => tester
          .getRect(
            find
                .descendant(
                  of: find.byType(SnackBarReflow),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .bottom;
      void expectClear(String reason) {
        final top = tester
            .getRect(
              find
                  .descendant(
                    of: find.byType(SnackBar),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .top;
        expect(pageBottom(), lessThanOrEqualTo(top + 0.5), reason: reason);
        expect(pageBottom(), greaterThan(top - 24), reason: reason);
      }

      screenReader(true);
      final db = await testDatabase(tester, seed: true);
      await pumpApp(tester, width: 390, height: 700, database: db);
      await goToTab(tester, 'Tasks');
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpAndSettle();
      final before = pageBottom();
      final page = tester.element(find.byType(SnackBarReflow).first);
      final ref =
          tester.allElements.firstWhere((e) => e is WidgetRef) as WidgetRef;
      final token = UndoToken('x', () async {});
      showUndoSnackBar(page, ref, message: 'Task deleted', token: token);
      await tester.pumpAndSettle();
      expectClear('screen reader on');
      screenReader(false);
      await tester.pumpAndSettle();
      expectClear('switched off');
      screenReader(true);
      await tester.pumpAndSettle();
      expectClear('switched on again');
      token.expire();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(pageBottom(), before, reason: 'the space is given back');
    }, variant: bothPlatforms);
  }
}

void _expectUsable(WidgetTester tester, Size size) {
  expect(tester.takeException(), isNull, reason: '$size');
  final bar = tester.getRect(find.byType(SnackBar));
  expect(bar.top, greaterThanOrEqualTo(0), reason: '$size');
  expect(find.text('Undo').hitTestable(), findsOneWidget, reason: '$size');
}

/// The app at [size] with an Undo bar saying [message].
Future<UndoToken> _bar(
  WidgetTester tester,
  String message,
  Size size, {
  double scale = 1,
}) async {
  final db = await testDatabase(tester, seed: true);
  await pumpApp(tester, width: size.width, height: size.height, database: db);
  await goToTab(tester, 'Tasks');
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  await tester.pumpAndSettle();
  tester.takeException();
  final page = tester.allElements.firstWhere(
    (e) =>
        e is WidgetRef && e.findAncestorWidgetOfExactType<Scaffold>() != null,
  );
  final token = UndoToken('x', () async {});
  showUndoSnackBar(page, page as WidgetRef, message: message, token: token);
  await tester.pumpAndSettle();
  return token;
}
