import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/a11y_ui.dart';
import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/session_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';

/// A screen reader hears durations in words on every kind of row, and hears
/// names that look like durations as typed (a subject "Unit 3 h", a task
/// "Read 5 m").
const _subject = 'Unit 3 h';
const _title = 'Read 5 m';
const _lab = 'Lab 2 h';

final _short = RegExp(r'\d[ \u00a0][hm](?![A-Za-z0-9])');

/// Nothing the app wrote is read as "45 m"; the names are read as they are.
void _expectSpoken(
  WidgetTester tester,
  String where, {
  Iterable<String> names = const [_title, _subject],
  String? words,
}) {
  final nodes = spokenNodes(tester);
  final wrong = [
    for (final n in nodes)
      if (_short.hasMatch(
        [_title, _subject, _lab].fold(n, (s, name) => s.replaceAll(name, '')),
      ))
        n,
  ];
  expect(wrong, isEmpty, reason: '$where: durations read short');
  final all = nodes.join('\n');
  for (final name in names) {
    expect(all, contains(name), reason: '$where: the name as typed');
  }
  expect(all, isNot(contains('Unit 3 hour')), reason: where);
  expect(all, isNot(contains('Read 5 minute')), reason: where);
  if (words != null) expect(all, contains(words), reason: where);
}

/// Today 15:00: the task with a session at 16:00 and one done this morning,
/// and a second task with work no session covers.
Future<(PlanHarness, String)> _seed(WidgetTester tester) async {
  final h = todayHarness();
  var id = '';
  await tester.runAsync(() async {
    await h.addDailyWindow(16 * 60, 21 * 60);
    final s = await h.subjects.create(
      const SubjectInput(name: _subject, colorIndex: 0),
    );
    final task = await h.addTask(
      _title,
      estimate: 120,
      date: '2026-10-16',
      subjectId: s.id,
    );
    await h.addTask(_lab, estimate: 90, date: '2026-10-30', subjectId: s.id);
    await h.addSession(task.id, '2026-10-13', 16, 0, minutes: 45);
    await h.addSession(task.id, '2026-10-14', 16, 0, minutes: 75);
    id = task.id;
  });
  return (h, id);
}

