import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// "Close" on a plan that changes nothing is the only way out of the banner
/// (UX_FLOWS §6). Now is Mon 12 Oct, 09:00 Manila.
void main() {
  PlanHarness harness() => PlanHarness(now: '2026-10-12 01:00');

  Future<T> run<T>(WidgetTester tester, Future<T> Function() body) async {
    final result = await tester.runAsync(body);
    await tester.pumpAndSettle();
    return result as T;
  }

  bool banner(WidgetTester tester) =>
      containerOf(tester).read(planAttentionProvider).needsAttention;

  Future<List<AttentionReason>> stored(WidgetTester tester, PlanHarness h) =>
      run(tester, () => readAttention(h.db));

  Future<int?> mark(WidgetTester tester, PlanHarness h) =>
      run(tester, () => readAnswered(h.db, h.now.millisecondsSinceEpoch));

  /// Call once the app is up: tear-downs run last first, so the app is unmounted
  /// before the database closes and a failing test reports instead of hanging.
  void unmountAtEnd(WidgetTester tester) =>
      addTearDown(() => tester.pumpWidget(const SizedBox()));

  Future<void> review(WidgetTester tester) async {
    await run(tester, () => reviewOf(tester).generate());
    await tester.pumpAndSettle();
    expect(find.text(PlanCopy.close), findsOneWidget);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.ensureVisible(find.text(PlanCopy.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text(PlanCopy.close));
    await tester.pumpAndSettle();
  }

  /// Study times on Sundays only, and a task due before the next one: nothing
  /// can be placed, and the new task raised the banner.
  Future<PlanHarness> nothingFits(
    WidgetTester tester, {
    double width = 400,
  }) async {
    final h = harness();
    await run(tester, () => h.addDailyWindow(16 * 60, 17 * 60));
    await run(tester, () async {
      for (final w in await h.availability.windows()) {
        if (w.dayOfWeek != DateTime.sunday) {
          await h.availability.deleteWindow(w.id);
        }
      }
    });
    await pumpPlan(tester, h, width: width);
    unmountAtEnd(tester);
    await run(
      tester,
      () => h.addTask('Essay', estimate: 60, date: '2026-10-14'),
    );
    expect(banner(tester), isTrue);
    return h;
  }

  testWidgets('a missed session and a pinned one: Close clears the banner', (
    tester,
  ) async {
    final h = harness();
    await run(tester, () async {
      final task = await h.addTask('Essay', estimate: 60, date: '2026-10-16');
      await h.addDailyWindow(16 * 60, 20 * 60);
      await h.addSession(task.id, '2026-10-12', 7, 0);
      await h.addSession(task.id, '2026-10-13', 16, 0, pinned: true);
    });
    await pumpPlan(tester, h);
    unmountAtEnd(tester);
    expect(banner(tester), isTrue);
    await review(tester);
    await close(tester);
    expect(banner(tester), isFalse);
    expect(await stored(tester, h), isEmpty);
    expect(await mark(tester, h), h.now.millisecondsSinceEpoch);
    expect(find.text(PlanCopy.planUpdated), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('studied more than planned, task left open: Close clears it', (
    tester,
  ) async {
    final h = harness();
    await run(tester, () async {
      final task = await h.addTask('Essay', estimate: 60, date: '2026-10-16');
      await h.addDailyWindow(16 * 60, 20 * 60);
      final session = await h.addSession(task.id, '2026-10-12', 8, 0);
      await h.sessions.start(session.id);
      await clearAttention(h.db);
      await h.sessions.complete(session.id, actualMinutes: 120);
    });
    // As after a restart: the reason is read back from the file.
    await pumpApp(
      tester,
      database: h.db,
      clock: h.clock,
      overrides: planOverrides(h),
    );
    unmountAtEnd(tester);
    await goToTab(tester, 'Plan');
    expect(
      (await stored(tester, h)).single.kind,
      AttentionKind.effortDifference,
    );
    expect(banner(tester), isTrue);
    await review(tester);
    await close(tester);
    expect(banner(tester), isFalse);
    expect(await stored(tester, h), isEmpty);
    expect(await mark(tester, h), h.now.millisecondsSinceEpoch);
  }, variant: bothPlatforms);

  testWidgets('work that does not fit is still in the tray afterwards', (
    tester,
  ) async {
    final h = await nothingFits(tester);
    await review(tester);
    await close(tester);
    expect(banner(tester), isFalse);
    expect(find.textContaining('Essay'), findsWidgets);
    expect(find.text(PlanCopy.notPlanned(60)), findsOneWidget);
    expect(await stored(tester, h), isEmpty);
  }, variant: bothPlatforms);

  testWidgets('Back writes nothing', (tester) async {
    final h = await nothingFits(tester);
    final before = await run(tester, () => fullDump(h.db));
    await review(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(PlanCopy.close), findsNothing);
    expect(await run(tester, () => fullDump(h.db)), before);
    expect(banner(tester), isTrue);
  }, variant: bothPlatforms);

  testWidgets('the data changed meanwhile: nothing is cleared and the stale '
      'banner shows', (tester) async {
    final h = await nothingFits(tester);
    await review(tester);
    await run(tester, () => h.addTask('Quiz', date: '2026-10-14'));
    final before = await run(tester, () => fullDump(h.db));
    await close(tester);
    expect(find.textContaining('SEM-PLAN-001'), findsOneWidget);
    expect(await run(tester, () => fullDump(h.db)), before);
    expect(banner(tester), isTrue);
    // Now it only closes.
    await close(tester);
    expect(find.text(PlanCopy.close), findsNothing);
    expect(await run(tester, () => fullDump(h.db)), before);
  }, variant: bothPlatforms);

  testWidgets('a failed write is reported and clears nothing', (tester) async {
    final h = await nothingFits(tester);
    await review(tester);
    await run(
      tester,
      () => h.db.customStatement(
        'CREATE TRIGGER keep BEFORE DELETE ON attention_reasons '
        "BEGIN SELECT RAISE(ABORT, 'disk'); END",
      ),
    );
    final before = await run(tester, () => fullDump(h.db));
    await close(tester);
    expect(find.textContaining('SEM-DB-003'), findsWidgets);
    expect(find.text(PlanCopy.close), findsOneWidget);
    expect(await run(tester, () => fullDump(h.db)), before);
    expect(banner(tester), isTrue);
  }, variant: bothPlatforms);

  Future<void> failDeletes(WidgetTester tester, PlanHarness h) => run(
    tester,
    () => h.db.customStatement(
      'CREATE TRIGGER keep BEFORE DELETE ON attention_reasons '
      "BEGIN SELECT RAISE(ABORT, 'disk'); END",
    ),
  );

  for (final (size, width) in [('compact', 400.0), ('expanded', 1200.0)]) {
    for (final what in ['a failed write', 'SEM-PLAN-001', 'SEM-PLAN-002']) {
      testWidgets('$size, $what: the next Close leaves and writes nothing; a '
          'later one still acknowledges', (tester) async {
        final h = await nothingFits(tester, width: width);
        if (what == 'SEM-PLAN-002') {
          // A pinned session that begins after the plan was built.
          await run(tester, () async {
            final task = (await h.tasks.listAll()).first.task;
            await h.addSession(task.id, '2026-10-12', 10, 0, pinned: true);
          });
        }
        await review(tester);
        if (what == 'a failed write') await failDeletes(tester, h);
        if (what == 'SEM-PLAN-001') {
          await run(tester, () => h.addTask('Quiz', date: '2026-10-14'));
        }
        if (what == 'SEM-PLAN-002') h.advance(const Duration(hours: 2));
        final before = await run(tester, () => fullDump(h.db));

        await close(tester);
        expect(
          find.textContaining(what == 'a failed write' ? 'SEM-DB-003' : what),
          findsWidgets,
        );
        expect(find.text(PlanCopy.close), findsOneWidget);
        await close(tester);
        expect(find.text(PlanCopy.close), findsNothing);
        expect(await run(tester, () => fullDump(h.db)), before);
        expect(banner(tester), isTrue);

        if (what == 'a failed write') {
          await run(tester, () => h.db.customStatement('DROP TRIGGER keep'));
        }
        await review(tester);
        await close(tester);
        expect(banner(tester), isFalse);
        expect(await stored(tester, h), isEmpty);
      }, variant: bothPlatforms);
    }
  }
}
