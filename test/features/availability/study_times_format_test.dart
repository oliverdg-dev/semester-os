import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/time/civil_format.dart';
import 'package:semester_os/features/availability/domain/availability.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/study_times_ui.dart';
import '../../support/ui_helpers.dart';

/// Times read as 24-hour everywhere in the app, on a phone set to 12-hour or
/// 24-hour alike, and the real platform pickers are 24-hour too. (The app has
/// no 12-hour mode yet: this pins the behaviour so a later one is a decision.)
StudyWindow w(int start, int end, {bool on = true}) => StudyWindow(
  id: '$start-$end',
  dayOfWeek: 1,
  startMinute: start,
  endMinute: end,
  isEnabled: on,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  group('formatting', () {
    test('minute of day, midnight and the end of a day', () {
      expect(formatMinuteOfDay(0), '00:00');
      expect(formatMinuteOfDay(5), '00:05');
      expect(formatMinuteOfDay(18 * 60), '18:00');
      expect(formatMinuteOfDay(1439), '23:59');
      expect(formatMinuteOfDay(1440), '24:00');
    });

    test('a range uses an en dash, never an em dash', () {
      expect(formatMinuteRange(18 * 60, 21 * 60), '18:00\u2060–\u206021:00');
      expect(formatMinuteRange(0, 1440).contains('\u2014'), isFalse);
    });

    test('two days hold the same times in any order, on or off', () {
      expect(
        sameDayTimes([w(60, 120), w(300, 360)], [w(300, 360), w(60, 120)]),
        isTrue,
      );
      expect(sameDayTimes([w(60, 120)], [w(60, 121)]), isFalse);
      expect(sameDayTimes([w(60, 120)], [w(60, 120, on: false)]), isFalse);
      expect(sameDayTimes([w(60, 120)], [w(60, 120), w(300, 360)]), isFalse);
      expect(sameDayTimes(const [], const []), isTrue);
    });
  });

  for (final device24 in [true, false]) {
    group('device set to ${device24 ? '24' : '12'}-hour', () {
      void setDevice(WidgetTester tester) {
        tester.platformDispatcher.alwaysUse24HourFormatTestValue = device24;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
      }

      testWidgets('chips and rows show 24-hour times', (tester) async {
        setDevice(tester);
        final h = PlanHarness(now: '2026-10-12 01:00');
        await seedWindows(tester, h, [
          (1, 18 * 60, 21 * 60),
          (2, 0, 60 + 30),
          (3, 12 * 60, 1440),
        ]);
        await openEditor(tester, h);
        expect(find.text('18:00\u2060–\u206021:00'), findsOneWidget);
        expect(find.text('00:00\u2060–\u206001:30'), findsOneWidget);
        expect(find.text('12:00\u2060–\u206024:00'), findsOneWidget);
        expect(find.textContaining('PM'), findsNothing);
        expect(find.textContaining('AM'), findsNothing);
      }, variant: bothPlatforms);

      testWidgets('the real picker is 24-hour; Done keeps the time', (
        tester,
      ) async {
        setDevice(tester);
        final h = PlanHarness(now: '2026-10-12 01:00');
        await pumpPlan(tester, h, openPlanTab: false);
        await openStudyTimes(tester);
        await tapVisible(tester, addChip('Monday'));
        await tapRow(tester, 'Start, 18:00');
        if (isIos) {
          final picker = tester.widget<CupertinoDatePicker>(
            find.byType(CupertinoDatePicker),
          );
          expect(picker.use24hFormat, isTrue);
          expect(picker.mode, CupertinoDatePickerMode.time);
        } else {
          expect(find.byType(TimePickerDialog), findsOneWidget);
          expect(find.text('AM'), findsNothing);
          expect(find.text('PM'), findsNothing);
        }
        await confirmTimePicker(tester);
        expect(pickerValue('Start', '18:00'), findsOneWidget);
        await tapSave(tester);
        expect(studyChip('Monday', '18:00', '21:00'), findsOneWidget);
      }, variant: bothPlatforms);
    });
  }
}
