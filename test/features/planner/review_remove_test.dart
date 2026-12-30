import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/proposal_review_screen.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// "Remove session" on a conflict row of the review (UX_FLOWS §6): it asks,
/// removes the session, and builds the proposal again, as after Unpin.
class _Gated extends StudySessionRepository {
  _Gated(super.db, {required super.clock, required this.gate});

  final Gate gate;
  int removes = 0;

  @override
  Future<StudySession> remove(String id) async {
    removes++;
    gate.reached.complete();
    await gate.release.future;
    return super.remove(id);
  }
}

Finder _remove() => find.text('Remove session');
Finder _accept() => appButton(AppButtonKind.filled, PlanCopy.accept);

void main() {
  PlanHarness monday() => PlanHarness(now: '2026-10-12 01:00');

  /// A pinned session at 07:00, outside the study times: a conflict.
  Future<String> conflict(WidgetTester tester, PlanHarness h) async {
    final ids = await seedStudent(tester, h);
    final pinned = (await tester.runAsync(
      () => h.addSession(ids.essay, '2026-10-13', 7, 0, pinned: true),
    ))!;
    return pinned.id;
  }

  Future<void> openReview(
    WidgetTester tester,
    PlanHarness h, {
    List<Override> overrides = const [],
    double width = 400,
  }) async {
    await pumpPlan(tester, h, width: width, overrides: overrides);
    await tapPlanAction(tester, PlanCopy.updatePlan);
  }

  testWidgets('Remove session sits beside Unpin on a pinned conflict', (
    tester,
  ) async {
    final h = monday();
    await conflict(tester, h);
    await openReview(tester, h);
    expect(find.text('Outside your study times'), findsOneWidget);
    expect(_remove(), findsOneWidget);
    expect(find.text(PlanCopy.unpin), findsOneWidget);
  }, variant: bothPlatforms);

  for (final pinned in [true, false]) {
    final kind = pinned ? 'pinned' : 'unpinned (earlier build)';

    Future<String> parked(WidgetTester tester, PlanHarness h) async {
      final ids = await seedStudent(tester, h);
      final session = (await tester.runAsync(
        () => h.addSession(
          ids.essay,
          '2026-10-13',
          7,
          0,
          pinned: pinned,
          startedAt: h.now,
          accumulatedSeconds: 600,
        ),
      ))!;
      return session.id;
    }

    testWidgets('$kind parked session in conflict: Details, never '
        'Unpin or Remove, and Accept keeps its studied time', (tester) async {
      final h = monday();
      final id = await parked(tester, h);
      await openReview(tester, h);
      expect(find.text('Outside your study times'), findsOneWidget);
      expect(find.text(PlanCopy.unpin), findsNothing);
      expect(_remove(), findsNothing);
      expect(find.text('Details'), findsOneWidget);

      await tester.ensureVisible(_accept());
      await tester.pumpAndSettle();
      await tester.tap(_accept());
      await tester.pumpAndSettle();
      expect(find.text(PlanCopy.planUpdated), findsOneWidget);
      final kept = await tester.runAsync(() => h.sessions.find(id));
      expect(kept!.accumulatedSeconds, 600);
    }, variant: bothPlatforms);

    testWidgets('$kind parked: Details opens the session, and Back without '
        'a change keeps the proposal', (tester) async {
      final h = monday();
      await parked(tester, h);
      await openReview(tester, h);
      final before = reviewState(tester).proposal!.id;
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(find.text('Complete'), findsOneWidget);
      expect(find.text(PlanCopy.unpin), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(reviewState(tester).proposal!.id, before);
    }, variant: bothPlatforms);

    testWidgets('$kind parked: expanded side panel, Details opens and Back '
        'keeps the proposal', (tester) async {
      final h = monday();
      await parked(tester, h);
      await openReview(tester, h, width: 1200);
      expect(find.byType(ProposalSidePanel), findsOneWidget);
      final before = reviewState(tester).proposal!.id;
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(find.text('Complete'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ProposalSidePanel), findsOneWidget);
      expect(find.text('Outside your study times'), findsOneWidget);
      expect(reviewState(tester).proposal!.id, before);
    }, variant: bothPlatforms);

    testWidgets('$kind parked: completing it from Details rebuilds the '
        'proposal without the conflict', (tester) async {
      final h = monday();
      final id = await parked(tester, h);
      await openReview(tester, h);
      final before = reviewState(tester).proposal!.id;
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Complete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      final done = await tester.runAsync(() => h.sessions.find(id));
      expect(done!.status, SessionStatus.completed);
      expect(done.actualMinutes, 10);
      expect(reviewState(tester).proposal!.id, isNot(before));
      expect(find.text('Conflicts'), findsNothing);
    }, variant: bothPlatforms);
  }

  testWidgets('confirmed: the session is gone, the conflict with it, and '
      'the proposal is built again; the banner rises once', (tester) async {
    final h = monday();
    final id = await conflict(tester, h);
    await openReview(tester, h);
    final before = reviewState(tester);
    await tester.tap(_remove());
    await tester.pumpAndSettle();
    expect(find.text('Remove this session?'), findsOneWidget);
    await tapDialogButton(tester, 'Remove session');
    await tester.pumpAndSettle();

    expect(await tester.runAsync(() => h.sessions.find(id)), isNull);
    expect(find.text('Conflicts'), findsNothing);
    expect(find.text('Review plan'), findsOneWidget);
    expect(
      identical(reviewState(tester), before),
      isFalse,
      reason: 'a new proposal was generated',
    );
    final reasons = containerOf(tester).read(planAttentionProvider).reasons;
    expect(reasons.map((r) => r.kind), [AttentionKind.sessionRemoved]);
  }, variant: bothPlatforms);

  testWidgets('Cancel removes nothing and keeps the conflict', (tester) async {
    final h = monday();
    final id = await conflict(tester, h);
    await openReview(tester, h);
    await tester.tap(_remove());
    await tester.pumpAndSettle();
    await tapDialogButton(tester, 'Cancel');
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => h.sessions.find(id)), isNotNull);
    expect(find.text('Outside your study times'), findsOneWidget);
    expect(containerOf(tester).read(planAttentionProvider).reasons, isEmpty);
  }, variant: bothPlatforms);

  testWidgets('while it works Accept is off and a second tap removes once', (
    tester,
  ) async {
    final h = monday();
    final gate = Gate();
    late _Gated repo;
    await conflict(tester, h);
    repo = _Gated(h.db, clock: h.clock, gate: gate);
    await openReview(
      tester,
      h,
      overrides: [studySessionRepositoryProvider.overrideWithValue(repo)],
    );
    await tester.tap(_remove());
    await tester.pumpAndSettle();
    await tapDialogButton(tester, 'Remove session');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.widget<AppButton>(_accept()).onPressed, isNull);
    gate.release.complete();
    await tester.pumpAndSettle();
    expect(repo.removes, 1);
    expect(tester.widget<AppButton>(_accept()).onPressed, isNotNull);
  }, variant: bothPlatforms);

  testWidgets('a proposal made before the session was removed is refused', (
    tester,
  ) async {
    final h = monday();
    final id = await conflict(tester, h);
    await openReview(tester, h);
    // The session goes away behind the review's back.
    h.advance(const Duration(seconds: 5));
    await tester.runAsync(() => h.sessions.remove(id));
    final before = await tester.runAsync(
      () => h.db
          .customSelect('SELECT COUNT(*) AS n FROM study_sessions')
          .getSingle(),
    );
    await tester.ensureVisible(_accept());
    await tester.tap(_accept());
    await tester.pumpAndSettle();
    final after = await tester.runAsync(
      () => h.db
          .customSelect('SELECT COUNT(*) AS n FROM study_sessions')
          .getSingle(),
    );
    expect(after!.data['n'], before!.data['n'], reason: 'nothing was written');
    expect(find.text('Your plan changed. Regenerate?'), findsOneWidget);
  }, variant: bothPlatforms);
}
