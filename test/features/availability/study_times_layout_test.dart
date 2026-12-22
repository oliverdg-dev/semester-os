import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/features/availability/domain/availability.dart';

import '../../support/load_fonts.dart';
import '../../support/plan_harness.dart';
import '../../support/scripted_dates.dart';
import '../../support/study_times_ui.dart';
import '../../support/ui_helpers.dart';

/// The editor and its two forms at every width, at text scale 2.0, in light
/// and dark, with the accessibility guidelines. The bundled font is loaded so
/// text widths are real.
enum Screen { empty, full, studyError, busyError, busyEdit }

String _name(Screen s) => switch (s) {
  Screen.empty => 'Study times, empty',
  Screen.full => 'Study times, full week and busy times',
  Screen.studyError => 'Add study time, overlap error',
  Screen.busyError => 'Add busy time, long note and error',
  Screen.busyEdit => 'Edit busy time',
};

final _longNote = List.filled(
  6,
  'Wisdom-teeth appointment across town, bring the insurance card',
).join(' ').substring(0, 200);

/// Opens [screen] on a window of [width] x [height].
Future<void> openScreen(
  WidgetTester tester,
  Screen screen, {
  double width = 400,
  double height = 900,
}) async {
  final h = PlanHarness(now: '2026-10-12 01:00');
  if (screen != Screen.empty) {
    await tester.runAsync(() async {
      for (var day = 1; day <= 7; day++) {
        for (final (s, e) in [
          (6 * 60, 8 * 60),
          (12 * 60, 13 * 60 + 30),
          (18 * 60, 21 * 60),
        ]) {
          await h.availability.addWindow(
            StudyWindowInput(dayOfWeek: day, startMinute: s, endMinute: e),
          );
        }
      }
      for (final date in ['2026-10-14', '2026-12-31', '2027-01-01']) {
        await h.availability.addBusyTime(
          BusyTimeInput(
            date: CivilDate.parse(date),
            startMinute: 14 * 60,
            endMinute: 15 * 60 + 30,
            note: _longNote,
          ),
        );
      }
    });
  }
  await openEditor(
    tester,
    h,
    width: width,
    height: height,
    minutes: [at(6), at(8)],
  );
  // Unmount before the database closes, so a failure reports instead of hanging.
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  switch (screen) {
    case Screen.empty || Screen.full:
      break;
    case Screen.studyError:
      await tapVisible(tester, addChip('Monday'));
      await tapRow(tester, 'Start, 18:00');
      await tapRow(tester, 'End, 21:00');
      await tapSave(tester);
      expect(find.textContaining('overlaps'), findsOneWidget);
    case Screen.busyError:
      await tapVisible(tester, find.text('Add busy time'));
      await typeInto(tester, 0, '${_longNote}x');
      await tapSave(tester);
      expect(find.text('Use 200 characters or fewer.'), findsOneWidget);
    case Screen.busyEdit:
      // The row's date, not the row: with a long note at large text the row is
      // taller than the window, so its middle is off screen.
      await tapVisible(tester, find.text('Wed 14 Oct'));
      expect(find.text('Delete busy time'), findsOneWidget);
  }
  expect(tester.takeException(), isNull, reason: _name(screen));
}

void main() {
  setUpAll(loadAppFonts);

  group('accessibility guidelines', () {
    for (final screen in Screen.values) {
      for (final dark in [false, true]) {
        testWidgets('${_name(screen)}, ${dark ? 'dark' : 'light'}', (
          tester,
        ) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          await openScreen(tester, screen);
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
    }
  });

  group('widths and text scale', () {
    for (final (w, h) in [
      (360.0, 800.0),
      (700.0, 900.0),
      (1024.0, 800.0),
      (852.0, 393.0),
    ]) {
      for (final scale in [1.0, 2.0]) {
        for (final screen in Screen.values) {
          testWidgets(
            '${_name(screen)} at $w x $h, text x$scale: no overflow, nothing '
            'cut off',
            (tester) async {
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              addTearDown(
                tester.platformDispatcher.clearTextScaleFactorTestValue,
              );
              await openScreen(tester, screen, width: w, height: h);
              expect(tester.takeException(), isNull);
              expectNoTruncation(tester);
            },
            variant: bothPlatforms,
          );
        }
      }
    }
  });

  group('layout', () {
    for (final screen in [Screen.full, Screen.busyEdit]) {
      testWidgets('${_name(screen)}: groups share their left and right edges', (
        tester,
      ) async {
        await openScreen(tester, screen);
        final rects = [
          for (final e in find.byType(FormSection).evaluate())
            tester.getRect(find.byWidget(e.widget)),
        ];
        expect(rects, isNotEmpty);
        for (final r in rects) {
          expect(r.left, rects.first.left);
          expect(r.right, rects.first.right);
        }
      }, variant: bothPlatforms);
    }

    testWidgets('chips start where the day name starts (not centred)', (
      tester,
    ) async {
      await openScreen(tester, Screen.full, width: 360, height: 800);
      final name = tester.getTopLeft(find.text('Monday').first).dx;
      final text = tester
          .getTopLeft(find.text('06:00\u2060–\u206008:00').first)
          .dx;
      // Only the pill's own padding sits between them; a centred pill would
      // leave a gap of about a hundred.
      expect(text - name, lessThan(32));
    }, variant: bothPlatforms);

    testWidgets('chips and rows keep the page gutter on both sides', (
      tester,
    ) async {
      await openScreen(tester, Screen.full, width: 360, height: 800);
      final rect = tester.getRect(find.byType(FormPage));
      for (final label in [
        'Monday, 18:00 to 21:00, edit',
        'Add study time, Friday',
      ]) {
        final r = tester.getRect(find.bySemanticsLabel(label));
        expect(r.left, greaterThanOrEqualTo(rect.left + 16), reason: label);
        expect(r.right, lessThanOrEqualTo(rect.right - 16), reason: label);
      }
    }, variant: bothPlatforms);
  });

  group('screen reader', () {
    testWidgets('a chip reads "Monday, 18:00 to 21:00, edit" as a button', (
      tester,
    ) async {
      await openScreen(tester, Screen.full);
      final handle = tester.ensureSemantics();
      final chip = find.bySemanticsLabel('Monday, 18:00 to 21:00, edit');
      expect(chip, findsOneWidget);
      final data = tester.getSemantics(chip);
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(find.bySemanticsLabel('Add study time, Sunday'), findsOneWidget);
      // The day names are headings.
      expect(
        tester.getSemantics(find.text('Monday').first).flagsCollection.isHeader,
        isTrue,
      );
      handle.dispose();
    }, variant: bothPlatforms);

    testWidgets('a busy time reads its date, range, note and "edit"', (
      tester,
    ) async {
      await openScreen(tester, Screen.full);
      final handle = tester.ensureSemantics();
      expect(
        find.bySemanticsLabel('Wed 14 Oct, 14:00–15:30, $_longNote, edit'),
        findsOneWidget,
      );
      handle.dispose();
    }, variant: bothPlatforms);
  });
}
