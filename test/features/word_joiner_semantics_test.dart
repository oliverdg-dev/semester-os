import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';

import '../support/plan_harness.dart';
import '../support/plan_ui.dart';
import '../support/session_ui.dart';
import '../support/study_times_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Time ranges carry a word joiner so they stay on one line; no screen reader
/// string may. And the review's conflict rows name the slot that conflicts.
void main() {
  /// Every string of every semantics node on screen.
  Future<void> expectNoJoiner(WidgetTester tester, String where) async {
    final handle = tester.ensureSemantics();
    await tester.pump();
    final found = <String>[];
    void visit(SemanticsNode node) {
      final d = node.getSemanticsData();
      found.addAll(
        [d.label, d.value, d.hint, d.tooltip].where((s) => s.isNotEmpty),
      );
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(
      tester
          .binding
          .renderViews
          .first
          .owner!
          .semanticsOwner!
          .rootSemanticsNode!,
    );
    expect(found, isNotEmpty, reason: where);
    expect(found.where((s) => s.contains('\u2060')), isEmpty, reason: where);
    handle.dispose();
  }

  /// "Now" Tue 13 Oct 15:00 in Manila, study times 16:00-21:00. Two pinned
  /// sessions on Wed 14 Oct at 07:00 and 09:00, outside them: a parked one
  /// (begun Mon 12 Oct 19:00) and one never begun.
  Future<(PlanHarness, String)> seedConflicts(WidgetTester tester) async {
    final h = todayHarness();
    final task = await seedEssay(tester, h);
    final id = await seed(tester, () async {
      // Work nothing covers yet, so the review has sessions of its own.
      await h.addTask('Reading', estimate: 60);
      await h.addSession(
        task,
        '2026-10-14',
        7,
        0,
        pinned: true,
        startedAt: h.instant('2026-10-12', 19),
        accumulatedSeconds: 600,
      );
      await h.availability.addBusyTime(
        BusyTimeInput(
          date: CivilDate.parse('2026-10-15'),
          startMinute: 14 * 60,
          endMinute: 15 * 60,
        ),
      );
      final s = await h.addSession(task, '2026-10-14', 9, 0, pinned: true);
      await h.addSession(task, '2026-10-13', 18, 0);
      return s.id;
    });
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return (h, id);
  }

  Future<void> openReview(WidgetTester tester, PlanHarness h) async {
    await pumpPlan(tester, h, height: 2400);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tapPlanAction(tester, PlanCopy.updatePlan);
  }

  testWidgets('a conflict row names the planned slot, and says so for a '
      'begun session', (tester) async {
    final (h, _) = await seedConflicts(tester);
    await openReview(tester, h);
    expect(
      find.text('Planned for Wed 14 Oct, 07:00\u2060–\u206008:00'),
      findsOneWidget,
    );
    expect(find.text('Wed 14 Oct, 09:00\u2060–\u206010:00'), findsOneWidget);
    expect(
      find.textContaining('Mon 12 Oct'),
      findsNothing,
      reason: 'its start',
    );
  }, variant: bothPlatforms);

  testWidgets('review with conflicts, "Why here?" and the remove dialog', (
    tester,
  ) async {
    final (h, _) = await seedConflicts(tester);
    await openReview(tester, h);
    await expectNoJoiner(tester, 'review');
    final why = find.text(PlanCopy.whyHere).first;
    await tester.ensureVisible(why);
    await tester.tap(why);
    await tester.pumpAndSettle();
    await expectNoJoiner(tester, 'why here');
    final remove = find.text(SessionCopy.removeSession).first;
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.textContaining('Wed 14 Oct, 09:00\u2060'), findsWidgets);
    await expectNoJoiner(tester, 'remove dialog');
  }, variant: bothPlatforms);

  testWidgets('Today and the session detail', (tester) async {
    final (h, id) = await seedConflicts(tester);
    await pumpToday(tester, h, settle: true);
    await expectNoJoiner(tester, 'Today');
    await pushRoute(
      tester,
      Routes.sessionDetail(Routes.today),
      params: {'id': id},
    );
    await expectNoJoiner(tester, 'detail');
  }, variant: bothPlatforms);

  for (final (name, width) in [('agenda', 400.0), ('grid', 1024.0)]) {
    testWidgets('Plan $name', (tester) async {
      final (h, _) = await seedConflicts(tester);
      await pumpPlan(tester, h, width: width);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await expectNoJoiner(tester, name);
    }, variant: bothPlatforms);
  }

  testWidgets('study times and the delete dialogs', (tester) async {
    final (h, _) = await seedConflicts(tester);
    await openEditor(tester, h);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await expectNoJoiner(tester, 'study times');
    for (final (row, delete) in [
      (studyChip('Monday', '16:00', '21:00'), 'Delete study time'),
      (find.text('Thu 15 Oct'), 'Delete busy time'),
    ]) {
      await tapVisible(tester, row);
      await expectNoJoiner(tester, 'form');
      await tapVisible(tester, find.text(delete));
      expect(find.textContaining('\u2060'), findsWidgets, reason: delete);
      await expectNoJoiner(tester, delete);
      await tapDialogButton(tester, 'Cancel');
      await systemBack(tester);
    }
  }, variant: bothPlatforms);
}
