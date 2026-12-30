import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/widgets/unsaved_changes_guard.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_sheets.dart';
import 'package:semester_os/features/settings/application/settings_providers.dart';
import 'package:semester_os/features/settings/data/settings_repository.dart';
import 'package:semester_os/features/settings/domain/planning_defaults.dart';
import 'package:semester_os/features/tasks/presentation/quick_add_sheet.dart';

import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Escape on the Complete, Skip and quick add sheets does what their Cancel
/// does: never while a save runs, never past the discard question, and never
/// closing the page under the sheet.
Future<void> escape(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

/// Two presses before a frame can be drawn between them.
Future<void> escapeTwice(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

EditableTextState field(WidgetTester tester) =>
    tester.state<EditableTextState>(find.byType(EditableText).first);

/// Selects in the first field and opens its cut and paste menu.
Future<void> showMenu(WidgetTester tester) async {
  await tester.longPress(find.byType(EditableText).first);
  await tester.pumpAndSettle();
  expect(field(tester).selectionOverlay!.toolbarIsVisible, isTrue);
}

class Sheet {
  final results = <bool>[];
  final saves = <int>[];
  Completer<void> gate = Completer<void>()..complete();
}

/// A pushed page over a home page, with the sheet open on it, so a second pop
/// would be seen.
Future<Sheet> open(
  WidgetTester tester, {
  required bool skip,
  int prefill = 25,
}) async {
  setWindowSize(tester, 400);
  final sheet = Sheet();
  Future<void> save(int minutes) async {
    sheet.saves.add(minutes);
    await sheet.gate.future;
  }

  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildTheme(Brightness.light, platform: defaultTargetPlatform),
        home: const Scaffold(body: Text('home')),
      ),
    ),
  );
  unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => sheet.results.add(
                  skip
                      ? await showSkipSheet(
                          context,
                          studiedPrefill: prefill,
                          onSave: save,
                        )
                      : await showCompleteSheet(
                          context,
                          prefillMinutes: prefill,
                          onSave: save,
                        ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return sheet;
}

void expectCancelled(Sheet sheet, String title) {
  expect(find.text(title), findsNothing);
  expect(sheet.results, [false]);
  expect(sheet.saves, isEmpty);
  expect(find.text('Open'), findsOneWidget, reason: 'the page under stays');
}

/// Planning defaults that answer only when the test lets them: a save that is
/// still running.
class _SlowSettings extends SettingsRepository {
  _SlowSettings(super.db) : super(clock: const Clock());

  final gate = Completer<void>();

  @override
  Future<PlanningDefaults> planningDefaults() async {
    await gate.future;
    return PlanningDefaults.standard;
  }
}

void main() {
  testWidgets('Complete: Escape in the focused field cancels', (tester) async {
    final sheet = await open(tester, skip: false);
    await tester.tap(find.byType(EditableText));
    await tester.enterText(find.byType(EditableText), '40');
    await escape(tester);
    expectCancelled(sheet, SessionCopy.completeTitle);
  }, variant: bothPlatforms);

  testWidgets('Complete: Escape closes the field\'s menu first, and a held key '
      'closes only that', (tester) async {
    final sheet = await open(tester, skip: false);
    await tester.enterText(find.byType(EditableText), '40');
    await tester.pump();
    await showMenu(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field(tester).selectionOverlay!.toolbarIsVisible, isFalse);
    expect(field(tester).textEditingValue.text, '40');
    expect(sheet.results, isEmpty);
    await escape(tester);
    expectCancelled(sheet, SessionCopy.completeTitle);
  }, variant: bothPlatforms);

  testWidgets('Complete: with selection handles and no menu Escape cancels', (
    tester,
  ) async {
    final sheet = await open(tester, skip: false);
    await showMenu(tester);
    field(tester).hideToolbar(false);
    await tester.pumpAndSettle();
    expect(field(tester).selectionOverlay!.handlesAreVisible, isTrue);
    await escape(tester);
    expectCancelled(sheet, SessionCopy.completeTitle);
  }, variant: bothPlatforms);

  testWidgets('Complete: Escape after the field gave up the focus', (
    tester,
  ) async {
    final sheet = await open(tester, skip: false);
    await tester.tap(find.byType(EditableText));
    await tester.enterText(find.byType(EditableText), 'many');
    // Done with a value that is refused: the sheet stays, the field lets go.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(SessionCopy.completeTitle), findsOneWidget);
    await escape(tester);
    expectCancelled(sheet, SessionCopy.completeTitle);
  }, variant: bothPlatforms);

  testWidgets('Complete: Escape twice quickly closes only the sheet', (
    tester,
  ) async {
    final sheet = await open(tester, skip: false);
    await escapeTwice(tester);
    expectCancelled(sheet, SessionCopy.completeTitle);
  }, variant: bothPlatforms);

  testWidgets('Complete: a key held from the save never cancels', (
    tester,
  ) async {
    final sheet = await open(tester, skip: false);
    sheet.gate = Completer<void>();
    await tester.tap(find.text(SessionCopy.save));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(sheet.results, isEmpty);
    // The save fails while the key is still down.
    sheet.gate.completeError(StateError('disk'));
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    expect(find.text(SessionCopy.completeTitle), findsOneWidget);
    expect(sheet.results, isEmpty);
    await escape(tester);
    expect(sheet.results, [false]);
  }, variant: bothPlatforms);

  testWidgets('Skip: Escape does nothing while saving', (tester) async {
    final sheet = await open(tester, skip: true);
    sheet.gate = Completer<void>();
    await tester.tap(find.text(SessionCopy.skipAction));
    await tester.pump();
    await escapeTwice(tester);
    expect(find.text(SessionCopy.skipTitle), findsOneWidget);
    expect(sheet.results, isEmpty);
    sheet.gate.complete();
    await tester.pumpAndSettle();
    expect(sheet.results, [true]);
    expect(sheet.saves, [25]);
  }, variant: bothPlatforms);

  testWidgets('Skip "Didn\'t start", with no field: Escape cancels', (
    tester,
  ) async {
    final sheet = await open(tester, skip: true, prefill: 0);
    expect(find.byType(EditableText), findsNothing);
    await escape(tester);
    expectCancelled(sheet, SessionCopy.skipTitle);
  }, variant: bothPlatforms);

  group('quick add', () {
    Future<void> openSheet(
      WidgetTester tester, {
      AppDatabase? database,
      SettingsRepository? settings,
    }) async {
      await pumpApp(
        tester,
        database: database,
        overrides: [
          if (settings != null)
            settingsRepositoryProvider.overrideWithValue(settings),
        ],
      );
      await goToTab(tester, 'Tasks');
      await openQuickAdd(tester);
      expect(find.byType(QuickAddForm), findsOneWidget);
    }

    String typed(WidgetTester tester) => tester
        .widget<EditableText>(find.byType(EditableText).first)
        .controller
        .text;

    testWidgets('the title has the focus and Escape closes', (tester) async {
      await openSheet(tester);
      expect(field(tester).widget.focusNode.hasPrimaryFocus, isTrue);
      await escape(tester);
      expect(find.byType(QuickAddForm), findsNothing);
      expect(find.text('Nothing due yet'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Escape closes the title\'s menu first', (tester) async {
      await openSheet(tester);
      await tester.enterText(find.byType(EditableText).first, 'Essay');
      await tester.pump();
      await showMenu(tester);
      await escape(tester);
      expect(field(tester).selectionOverlay!.toolbarIsVisible, isFalse);
      expect(find.text(DiscardChangesCopy.title), findsNothing);
      expect(typed(tester), 'Essay');
    }, variant: bothPlatforms);

    testWidgets('with edits Escape asks; Escape again keeps editing', (
      tester,
    ) async {
      await openSheet(tester);
      await tester.enterText(find.byType(EditableText).first, 'Essay');
      await tester.pump();
      await escape(tester);
      expect(find.text(DiscardChangesCopy.title), findsOneWidget);
      await escape(tester);
      expect(find.text(DiscardChangesCopy.title), findsNothing);
      expect(typed(tester), 'Essay');
    }, variant: bothPlatforms);

    testWidgets('twice quickly never discards', (tester) async {
      await openSheet(tester);
      await tester.enterText(find.byType(EditableText).first, 'Essay');
      await tester.pump();
      await escapeTwice(tester);
      expect(find.byType(QuickAddForm), findsOneWidget);
      expect(typed(tester), 'Essay');
    }, variant: bothPlatforms);

    // The key repeat closes the question it just opened, so the focus listener
    // meets a node whose widget is already gone.
    Future<void> holdEscape(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    testWidgets('a held Escape never reads a focus node that is gone', (
      tester,
    ) async {
      await openSheet(tester);
      await tester.enterText(find.byType(EditableText).first, 'Essay');
      await tester.pump();
      await holdEscape(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(QuickAddForm), findsOneWidget);
      expect(typed(tester), 'Essay');
    }, variant: bothPlatforms);

    testWidgets('a held Escape after the menu and the question', (
      tester,
    ) async {
      await openSheet(tester);
      await tester.enterText(find.byType(EditableText).first, 'Essay');
      await tester.pump();
      await showMenu(tester);
      await escape(tester);
      await escape(tester);
      await escape(tester);
      await tester.longPress(find.byType(EditableText).first);
      await tester.pumpAndSettle();
      await holdEscape(tester);
      expect(tester.takeException(), isNull);
      expect(typed(tester), 'Essay');
    }, variant: bothPlatforms);

    testWidgets('after Done on the title and the date picker', (tester) async {
      await openSheet(tester);
      await tester.enterText(find.byType(EditableText).first, 'Essay');
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .focusNode
          .unfocus();
      await tester.pumpAndSettle();
      await escape(tester);
      expect(find.text(DiscardChangesCopy.title), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Escape does nothing while saving', (tester) async {
      final db = await testDatabase(tester);
      final settings = _SlowSettings(db);
      await openSheet(tester, database: db, settings: settings);
      await tester.enterText(find.byType(EditableText).first, 'Essay');
      await tester.tap(find.text('Today').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await escape(tester);
      expect(find.text(DiscardChangesCopy.title), findsNothing);
      expect(find.byType(QuickAddForm), findsOneWidget);
      settings.gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(QuickAddForm), findsNothing);
      expect(find.text('Essay'), findsOneWidget);
    }, variant: bothPlatforms);
  });
}
