import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/availability/data/availability_repository.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/scripted_dates.dart';
import '../../support/study_times_ui.dart';
import '../../support/ui_helpers.dart';

/// The study-times editor through the real UI (UX_FLOWS §5): rows, chips, the
/// add and edit form, Undo, validation, "Copy to weekdays". Every test runs on
/// both platforms.
const monday = DateTime.monday;
const tuesday = DateTime.tuesday;
const saturday = DateTime.saturday;

PlanHarness newHarness() => PlanHarness(now: '2026-10-12 01:00');

/// A repository whose third inserted window fails, as a full disk would.
class _FailsOnThird extends AvailabilityRepository {
  _FailsOnThird(PlanHarness h) : super(h.db, clock: h.clock);

  int inserts = 0;

  @override
  Future<StudyWindow> insertWindowInTransaction(StudyWindowInput input) async {
    if (++inserts == 3) throw const DatabaseWriteFailure();
    return super.insertWindowInTransaction(input);
  }
}

void main() {
  group('the day rows', () {
    testWidgets('seven days, Monday first, each with "Add" and its ranges', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [
        (monday, at(18), at(21)),
        (monday, at(8), at(9, 30)),
        (saturday, at(10), 1440),
      ]);
      await openEditor(tester, h);

      final order = [
        for (final d in StudyTimesDays.all)
          tester.getTopLeft(find.text(d).first).dy,
      ];
      expect(order, [...order]..sort(), reason: 'Monday to Sunday, top down');
      for (final day in StudyTimesDays.all) {
        expect(addChip(day), findsOneWidget, reason: day);
      }
      expect(find.text('08:00\u2060–\u206009:30'), findsOneWidget);
      expect(find.text('18:00\u2060–\u206021:00'), findsOneWidget);
      expect(find.text('10:00\u2060–\u206024:00'), findsOneWidget);
      expect(studyChip('Monday', '08:00', '09:30'), findsOneWidget);
      expect(studyChip('Monday', '18:00', '21:00'), findsOneWidget);
      expect(studyChip('Saturday', '10:00', '24:00'), findsOneWidget);
      // Within a day the earlier range comes first (it may wrap to a new line).
      final early = tester.getTopLeft(find.text('08:00\u2060–\u206009:30'));
      final late = tester.getTopLeft(find.text('18:00\u2060–\u206021:00'));
      expect(
        early.dy < late.dy || (early.dy == late.dy && early.dx < late.dx),
        isTrue,
      );
    }, variant: bothPlatforms);

    testWidgets('the week starts on the day set in Planning defaults', (
      tester,
    ) async {
      final h = newHarness();
      await tester.runAsync(() async {
        final current = await h.settings.planningDefaults();
        await h.settings.savePlanningDefaults(
          current.copyWith(weekStartDay: DateTime.sunday),
        );
      });
      await openEditor(tester, h);
      final days = [
        'Sunday',
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
      ];
      final ys = [
        for (final d in days) tester.getTopLeft(find.text(d).first).dy,
      ];
      expect(ys, [...ys]..sort());
    }, variant: bothPlatforms);
  });

  group('add, edit, delete, Undo', () {
    testWidgets('add: the form opens on 18:00-21:00; Save lists the chip', (
      tester,
    ) async {
      final h = newHarness();
      await openEditor(tester, h);
      await tapVisible(tester, addChip('Tuesday'));
      expect(find.text('Add study time'), findsOneWidget);
      expect(find.text('Tuesday'), findsWidgets);
      expect(pickerValue('Start', '18:00'), findsOneWidget);
      expect(pickerValue('End', '21:00'), findsOneWidget);
      expect(find.text('Delete study time'), findsNothing, reason: 'new');
      await tapSave(tester);

      expect(find.text('Study time added'), findsOneWidget);
      expect(studyChip('Tuesday', '18:00', '21:00'), findsOneWidget);
      expect(await storedWindows(tester, h), [(tuesday, at(18), at(21))]);
    }, variant: bothPlatforms);

    testWidgets('edit: the chip opens its times; Save changes them', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h, minutes: [at(19), at(22, 30)]);
      await tapVisible(tester, studyChip('Monday', '18:00', '21:00'));
      expect(find.text('Edit study time'), findsOneWidget);
      expect(find.text('Delete study time'), findsOneWidget);
      await tapRow(tester, 'Start, 18:00');
      await tapRow(tester, 'End, 21:00');
      expect(pickerValue('Start', '19:00'), findsOneWidget);
      expect(pickerValue('End', '22:30'), findsOneWidget);
      await tapSave(tester);

      expect(find.text('Study time saved'), findsOneWidget);
      expect(studyChip('Monday', '19:00', '22:30'), findsOneWidget);
      expect(studyChip('Monday', '18:00', '21:00'), findsNothing);
      expect(await storedWindows(tester, h), [(monday, at(19), at(22, 30))]);
    }, variant: bothPlatforms);

    testWidgets('delete asks first (as tasks and subjects do); Cancel keeps '
        'everything', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h);
      await tapVisible(tester, studyChip('Monday', '18:00', '21:00'));
      await tester.tap(find.text('Delete study time'));
      await tester.pumpAndSettle();
      expect(find.text('Delete study time?'), findsOneWidget);
      expect(
        find.text('Monday, 18:00\u2060–\u206021:00. You can undo this.'),
        findsOneWidget,
      );
      expect(await storedWindows(tester, h), isNotEmpty, reason: 'not yet');
      await tapDialogButton(tester, 'Cancel');
      expect(find.text('Delete study time?'), findsNothing);
      expect(find.text('Delete study time'), findsOneWidget, reason: 'form');
      expect(find.text('Study time deleted'), findsNothing);
      expect(await storedWindows(tester, h), [(monday, at(18), at(21))]);
    }, variant: bothPlatforms);

    testWidgets('delete shows Undo; Undo brings it back', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h);
      await tapVisible(tester, studyChip('Monday', '18:00', '21:00'));
      await confirmDelete(tester, 'Delete study time');

      expect(find.text('Study time deleted'), findsOneWidget);
      expect(studyChip('Monday', '18:00', '21:00'), findsNothing);
      expect(await storedWindows(tester, h), isEmpty);
      await tester.tap(undoAction());
      await tester.pumpAndSettle();
      expect(studyChip('Monday', '18:00', '21:00'), findsOneWidget);
      expect(await storedWindows(tester, h), [(monday, at(18), at(21))]);
    }, variant: bothPlatforms);

    testWidgets('Undo still works after the day changed under the screen', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h);
      await tapVisible(tester, studyChip('Monday', '18:00', '21:00'));
      await confirmDelete(tester, 'Delete study time');
      // Midnight passes while the snackbar is up: Monday's time is a weekly
      // time, not tied to that date.
      h.advance(const Duration(hours: 20));
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(undoAction());
      await tester.pumpAndSettle();
      expect(studyChip('Monday', '18:00', '21:00'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('Undo of a delete that would now overlap says so calmly', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h);
      await tapVisible(tester, studyChip('Monday', '18:00', '21:00'));
      await confirmDelete(tester, 'Delete study time');
      // Something else takes the time while the snackbar is up.
      await seedWindows(tester, h, [(monday, at(19), at(20))]);
      await tester.pumpAndSettle();
      await tester.tap(undoAction());
      await tester.pumpAndSettle();

      expect(
        find.text(
          "That study time can't come back: it now overlaps another one. "
          '(SEM-DATA-001)',
        ),
        findsOneWidget,
      );
      expect(find.textContaining("isn't valid"), findsNothing);
      expect(await storedWindows(tester, h), [(monday, at(19), at(20))]);
    }, variant: bothPlatforms);

    testWidgets('Undo is gone once the snackbar has expired', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h);
      await tapVisible(tester, studyChip('Monday', '18:00', '21:00'));
      await confirmDelete(tester, 'Delete study time');
      await letSnackBarExpire(tester);
      expect(undoAction(), findsNothing);
      expect(await storedWindows(tester, h), isEmpty);
    }, variant: bothPlatforms);

    testWidgets('deleting the last study time returns Plan to "When can you '
        'study?"', (tester) async {
      final h = newHarness();
      await seedStudent(tester, h);
      await tester.runAsync(() async {
        for (final w in await h.availability.windows()) {
          if (w.dayOfWeek != monday) await h.availability.deleteWindow(w.id);
        }
      });
      await pumpPlan(tester, h, openPlanTab: false);
      await goToTab(tester, 'Plan');
      expect(find.text(PlanCopy.generatePlan), findsOneWidget);
      await openStudyTimes(tester);
      await tapVisible(tester, studyChip('Monday', '16:00', '20:00'));
      await confirmDelete(tester, 'Delete study time');
      await letSnackBarExpire(tester);
      await goToTab(tester, 'Plan');

      expect(find.text(PlanCopy.noStudyTimesHeadline), findsOneWidget);
      expect(find.text(PlanCopy.setStudyTimes), findsOneWidget);
      expect(find.text(PlanCopy.generatePlan), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('saving a failed write keeps the form and what was typed', (
      tester,
    ) async {
      final h = newHarness();
      await openEditor(
        tester,
        h,
        minutes: [at(7)],
        overrides: [
          availabilityRepositoryProvider.overrideWithValue(
            _FailsOnThird(h)..inserts = 2,
          ),
        ],
      );
      await tapVisible(tester, addChip('Monday'));
      await tapRow(tester, 'Start, 18:00');
      await tapSave(tester);
      expect(find.textContaining('SEM-DB-003'), findsOneWidget);
      expect(find.text('Add study time'), findsOneWidget, reason: 'still open');
      expect(pickerValue('Start', '07:00'), findsOneWidget);
      expect(await storedWindows(tester, h), isEmpty);
    }, variant: bothPlatforms);
  });

  group('validation keeps what was typed and says why', () {
    Future<void> tryTimes(
      WidgetTester tester,
      PlanHarness h,
      int start,
      int? end, {
      String day = 'Monday',
      String startShown = '18:00',
    }) async {
      await openEditor(tester, h, minutes: [start, ?end]);
      await tapVisible(tester, addChip(day));
      await tapRow(tester, 'Start, $startShown');
      if (end != null) await tapRow(tester, 'End, 21:00');
      await tapSave(tester);
    }

    testWidgets('end before start', (tester) async {
      final h = newHarness();
      await tryTimes(tester, h, at(20), at(19));
      expect(
        formError('End time must be after the start time.'),
        findsOneWidget,
      );
      expect(pickerValue('Start', '20:00'), findsOneWidget);
      expect(pickerValue('End', '19:00'), findsOneWidget);
      expect(find.text('Add study time'), findsOneWidget);
      expect(await storedWindows(tester, h), isEmpty);
    }, variant: bothPlatforms);

    testWidgets('end equal to start', (tester) async {
      final h = newHarness();
      await tryTimes(tester, h, at(19), at(19));
      expect(
        formError('End time must be after the start time.'),
        findsOneWidget,
      );
      expect(pickerValue('End', '19:00'), findsOneWidget);
      expect(await storedWindows(tester, h), isEmpty);
    }, variant: bothPlatforms);

    testWidgets('across midnight (22:00 to 01:00) is refused', (tester) async {
      final h = newHarness();
      await tryTimes(tester, h, at(22), at(1));
      expect(
        formError('End time must be after the start time.'),
        findsOneWidget,
      );
      expect(await storedWindows(tester, h), isEmpty);
    }, variant: bothPlatforms);

    testWidgets('15 minutes saves; 14 does not', (tester) async {
      final h = newHarness();
      await tryTimes(tester, h, at(18), at(18, 14));
      expect(formError('Use at least 15 minutes.'), findsOneWidget);
      expect(pickerValue('End', '18:14'), findsOneWidget);
      expect(await storedWindows(tester, h), isEmpty);
    }, variant: bothPlatforms);

    testWidgets('exactly the minimum saves', (tester) async {
      final h = newHarness();
      await tryTimes(tester, h, at(18), at(18, 15));
      expect(studyChip('Monday', '18:00', '18:15'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('ending at 00:00 means midnight; 23:59 is allowed too', (
      tester,
    ) async {
      final h = newHarness();
      await openEditor(tester, h, minutes: [at(22), 0, at(20), at(23, 59)]);
      await tapVisible(tester, addChip('Monday'));
      await tapRow(tester, 'Start, 18:00');
      await tapRow(tester, 'End, 21:00');
      expect(pickerValue('End', '24:00'), findsOneWidget);
      await tapSave(tester);
      expect(studyChip('Monday', '22:00', '24:00'), findsOneWidget);

      await tapVisible(tester, addChip('Tuesday'));
      await tapRow(tester, 'Start, 18:00');
      await tapRow(tester, 'End, 21:00');
      await tapSave(tester);
      expect(studyChip('Tuesday', '20:00', '23:59'), findsOneWidget);
      expect(await storedWindows(tester, h), [
        (monday, at(22), 1440),
        (tuesday, at(20), at(23, 59)),
      ]);
    }, variant: bothPlatforms);

    testWidgets('overlapping another time of the day, and an identical one', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h, minutes: [at(20), at(22)]);
      await tapVisible(tester, addChip('Monday'));
      await tapRow(tester, 'Start, 18:00');
      await tapRow(tester, 'End, 21:00');
      await tapSave(tester);
      expect(
        formError('This overlaps another study time on Monday.'),
        findsOneWidget,
      );
      expect(pickerValue('Start', '20:00'), findsOneWidget);
      expect(pickerValue('End', '22:00'), findsOneWidget);

      expect(await storedWindows(tester, h), [(monday, at(18), at(21))]);
    }, variant: bothPlatforms);

    testWidgets('identical to an existing time is refused', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h);
      await tapVisible(tester, addChip('Monday'));
      await tapSave(tester);
      expect(
        formError('This overlaps another study time on Monday.'),
        findsOneWidget,
      );
      expect(await storedWindows(tester, h), [(monday, at(18), at(21))]);
    }, variant: bothPlatforms);

    testWidgets('touching another time (19:00 after 18:00-19:00) saves', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(19))]);
      await openEditor(tester, h, minutes: [at(19), at(20)]);
      await tapVisible(tester, addChip('Monday'));
      await tapRow(tester, 'Start, 18:00');
      await tapRow(tester, 'End, 21:00');
      await tapSave(tester);
      expect(studyChip('Monday', '18:00', '19:00'), findsOneWidget);
      expect(studyChip('Monday', '19:00', '20:00'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('the sixth time of a day saves; the seventh is refused', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [
        for (var i = 0; i < 5; i++) (monday, at(6 + i * 2), at(7 + i * 2)),
      ]);
      await openEditor(tester, h, minutes: [at(20)]);
      await tapVisible(tester, addChip('Monday'));
      await tapRow(tester, 'Start, 18:00');
      await tapRow(tester, 'End, 21:00');
      await tapSave(tester);
      expect(
        find.text('Study time added'),
        findsOneWidget,
        reason: 'the sixth',
      );
      await letSnackBarExpire(tester);

      await tapVisible(tester, addChip('Monday'));
      await tapSave(tester);
      expect(
        formError('Monday already has 6 study times. Remove one first.'),
        findsOneWidget,
      );
      expect((await storedWindows(tester, h)).length, 6);
    }, variant: bothPlatforms);

    testWidgets('a cancelled picker changes nothing', (tester) async {
      final h = newHarness();
      await openEditor(tester, h, minutes: [null]);
      await tapVisible(tester, addChip('Monday'));
      await tapRow(tester, 'Start, 18:00');
      expect(pickerValue('Start', '18:00'), findsOneWidget);
    }, variant: bothPlatforms);
  });

  group('Copy to weekdays', () {
    Future<void> copyFrom(WidgetTester tester, String day) async {
      await tapVisible(tester, find.text('Copy to weekdays'));
      expect(find.text('Copy which day?'), findsOneWidget);
      await tester.tap(find.text(day).last);
      await tester.pumpAndSettle();
    }

    testWidgets('the picker lists only days that have times', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [
        (monday, at(18), at(21)),
        (DateTime.thursday, at(12), at(13)),
      ]);
      await openEditor(tester, h);
      await tapVisible(tester, find.text('Copy to weekdays'));
      expect(find.text('Copy which day?'), findsOneWidget);
      // Each day name is on its row; a listed day is there a second time.
      expect(find.text('Monday'), findsNWidgets(2));
      expect(find.text('Thursday'), findsNWidgets(2));
      for (final d in [
        'Tuesday',
        'Wednesday',
        'Friday',
        'Saturday',
        'Sunday',
      ]) {
        expect(find.text(d), findsOneWidget, reason: '$d has no times');
      }
    }, variant: bothPlatforms);

    testWidgets('one day with times: the choice is still shown', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h);
      await tapVisible(tester, find.text('Copy to weekdays'));
      expect(find.text('Copy which day?'), findsOneWidget);
      expect(find.text('Monday'), findsNWidgets(2));
      await tester.tap(find.text('Monday').last);
      await tester.pumpAndSettle();
      expect(find.text('Copied Monday to weekdays'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('no times anywhere: explains, asks nothing, changes nothing', (
      tester,
    ) async {
      final h = newHarness();
      await openEditor(tester, h);
      final before = await tester.runAsync(() => fullDump(h.db));
      await tapVisible(tester, find.text('Copy to weekdays'));
      expect(find.text('Copy which day?'), findsNothing);
      expect(
        find.text('Add study times to a day first, then copy them.'),
        findsOneWidget,
      );
      await tapDialogButton(tester, 'OK');
      expect(
        find.text('Add study times to a day first, then copy them.'),
        findsNothing,
      );
      expect(await tester.runAsync(() => fullDump(h.db)), before);
    }, variant: bothPlatforms);

    testWidgets('onto weekdays with no times: copies without asking, Undo '
        'removes the copies', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [
        (monday, at(9), at(10)),
        (monday, at(18), at(21)),
      ]);
      await openEditor(tester, h);
      await copyFrom(tester, 'Monday');

      expect(find.text('Replace study times?'), findsNothing);
      expect(find.text('Copied Monday to weekdays'), findsOneWidget);
      for (final day in ['Tuesday', 'Wednesday', 'Thursday', 'Friday']) {
        expect(studyChip(day, '09:00', '10:00'), findsOneWidget, reason: day);
        expect(studyChip(day, '18:00', '21:00'), findsOneWidget, reason: day);
      }
      expect(addChip('Saturday'), findsOneWidget);
      expect((await storedWindows(tester, h)).length, 10);

      await tester.tap(undoAction());
      await tester.pumpAndSettle();
      expect(await storedWindows(tester, h), [
        (monday, at(9), at(10)),
        (monday, at(18), at(21)),
      ]);
      expect(studyChip('Tuesday', '09:00', '10:00'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('weekdays with different times: asks first; Cancel changes '
        'nothing', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [
        (monday, at(18), at(21)),
        (tuesday, at(7), at(8)),
        (DateTime.thursday, at(12), at(13)),
      ]);
      await openEditor(tester, h);
      final before = await tester.runAsync(() => fullDump(h.db));
      await copyFrom(tester, 'Monday');

      expect(find.text('Replace study times?'), findsOneWidget);
      expect(
        find.text(
          'Tuesday and Thursday already have different study times. '
          'Copying Monday replaces them. You can undo this.',
        ),
        findsOneWidget,
      );
      await tapDialogButton(tester, 'Cancel');
      expect(await tester.runAsync(() => fullDump(h.db)), before);
      expect(studyChip('Tuesday', '07:00', '08:00'), findsOneWidget);
      expect(find.textContaining('Copied'), findsNothing);
    }, variant: bothPlatforms);

    testWidgets('weekdays with different times: Replace copies, Undo restores '
        'what they had', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [
        (monday, at(18), at(21)),
        (tuesday, at(7), at(8)),
      ]);
      await openEditor(tester, h);
      await copyFrom(tester, 'Monday');
      await tapDialogButton(tester, 'Replace');

      expect(studyChip('Tuesday', '07:00', '08:00'), findsNothing);
      expect(studyChip('Tuesday', '18:00', '21:00'), findsOneWidget);
      expect(find.text('Copied Monday to weekdays'), findsOneWidget);

      await tester.tap(undoAction());
      await tester.pumpAndSettle();
      expect(studyChip('Tuesday', '07:00', '08:00'), findsOneWidget);
      expect(studyChip('Tuesday', '18:00', '21:00'), findsNothing);
      expect(studyChip('Wednesday', '18:00', '21:00'), findsNothing);
      expect(await storedWindows(tester, h), [
        (monday, at(18), at(21)),
        (tuesday, at(7), at(8)),
      ]);
    }, variant: bothPlatforms);

    testWidgets('a weekday that already matches is not asked about', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [
        (monday, at(18), at(21)),
        (tuesday, at(18), at(21)),
      ]);
      await openEditor(tester, h);
      await copyFrom(tester, 'Monday');
      expect(find.text('Replace study times?'), findsNothing);
      expect(studyChip('Friday', '18:00', '21:00'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('copying twice: the second says the weekdays already match', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [(monday, at(18), at(21))]);
      await openEditor(tester, h);
      await copyFrom(tester, 'Monday');
      await letSnackBarExpire(tester);
      final dump = await tester.runAsync(() => fullDump(h.db));
      await copyFrom(tester, 'Monday');
      expect(find.text('Weekdays already match Monday.'), findsOneWidget);
      expect(await tester.runAsync(() => fullDump(h.db)), dump);
    }, variant: bothPlatforms);

    testWidgets('a weekend day as the source fills Monday to Friday only', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [(saturday, at(10), at(16))]);
      await openEditor(tester, h);
      await copyFrom(tester, 'Saturday');
      for (final day in [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
      ]) {
        expect(studyChip(day, '10:00', '16:00'), findsOneWidget, reason: day);
      }
      expect(studyChip('Sunday', '10:00', '16:00'), findsNothing);
      expect(find.text('Copied Saturday to weekdays'), findsOneWidget);
    }, variant: bothPlatforms);

    testWidgets('a failure part way leaves every table as it was', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [
        (monday, at(18), at(21)),
        (tuesday, at(7), at(8)),
      ]);
      final repo = _FailsOnThird(h);
      await openEditor(
        tester,
        h,
        overrides: [availabilityRepositoryProvider.overrideWithValue(repo)],
      );
      final before = await tester.runAsync(() => fullDump(h.db));
      await copyFrom(tester, 'Monday');
      await tapDialogButton(tester, 'Replace');

      expect(find.textContaining('SEM-DB-003'), findsOneWidget);
      expect(
        repo.inserts,
        3,
        reason: 'two copies were written, then it failed',
      );
      expect(await tester.runAsync(() => fullDump(h.db)), before);
      expect(studyChip('Tuesday', '07:00', '08:00'), findsOneWidget);
      expect(studyChip('Wednesday', '18:00', '21:00'), findsNothing);
    }, variant: bothPlatforms);
  });
}

abstract final class StudyTimesDays {
  static const all = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
}
