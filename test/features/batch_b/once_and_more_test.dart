import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/attention_banner.dart';
import 'package:semester_os/features/dashboard/presentation/today_copy.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/domain/proposal_view.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/planner/presentation/proposal_review_body.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/fake_zones.dart';
import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/today_ui.dart';
import '../../support/ui_helpers.dart';
import '../planner/proposal_review_test.dart'
    show acceptButton, mondayMorning, openFirstPlan;
import 'support.dart';

void main() {
  group('the attention banner is told once across the tabs', () {
    testWidgets('once per appearance, and again after it clears', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final h = todayHarness();
      final task = await seedEssay(tester, h);
      await tester.runAsync(() => h.addSession(task, '2026-10-13', 18, 0));
      await pumpToday(tester, h, settle: true);
      final attention = appContainer(tester)
          .read(planAttentionProvider.notifier);
      Finder title() => find
          .descendant(
            of: find.byType(AttentionBanner),
            matching: find.text(PlanCopy.attentionTitle),
          )
          .hitTestable();
      List<String> said() => [
        for (final a in tester.takeAnnouncements()) a.message,
      ];
      bool live() => tester.getSemantics(title()).flagsCollection.isLiveRegion;
      Future<void> raise() async {
        attention.raise(AttentionKind.taskCreated, 'x');
        await settleUi(tester);
      }

      /// What the screen reader is told on the page in view: an announcement
      /// on iOS, a live region on Android.
      void expectTold(bool told) {
        expect(said(), isIos && told ? [PlanCopy.attentionTitle] : isEmpty);
        expect(live(), !isIos && told);
      }

      tester.takeAnnouncements();
      await raise();
      expectTold(true);
      for (var i = 0; i < 2; i++) {
        await goToTab(tester, 'Plan');
        expectTold(false);
        await goToTab(tester, 'Today');
        expectTold(false);
      }
      // Gone and back while the other tab is open.
      await goToTab(tester, 'Plan');
      attention.clear();
      await settleUi(tester);
      expect(title(), findsNothing);
      await raise();
      expectTold(true);
      await goToTab(tester, 'Today');
      expectTold(false);
      handle.dispose();
    }, variant: bothPlatforms);
  });

  testWidgets('the overdue banner is told again after it clears and returns', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = todayHarness();
    await pumpToday(tester, h, settle: true);
    final title = TodayCopy.overdueTitle(1);
    tester.takeAnnouncements();
    for (var round = 0; round < 2; round++) {
      final task = (await tester.runAsync(
        () => h.addTask('Late $round', date: '2026-10-09'),
      ))!;
      await settleUi(tester);
      // "Your plan needs attention" outranks it (DESIGN_SYSTEM §8).
      appContainer(tester).read(planAttentionProvider.notifier).clear();
      await settleUi(tester);
      final said = [for (final a in tester.takeAnnouncements()) a.message];
      // The plan banner spoke first; only this one is counted.
      expect(said.where((m) => m == title).length, isIos ? 1 : 0);
      expect(
        tester.getSemantics(find.text(title)).flagsCollection.isLiveRegion,
        !isIos,
      );
      await tester.runAsync(() => h.tasks.delete(task.id));
      await settleUi(tester);
      expect(find.text(title), findsNothing);
    }
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('the review refusal is told again after a regenerate', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = mondayMorning();
    await seedStudent(tester, h);
    await openFirstPlan(tester, h);
    const title = 'Your plan changed. Regenerate?';
    tester.takeAnnouncements();
    for (var round = 0; round < 2; round++) {
      await tester.runAsync(() => h.addTask('Lab $round', estimate: 60));
      await tester.pumpAndSettle();
      await tester.ensureVisible(acceptButton());
      await tester.pumpAndSettle();
      await tester.tap(acceptButton());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(title));
      await tester.pumpAndSettle();
      final said = [for (final a in tester.takeAnnouncements()) a.message];
      expect(said.where((m) => m == title).length, isIos ? 1 : 0);
      expect(
        tester.getSemantics(find.text(title)).flagsCollection.isLiveRegion,
        !isIos,
      );
      await tester.ensureVisible(find.text(PlanCopy.regenerate));
      await tester.pumpAndSettle();
      await tester.tap(find.text(PlanCopy.regenerate));
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
    }
    handle.dispose();
  }, variant: bothPlatforms);

  testWidgets('the snackbar action keeps a 44 pt target and contrast '
      '(shared Material snackbar, iOS too)', (tester) async {
    for (final dark in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(
            dark ? Brightness.dark : Brightness.light,
            platform: TargetPlatform.iOS,
          ),
          home: const Scaffold(),
        ),
      );
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .showSnackBar(
            SnackBar(
              content: const Text('Task deleted'),
              action: SnackBarAction(label: 'Undo', onPressed: () {}),
            ),
          );
      await tester.pumpAndSettle();
      final button = find.widgetWithText(TextButton, 'Undo');
      final size = tester.getSize(button);
      expect(size.height, greaterThanOrEqualTo(44));
      expect(size.width, greaterThanOrEqualTo(44));
      final handle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      handle.dispose();
    }
  });

  testWidgets('the whole line of what changes, a length change not counted '
      'as a move', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    final ids = await seedStudent(tester, h);
    await pumpPlan(tester, h);
    await presentProposal(
      tester,
      handmadeProposal(
        zone: h.zone,
        generatedAtUtcMs: h.now.millisecondsSinceEpoch,
        movedFromMinutes: 20,
        added: [(ids.essay, h.ms('2026-10-13', 7), 60)],
        moved: [
          (ids.essay, h.ms('2026-10-13', 18), h.ms('2026-10-13', 18), 50),
          (ids.reading, h.ms('2026-10-14', 18), h.ms('2026-10-14', 19), 50),
        ],
        removed: [(ids.reading, h.ms('2026-10-15', 18), 60)],
        unchanged: [(ids.essay, h.ms('2026-10-16', 18), 60)],
      ),
    );
    expect(
      find.text(
        '1 added · 1 moved · 1 changed length · 1 removed · 1 unchanged',
      ),
      findsOneWidget,
    );
  }, variant: bothPlatforms);

  test('the two 01:30s of a fall-back night are a move', () {
    final ny = newYork();
    final first = DateTime.utc(2026, 11, 1, 5, 30).millisecondsSinceEpoch;
    final second = first + Duration.millisecondsPerHour;
    ReviewItem item(int from, int to) => buildProposalView(
      handmadeProposal(
        zone: ny,
        moved: [('essay', from, to, 30)],
        movedFromMinutes: 20,
      ),
      zone: ny,
      weekStartDay: 1,
    ).weeks.single.items.single;
    final moved = item(first, second);
    expect(moved.sameStart, isFalse);
    expect(PlanCopy.changeLabel(moved), 'Moved');
    expect(PlanCopy.changeLabel(item(first, first)), 'Length changed');
  });

  testWidgets('667 x 375 at text 2.0 with a snackbar: Accept stays', (
    tester,
  ) async {
    useScale(tester, 2);
    final h = PlanHarness(now: '2026-10-12 01:00');
    final ids = await seedStudent(tester, h);
    await pumpPlan(tester, h, width: 667, height: 375);
    await presentProposal(
      tester,
      handmadeProposal(
        zone: h.zone,
        generatedAtUtcMs: h.now.millisecondsSinceEpoch,
        added: [(ids.essay, h.ms('2026-10-13', 16), 60)],
        unscheduled: [
          sched.UnscheduledItem(
            taskKey: ids.reading,
            minutes: 60,
            reason: sched.UnscheduledReason.notEnoughTime,
          ),
        ],
      ),
    );
    ScaffoldMessenger.of(
      tester.element(find.byType(ProposalReviewBody)),
    ).showSnackBar(const SnackBar(content: Text('A message'), persist: false));
    await tester.pumpAndSettle();
    final accept = tester.getRect(
      appButton(AppButtonKind.filled, PlanCopy.accept),
    );
    final body = tester.getRect(find.byType(ProposalReviewBody));
    expect(accept.bottom, lessThanOrEqualTo(body.bottom));
    expect(
      accept.bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(SnackBar).first).top),
    );
    // Content above it, enough for a couple of lines.
    expect(accept.top - body.top, greaterThanOrEqualTo(64));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the iOS button says it is a button, enabled or not', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final enabled in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light, platform: TargetPlatform.iOS),
          home: Scaffold(
            body: AppButton.filled(
              label: 'Go',
              onPressed: enabled ? () {} : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoButton), findsOneWidget);
      final flags = tester.getSemantics(find.text('Go')).flagsCollection;
      expect(flags.isButton, isTrue);
      expect(flags.isEnabled.toBoolOrNull(), enabled);
    }
    handle.dispose();
  });

  testWidgets('a button beside text is a control of its own to a screen '
      'reader', (tester) async {
    final handle = tester.ensureSemantics();
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      for (final button in [
        AppButton.filled(label: 'Go', onPressed: () {}),
        AppButton.secondary(label: 'Go', onPressed: () {}),
        AppButton.text(label: 'Go', onPressed: () {}),
        const AppButton.secondary(label: 'Go', onPressed: null),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light, platform: platform),
            // One boundary around both, as in the attention banner.
            home: Scaffold(
              body: Semantics(
                container: true,
                child: Column(children: [const Text('Words'), button]),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final reason = '$platform ${button.kind} ${button.onPressed != null}';
        final go = tester.getSemantics(find.text('Go'));
        expect(go.label, 'Go', reason: reason);
        expect(go.flagsCollection.isButton, isTrue, reason: reason);
        final words = tester.getSemantics(find.text('Words'));
        expect(words.label, 'Words', reason: reason);
        expect(words.flagsCollection.isButton, isFalse, reason: reason);
      }
    }
    handle.dispose();
  });

  testWidgets('a grid block gives a long title its second line before the '
      'subject', (tester) async {
    const long = 'Read the whole of chapter five';
    final h = layoutHarness();
    await tester.runAsync(() async {
      final subject = await h.subjects.create(
        const SubjectInput(name: 'Biology', colorIndex: 0),
      );
      final a = await h.addTask(long, subjectId: subject.id);
      final b = await h.addTask('Lab', subjectId: subject.id);
      await h.addSession(a.id, '2026-10-13', 10, 0);
      await h.addSession(b.id, '2026-10-14', 10, 0);
    });
    await pumpPlan(tester, h, width: 1024);
    Finder block(String title) => find
        .ancestor(of: find.text(title).first, matching: find.byType(Material))
        .first;
    expect(tester.widget<Text>(find.text(long).first).maxLines, 2);
    expect(
      find.descendant(of: block(long), matching: find.text('Biology')),
      findsNothing,
    );
    // A title of one line leaves the room to the subject.
    expect(
      find.descendant(of: block('Lab'), matching: find.text('Biology')),
      findsOneWidget,
    );
  }, variant: bothPlatforms);

  testWidgets('onboarding: Back says the step before, Skip leaves the steps', (
    tester,
  ) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await pumpOnboarding(tester, h);
    void expectStep(int n) =>
        expect(find.text('Step $n of 4').hitTestable(), findsOneWidget);
    await getStarted(tester);
    await tapText(tester, OnboardingCopy.continueLabel);
    expectStep(3);
    await tapBackButton(tester);
    expectStep(2);
    await tapBackButton(tester);
    expectStep(1);
    await tapText(tester, OnboardingCopy.skip);
    expect(find.textContaining(RegExp(r'Step \d of 4')), findsNothing);
  }, variant: bothPlatforms);
}
