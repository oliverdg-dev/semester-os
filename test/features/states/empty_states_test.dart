import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/availability/presentation/study_times_screen.dart';
import 'package:semester_os/features/subjects/presentation/subject_form_screen.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// UX_FLOWS §13 and the empty variants of Today and the Plan, word for word.
/// The strings here are literal on purpose: changing the copy in the app must
/// fail these tests. Each state also keeps its headline a heading, offers the
/// documented action, which works, and holds up at 360 wide with text 2.0, at
/// 1024 wide, and in light and dark.
class _Empty {
  const _Empty(
    this.name,
    this.headline,
    this.message,
    this.action, {
    required this.open,
    required this.after,
  });

  final String name;
  final String headline;
  final String message;

  /// The documented action, or null when the docs give none.
  final String? action;
  final Future<PlanHarness> Function(
    WidgetTester tester,
    double width,
    double height,
  )
  open;

  /// What the action leads to.
  final Finder Function() after;
}

Future<PlanHarness> _pump(
  WidgetTester tester,
  double width,
  double height, {
  String? tab,
  bool task = false,
  bool times = false,
  Future<void> Function(PlanHarness h)? more,
}) async {
  final h = PlanHarness(now: '2026-10-12 01:00');
  await tester.runAsync(() async {
    if (times) await h.addDailyWindow(16 * 60, 20 * 60);
    if (task) await h.addTask('Essay', estimate: 120, date: '2026-10-16');
    if (more != null) await more(h);
  });
  await pumpApp(
    tester,
    width: width,
    height: height,
    database: h.db,
    clock: h.clock,
    overrides: planOverrides(h),
  );
  if (tab != null) await goToTab(tester, tab);
  return h;
}

final _cases = <_Empty>[
  _Empty(
    'Today, no tasks',
    'Add your first deadline',
    'SemesterOS plans the rest.',
    'Quick add',
    open: (t, w, h) => _pump(t, w, h),
    after: () => find.text('Save and add another'),
  ),
  _Empty(
    'Today, no study times',
    'When can you study?',
    'Set your study times to get a plan.',
    'Set study times',
    open: (t, w, h) => _pump(t, w, h, task: true),
    after: () => find.byType(StudyTimesScreen),
  ),
  _Empty(
    'Plan, no plan',
    'No plan yet',
    'Add a deadline and your study times, then generate a plan.',
    'Generate plan',
    open: (t, w, h) => _pump(t, w, h, tab: 'Plan'),
    after: () => find.text('Nothing to schedule'),
  ),
  _Empty(
    'Plan, no study times',
    'When can you study?',
    'Your plan needs at least one study time.',
    'Set study times',
    open: (t, w, h) => _pump(t, w, h, tab: 'Plan', task: true),
    after: () => find.byType(StudyTimesScreen),
  ),
  _Empty(
    'Tasks',
    'Nothing due yet',
    'Add assignments, exams and readings as they come up.',
    'Quick add',
    open: (t, w, h) => _pump(t, w, h, tab: 'Tasks'),
    after: () => find.text('Save and add another'),
  ),
  _Empty(
    'Subjects',
    'No subjects yet',
    'Subjects group your tasks by course.',
    'Add subject',
    open: (t, w, h) async {
      final h2 = await _pump(t, w, h, tab: 'Tasks');
      await t.tap(find.text('Subjects'));
      await t.pumpAndSettle();
      return h2;
    },
    after: () => find.byType(SubjectFormScreen),
  ),
  _Empty(
    'Insights',
    'Insights appear after your first studied session',
    'Start a session and come back here.',
    'Go to Today',
    open: (t, w, h) => _pump(t, w, h, tab: 'Insights'),
    after: () => find.text('Add your first deadline'),
  ),
];

void main() {
  for (final c in _cases) {
    group(c.name, () {
      testWidgets('says exactly what the docs say, headline as a heading', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await c.open(tester, 400, 900);
        expect(find.text(c.headline), findsOneWidget);
        expect(find.text(c.message), findsOneWidget);
        expect(
          tester.getSemantics(find.text(c.headline)).flagsCollection.isHeader,
          isTrue,
        );
        // Calm: no error words, no code.
        expect(find.textContaining('Error code'), findsNothing);
        handle.dispose();
      }, variant: bothPlatforms);

      testWidgets('its action is there, works, and is the only filled one', (
        tester,
      ) async {
        await c.open(tester, 400, 900);
        final action = appButton(AppButtonKind.filled, c.action!);
        expect(action, findsOneWidget);
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(c.after(), findsWidgets);
      }, variant: bothPlatforms);

      for (final (w, hh, scale) in [
        (360.0, 640.0, 2.0),
        (1024.0, 768.0, 1.0),
      ]) {
        testWidgets('$w x $hh, text $scale: nothing overflows or is cut off', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await c.open(tester, w, hh);
          expect(find.text(c.headline), findsOneWidget);
          expect(tester.takeException(), isNull);
          expectNoTruncation(tester);
          final action = appButton(AppButtonKind.filled, c.action!);
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          expect(tester.getRect(action).right, lessThanOrEqualTo(w));
          expect(tester.getRect(action).bottom, lessThanOrEqualTo(hh));
        }, variant: bothPlatforms);
      }

      for (final dark in [false, true]) {
        testWidgets('${dark ? 'dark' : 'light'}: text contrast and targets', (
          tester,
        ) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final handle = tester.ensureSemantics();
          await c.open(tester, 400, 900);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(
            tester,
            meetsGuideline(
              isIos ? iOSTapTargetGuideline : androidTapTargetGuideline,
            ),
          );
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          handle.dispose();
        }, variant: bothPlatforms);
      }
    });
  }

  testWidgets('the Plan names an empty day when other days have sessions', (
    tester,
  ) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await tester.runAsync(() async {
      await h.addDailyWindow(16 * 60, 20 * 60);
      final task = await h.addTask('Essay', estimate: 120, date: '2026-10-16');
      await h.addSession(task.id, '2026-10-14', 17, 0);
    });
    await pumpApp(
      tester,
      database: h.db,
      clock: h.clock,
      overrides: planOverrides(h),
    );
    await goToTab(tester, 'Plan');
    // Today (Mon 12 Oct) has nothing planned; Wednesday does.
    expect(find.text('Nothing planned for this day.'), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('the Plan with open tasks, study times and no plan still says '
      'No plan yet', (tester) async {
    await _pump(tester, 400, 900, tab: 'Plan', task: true, times: true);
    expect(find.text('No plan yet'), findsOneWidget);
    expect(appButton(AppButtonKind.filled, 'Generate plan'), findsOneWidget);
    expect(find.text('Update plan'), findsNothing);
  }, variant: bothPlatforms);

  testWidgets(
    'the expanded tray says "Nothing is waiting." when all is planned',
    (tester) async {
      final h = PlanHarness(now: '2026-10-12 01:00');
      await tester.runAsync(() async {
        await h.addDailyWindow(16 * 60, 20 * 60);
        final task = await h.addTask(
          'Essay',
          estimate: 120,
          date: '2026-10-16',
        );
        await h.addSession(task.id, '2026-10-14', 17, 0, minutes: 120);
      });
      await pumpApp(
        tester,
        width: 1024,
        height: 768,
        database: h.db,
        clock: h.clock,
        overrides: planOverrides(h),
      );
      await goToTab(tester, 'Plan');
      expect(find.text('Nothing is waiting.'), findsOneWidget);
    },
    variant: bothPlatforms,
  );
}
