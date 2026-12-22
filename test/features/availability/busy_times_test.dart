import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/time/civil_time.dart';

import '../../support/plan_harness.dart';
import '../../support/scripted_dates.dart';
import '../../support/study_times_ui.dart';
import '../../support/ui_helpers.dart';

/// "One-off busy times" through the real UI (UX_FLOWS §5): add, edit, delete
/// with Undo, and the dates and times that are easy to get wrong.
PlanHarness newHarness() => PlanHarness(now: '2026-10-12 01:00');

Future<List<(String, int, int, String?)>> storedBusy(
  WidgetTester tester,
  PlanHarness h,
) async => (await tester.runAsync(
  () async => [
    for (final b in await h.availability.busyTimes())
      (b.date.toIso(), b.startMinute, b.endMinute, b.note),
  ],
))!;

Future<void> openAddBusy(WidgetTester tester) async {
  await tapVisible(tester, find.text('Add busy time'));
  expect(find.text('Add busy time'), findsWidgets);
}

/// Picks [date] and the two times through the scripted pickers, then saves.
Future<void> fillAndSave(
  WidgetTester tester, {
  required String dateShown,
  String startShown = '09:00',
  String endShown = '10:00',
  String? note,
  bool pickDate = true,
}) async {
  if (pickDate) await tapRow(tester, 'Date, $dateShown');
  await tapRow(tester, 'Start, $startShown');
  await tapRow(tester, 'End, $endShown');
  if (note != null) await typeInto(tester, 0, note);
  await tapSave(tester);
}

