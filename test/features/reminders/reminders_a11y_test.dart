import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/widgets/settings_list.dart';
import 'package:semester_os/features/reminders/application/reminder_providers.dart';
import 'package:semester_os/features/reminders/presentation/reminders_screen.dart';
import 'package:semester_os/features/settings/data/settings_repository.dart';

import '../../support/a11y_ui.dart';
import '../../support/fake_reminder_scheduler.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// Settings > Reminders at its fullest: on, refused and failing.
Future<FakeReminderScheduler> _open(
  WidgetTester tester, {
  double width = 320,
  double height = 640,
  double scale = 1,
  bool allowed = false,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final fake = FakeReminderScheduler(allowed: allowed)
    ..failCancel = true
    ..failAtSlot = 0;
  final db = AppDatabase.memory();
  await tester.runAsync(
    () => SettingsRepository(
      db,
      clock: Clock.fixed(testNow),
    ).saveReminderPrefs(enabled: true),
  );
  await pumpApp(
    tester,
    width: width,
    height: height,
    database: db,
    overrides: [reminderSchedulerProvider.overrideWithValue(fake)],
  );
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.tap(
    isIos
        ? find.bySemanticsLabel('Settings').first
        : find.byTooltip('Settings'),
  );
  await tester.pumpAndSettle();
  final row = find.text(ReminderCopy.title);
  await scrollTo(tester, row);
  await tester.tap(row);
  await tester.pumpAndSettle();
  return fake;
}

String _lateLine() =>
    '${ReminderCopy.when} '
    '${defaultTargetPlatform == TargetPlatform.iOS ? ReminderCopy.iosLate : ReminderCopy.androidLate}';

void main() {
  for (final scale in [1.0, 1.3, 2.0, 3.0]) {
    testWidgets('320 dp at text $scale: everything can be reached', (
      tester,
    ) async {
      await _open(tester, scale: scale);
      expect(tester.takeException(), isNull);
      for (final text in [
        ReminderCopy.toggle,
        ReminderCopy.taskNames,
        _lateLine(),
        ReminderCopy.offTitle,
        ReminderCopy.openSettings,
        ReminderCopy.allowAgain,
        "Reminders couldn't be updated. (SEM-NOTIF-002)",
      ]) {
        final found = find.text(text);
        await scrollTo(tester, found);
        final rect = tester.getRect(found);
        expect(rect.left, greaterThanOrEqualTo(0), reason: text);
        expect(rect.right, lessThanOrEqualTo(320), reason: text);
      }
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  }

  testWidgets('the pre-prompt fits at text 3.0', (tester) async {
    final fake = await _open(tester, scale: 3);
    final again = find.text(ReminderCopy.allowAgain);
    await scrollTo(tester, again);
    await tester.tap(again);
    await tester.pumpAndSettle();
    expect(find.text(ReminderCopy.prePrompt), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(fake.requests, 0);
  }, variant: bothPlatforms);

  testWidgets('screen reader: labelled switches, tap targets', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, width: 390, height: 844);
    for (final label in [ReminderCopy.toggle, ReminderCopy.taskNames]) {
      final data = tester
          .getSemantics(find.bySemanticsLabel(label))
          .getSemanticsData();
      expect(data.flagsCollection.isToggled.toBoolOrNull(), isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
    }
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(
      tester,
      meetsGuideline(isIos ? iOSTapTargetGuideline : androidTapTargetGuideline),
    );
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('keyboard: every control is reached and shows it', (
    tester,
  ) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await _open(tester, width: 390, height: 844);
    final (stops, problems) = await keyboardWalk(tester);
    expect(problems, isEmpty);
    // Back, two switches, two buttons.
    expect(stops, greaterThanOrEqualTo(5));
  }, variant: bothPlatforms);

  testWidgets('tablet: a reading column', (tester) async {
    await _open(tester, width: 1024, height: 768, allowed: true);
    expect(tester.takeException(), isNull);
    final column = find.descendant(
      of: find.byType(SettingsColumn),
      matching: find.byType(ListView),
    );
    expect(
      tester.getSize(column).width,
      lessThanOrEqualTo(Space.maxContentWidth),
    );
  }, variant: bothPlatforms);
}