Future<void> _show(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Today: next action, sessions, progress and deadlines', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final (h, _) = await _seed(tester);
    await pumpToday(tester, h, height: 2400, settle: true);
    _expectSpoken(tester, 'Today', words: '45 minutes');
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('a running session: Today, the bar and the timer', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = todayHarness();
    final task = (await tester.runAsync(() async {
      final s = await h.subjects.create(
        const SubjectInput(name: _subject, colorIndex: 0),
      );
      return h.addTask(_title, date: '2026-10-16', subjectId: s.id);
    }))!;
    await runningSession(tester, h, task.id, minutes: 45);
    await pumpToday(tester, h, height: 2400);
    _expectSpoken(tester, 'Today, running', words: '5 minutes of 45 minutes');
    await tester.tap(find.text('Plan').last);
    await settleUi(tester);
    _expectSpoken(tester, 'the bar', words: '5 minutes of 45 minutes');
    await openTimerFromBar(tester);
    _expectSpoken(tester, 'timer', words: '45 minutes planned');
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('the long-session question', (tester) async {
    final handle = tester.ensureSemantics();
    final h = todayHarness();
    final task = (await tester.runAsync(() async {
      final s = await h.subjects.create(
        const SubjectInput(name: _subject, colorIndex: 0),
      );
      return h.addTask(_title, date: '2026-10-16', subjectId: s.id);
    }))!;
    await runningSession(tester, h, task.id, minutes: 45, minutesAgo: 185);
    await pumpToday(tester, h, height: 2400);
    await settleUi(tester);
    expect(find.text('Still studying $_title?'), findsOneWidget);
    _expectSpoken(
      tester,
      'long session',
      names: const [_title],
      words: '3 hours 5 minutes',
    );
    handle.dispose();
  }, variant: bothPlatforms);

  for (final (name, width, scale) in [
    ('the day strip and its agenda', 390.0, 1.0),
    ('the 3-day grid', 700.0, 1.0),
    ('the week grid and tray', 1024.0, 1.0),
    ('the large-text agenda', 390.0, 2.0),
  ]) {
    testWidgets('Plan: $name', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final handle = tester.ensureSemantics();
      final (h, _) = await _seed(tester);
      await pumpPlan(tester, h, width: width, height: 2400);
      _expectSpoken(tester, name, words: width < 600 ? null : 'of study');
      handle.dispose();
    }, variant: bothPlatforms);
  }

  testWidgets('plan review: rows, their "Why here?" and the warnings', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final (h, id) = await _seed(tester);
    await pumpPlan(tester, h, height: 3000);
    await presentProposal(
      tester,
      handmadeProposal(
        zone: h.zone,
        generatedAtUtcMs: h.now.millisecondsSinceEpoch,
        moved: [(id, h.ms('2026-10-13', 16), h.ms('2026-10-13', 17), 45)],
        movedFromMinutes: 75,
        unscheduled: [
          sched.UnscheduledItem(
            taskKey: id,
            minutes: 90,
            reason: sched.UnscheduledReason.notEnoughTime,
          ),
        ],
        warnings: [
          const sched.TermOverload(60),
          sched.OverloadedDay(sched.CivilDate(2026, 10, 14), 30),
        ],
      ),
    );
    _expectSpoken(tester, 'review', words: '45 minutes');
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('session detail: length and studied', (tester) async {
    final handle = tester.ensureSemantics();
    final (h, _) = await _seed(tester);
    await pumpPlan(tester, h, height: 2400);
    final row = find.text(_title).first;
    await _show(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    _expectSpoken(tester, 'detail', words: 'Length, 45 minutes');
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('Tasks: progress, the delete question and quick add', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final (h, id) = await _seed(tester);
    await tester.runAsync(() async {
      await h.addSession(
        id,
        '2026-10-12',
        16,
        0,
        status: SessionStatus.completed,
        startedAt: h.instant('2026-10-12', 16),
        endedAt: h.instant('2026-10-12', 17),
        actualMinutes: 45,
      );
    });
    await pumpPlan(tester, h, height: 2400, openPlanTab: false);
    await goToTab(tester, 'Tasks');
    _expectSpoken(tester, 'Tasks', words: 'Studied 45 minutes of 2 hours');
    await rowAction(tester, name: _title, action: 'Delete');
    _expectSpoken(
      tester,
      'delete',
      names: const [_title],
      words: '45 minutes of tracked time',
    );
    await tapDialogButton(tester, 'Cancel');
    await openQuickAdd(tester);
    _expectSpoken(tester, 'quick add', names: const [], words: 'Plans 2 hours');
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('planning defaults choices', (tester) async {
    final handle = tester.ensureSemantics();
    final (h, _) = await _seed(tester);
    await pumpPlan(tester, h, height: 2400, openPlanTab: false);
    await openPlanningDefaults(tester);
    _expectSpoken(tester, 'planning defaults', names: const []);
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('onboarding: session length, break and daily limit', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = todayHarness();
    addTearDown(h.db.close);
    await pumpOnboarding(tester, h, height: 1600);
    await tapText(tester, OnboardingCopy.getStarted);
    await tapText(tester, OnboardingCopy.continueLabel);
    _expectSpoken(tester, 'rhythm', names: const [], words: '50 minutes');
    _expectSpoken(tester, 'rhythm break', names: const [], words: '10 minutes');
    await tapText(tester, OnboardingCopy.continueLabel);
    _expectSpoken(tester, 'limits', names: const [], words: '4 hours');
    handle.dispose();
  }, variant: bothPlatforms);
}