void main() {
  testWidgets('add: date, start, end and note are listed', (tester) async {
    final h = newHarness();
    await openEditor(
      tester,
      h,
      dates: ['2026-10-14'],
      minutes: [at(14), at(15, 30)],
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await openAddBusy(tester);
    await fillAndSave(tester, dateShown: 'Mon 12 Oct', note: '  Dentist ');

    expect(find.text('Busy time added'), findsOneWidget);
    expect(find.text('Wed 14 Oct'), findsOneWidget);
    expect(find.text('14:00\u2060–\u206015:30'), findsOneWidget);
    expect(find.text('Dentist'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Wed 14 Oct, 14:00–15:30, Dentist, edit'),
      findsOneWidget,
    );
    expect(await storedBusy(tester, h), [
      ('2026-10-14', at(14), at(15, 30), 'Dentist'),
    ]);
  }, variant: bothPlatforms);

  testWidgets('the form opens on today, 09:00 to 10:00', (tester) async {
    final h = newHarness();
    await openEditor(tester, h);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await openAddBusy(tester);
    expect(pickerValue('Date', 'Mon 12 Oct'), findsOneWidget);
    expect(pickerValue('Start', '09:00'), findsOneWidget);
    expect(pickerValue('End', '10:00'), findsOneWidget);
    await tapSave(tester);
    expect(await storedBusy(tester, h), [('2026-10-12', at(9), at(10), null)]);
  }, variant: bothPlatforms);

  testWidgets('edit changes it; delete offers Undo', (tester) async {
    final h = newHarness();
    await openEditor(
      tester,
      h,
      dates: ['2026-10-15'],
      minutes: [at(11), at(12)],
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await openAddBusy(tester);
    await tapSave(tester);
    await letSnackBarExpire(tester);

    await tapVisible(
      tester,
      find.bySemanticsLabel('Mon 12 Oct, 09:00–10:00, edit'),
    );
    expect(find.text('Edit busy time'), findsOneWidget);
    await fillAndSave(tester, dateShown: 'Mon 12 Oct');
    expect(find.text('Busy time saved'), findsOneWidget);
    expect(await storedBusy(tester, h), [('2026-10-15', at(11), at(12), null)]);
    await letSnackBarExpire(tester);

    await tapVisible(
      tester,
      find.bySemanticsLabel('Thu 15 Oct, 11:00–12:00, edit'),
    );
    await tester.tap(find.text('Delete busy time'));
    await tester.pumpAndSettle();
    expect(find.text('Delete busy time?'), findsOneWidget);
    await tapDialogButton(tester, 'Cancel');
    expect(await storedBusy(tester, h), isNotEmpty, reason: 'Cancel keeps it');
    await confirmDelete(tester, 'Delete busy time');
    expect(find.text('Busy time deleted'), findsOneWidget);
    expect(await storedBusy(tester, h), isEmpty);
    await tester.tap(undoAction());
    await tester.pumpAndSettle();
    expect(find.text('Thu 15 Oct'), findsOneWidget);
    expect((await storedBusy(tester, h)).length, 1);
  }, variant: bothPlatforms);

  testWidgets('a past date is kept, and the picker opens a year back', (
    tester,
  ) async {
    final h = newHarness();
    final script = ScriptedDates(['2026-09-01']);
    await openEditor(tester, h, script: script);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await openAddBusy(tester);
    await tapRow(tester, 'Date, Mon 12 Oct');
    await tapSave(tester);
    expect(script.firsts.single, CivilDate.parse('2025-10-12'));
    expect(await storedBusy(tester, h), [('2026-09-01', at(9), at(10), null)]);
    expect(find.text('Tue 1 Sep'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('both daylight-saving days keep 02:30 as 02:30', (tester) async {
    final h = newHarness();
    await openEditor(
      tester,
      h,
      dates: ['2027-03-14', '2026-11-01'],
      minutes: [at(2, 30), at(3, 30), at(2, 30), at(3, 30)],
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await openAddBusy(tester);
    await fillAndSave(tester, dateShown: 'Mon 12 Oct');
    await letSnackBarExpire(tester);
    await openAddBusy(tester);
    await fillAndSave(tester, dateShown: 'Mon 12 Oct');

    expect(find.text('Sun 1 Nov'), findsOneWidget, reason: 'fall back, 2026');
    expect(find.text('Sun 14 Mar 2027'), findsOneWidget, reason: 'spring');
    expect(find.text('02:30\u2060–\u206003:30'), findsNWidgets(2));
    expect(await storedBusy(tester, h), [
      ('2026-11-01', at(2, 30), at(3, 30), null),
      ('2027-03-14', at(2, 30), at(3, 30), null),
    ]);
  }, variant: bothPlatforms);

  testWidgets('a year boundary: the new year shows its year, in order', (
    tester,
  ) async {
    final h = newHarness();
    await openEditor(
      tester,
      h,
      dates: ['2027-01-01', '2026-12-31'],
      minutes: [at(0), at(1), at(23), 0],
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await openAddBusy(tester);
    await fillAndSave(tester, dateShown: 'Mon 12 Oct');
    await letSnackBarExpire(tester);
    await openAddBusy(tester);
    await fillAndSave(tester, dateShown: 'Mon 12 Oct');

    expect(find.text('Thu 31 Dec'), findsOneWidget);
    expect(find.text('Fri 1 Jan 2027'), findsOneWidget);
    expect(find.text('23:00\u2060–\u206024:00'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Thu 31 Dec')).dy,
      lessThan(tester.getTopLeft(find.text('Fri 1 Jan 2027')).dy),
    );
    expect(await storedBusy(tester, h), [
      ('2026-12-31', at(23), 1440, null),
      ('2027-01-01', 0, at(1), null),
    ]);
  }, variant: bothPlatforms);

  testWidgets('a note of 200 characters saves; 201 shows the limit and '
      'keeps the text', (tester) async {
    final h = newHarness();
    await openEditor(tester, h);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await openAddBusy(tester);
    await typeInto(tester, 0, 'n' * 201);
    await tapSave(tester);
    expect(find.text('Use 200 characters or fewer.'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'n' * 201,
    );
    expect(await storedBusy(tester, h), isEmpty);

    await typeInto(tester, 0, 'n' * 200);
    await tapSave(tester);
    expect((await storedBusy(tester, h)).single.$4, 'n' * 200);
    // A long note wraps in the list: nothing is cut off.
    expectNoTruncation(tester);
  }, variant: bothPlatforms);

  testWidgets('end before start and end equal to start are refused', (
    tester,
  ) async {
    final h = newHarness();
    await openEditor(tester, h, minutes: [at(15), at(14)]);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await openAddBusy(tester);
    await tapRow(tester, 'Start, 09:00');
    await tapRow(tester, 'End, 10:00');
    await tapSave(tester);
    expect(find.text('End time must be after the start time.'), findsOneWidget);
    expect(pickerValue('Start', '15:00'), findsOneWidget);
    expect(pickerValue('End', '14:00'), findsOneWidget);
    expect(await storedBusy(tester, h), isEmpty);
  }, variant: bothPlatforms);

  testWidgets('a busy time over a whole study time, and over another busy '
      'time, is allowed', (tester) async {
    final h = newHarness();
    await seedWindows(tester, h, [(DateTime.monday, at(18), at(21))]);
    await openEditor(tester, h, minutes: [at(17), at(22), at(18), at(19)]);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await openAddBusy(tester);
    await fillAndSave(tester, dateShown: 'Mon 12 Oct');
    await letSnackBarExpire(tester);
    await openAddBusy(tester);
    await fillAndSave(tester, dateShown: 'Mon 12 Oct');

    expect((await storedBusy(tester, h)).length, 2);
    expect(studyChip('Monday', '18:00', '21:00'), findsOneWidget);
    expect(find.text('Mon 12 Oct'), findsNWidgets(2));
  }, variant: bothPlatforms);
}
