import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/widgets/attention_banner.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';

import '../../support/plan_harness.dart';
import '../../support/plan_ui.dart';
import '../../support/scripted_dates.dart';
import '../../support/study_times_ui.dart';
import '../../support/ui_helpers.dart';

/// Changing study times or busy times raises "Your plan needs attention" once
/// when a plan exists (UX_FLOWS §6), and never when there is no plan or when
/// nothing actually changed.
PlanHarness newHarness() => PlanHarness(now: '2026-10-12 01:00');

/// Seeds the two-task student (study times 16:00-20:00 every day) with or
/// without a session still ahead (a plan).
Future<void> seed(
  WidgetTester tester,
  PlanHarness h, {
  required bool withPlan,
}) async {
  final ids = await seedStudent(tester, h);
  if (withPlan) {
    await tester.runAsync(() => h.addSession(ids.essay, '2026-10-13', 16, 0));
  }
}

/// The attention states the app emitted after this point.
List<PlanAttention> watchStates(WidgetTester tester) {
  final states = <PlanAttention>[];
  containerOf(tester)
      .listen(planAttentionProvider, (_, next) => states.add(next));
  return states;
}

/// Lets the notifier's own database read finish, then the screen catch up.
Future<void> settleAttention(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
}

List<AttentionKind> kinds(WidgetTester tester) => [
  for (final r in containerOf(tester).read(planAttentionProvider).reasons)
    r.kind,
];

Future<void> addMondayEvening(WidgetTester tester) async {
  await tapVisible(tester, addChip('Monday'));
  await tapRow(tester, 'Start, 18:00');
  await tapRow(tester, 'End, 21:00');
  await tapSave(tester);
}

void main() {
  testWidgets('with a plan: a new study time raises it exactly once, on '
      'Today and Plan', (tester) async {
    final h = newHarness();
    await seed(tester, h, withPlan: true);
    await openEditor(tester, h, minutes: [at(20), at(21)]);
    final states = watchStates(tester);

    await addMondayEvening(tester);
    await settleAttention(tester);

    expect(states, hasLength(1), reason: 'one new state, not one per row');
    expect(kinds(tester), [AttentionKind.availabilityChanged]);
    await goToTab(tester, 'Today');
    expect(find.byType(AttentionBanner), findsOneWidget);
    expect(find.text(PlanCopy.attentionTitle), findsOneWidget);
    await goToTab(tester, 'Plan');
    expect(find.byType(AttentionBanner), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('a second change keeps one banner and one reason', (
    tester,
  ) async {
    final h = newHarness();
    await seed(tester, h, withPlan: true);
    await openEditor(tester, h, minutes: [at(20), at(21), at(21), at(22)]);
    final states = watchStates(tester);
    await addMondayEvening(tester);
    await settleAttention(tester);
    await letSnackBarExpire(tester);

    await addChipTapEdit(tester);
    await settleAttention(tester);

    expect(kinds(tester), [AttentionKind.availabilityChanged]);
    expect(states, hasLength(1), reason: 'the same reason is not raised again');
    await goToTab(tester, 'Today');
    expect(find.byType(AttentionBanner), findsOneWidget);
  }, variant: bothPlatforms);

  testWidgets('without a plan nothing is raised', (tester) async {
    final h = newHarness();
    await seed(tester, h, withPlan: false);
    await openEditor(tester, h, minutes: [at(20), at(21)]);
    final states = watchStates(tester);

    await addMondayEvening(tester);
    await settleAttention(tester);

    expect(find.text('Study time added'), findsOneWidget);
    expect(states, isEmpty);
    expect(kinds(tester), isEmpty);
    await goToTab(tester, 'Today');
    expect(find.byType(AttentionBanner), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('when nothing changed (Save without an edit, a copy that '
      'matches, Cancel) it is not raised', (tester) async {
    final h = newHarness();
    await seed(tester, h, withPlan: true);
    await openEditor(tester, h);
    final states = watchStates(tester);

    // Save an unchanged time.
    await tapVisible(tester, studyChip('Monday', '16:00', '20:00'));
    await tapSave(tester);
    await settleAttention(tester);
    await letSnackBarExpire(tester);
    // Copy Monday onto weekdays that already match it.
    await tapVisible(tester, find.text('Copy to weekdays'));
    await tester.tap(find.text('Monday').last);
    await tester.pumpAndSettle();
    await settleAttention(tester);
    expect(find.text('Weekdays already match Monday.'), findsOneWidget);
    // Open and leave.
    await tapVisible(tester, addChip('Monday'));
    await tester.pageBack();
    await settleAttention(tester);

    expect(states, isEmpty);
    expect(kinds(tester), isEmpty);
  }, variant: bothPlatforms);

  testWidgets('Copy to weekdays raises it once, however many rows it writes', (
    tester,
  ) async {
    final h = newHarness();
    await seed(tester, h, withPlan: true);
    await tester.runAsync(() async {
      for (final w in await h.availability.windows()) {
        if (w.dayOfWeek != DateTime.monday) {
          await h.availability.deleteWindow(w.id);
        }
      }
    });
    await openEditor(tester, h);
    final states = watchStates(tester);

    await tapVisible(tester, find.text('Copy to weekdays'));
    await tester.tap(find.text('Monday').last);
    await tester.pumpAndSettle();
    await settleAttention(tester);

    expect(find.text('Copied Monday to weekdays'), findsOneWidget);
    expect(states, hasLength(1));
    expect(kinds(tester), [AttentionKind.availabilityChanged]);
  }, variant: bothPlatforms);

  testWidgets('a busy time with a plan raises busyTimeChanged once', (
    tester,
  ) async {
    final h = newHarness();
    await seed(tester, h, withPlan: true);
    await openEditor(tester, h);
    final states = watchStates(tester);

    await tapVisible(tester, find.text('Add busy time'));
    await tapSave(tester);
    await settleAttention(tester);

    expect(states, hasLength(1));
    expect(kinds(tester), [AttentionKind.busyTimeChanged]);
  }, variant: bothPlatforms);

  testWidgets('a busy time without a plan raises nothing', (tester) async {
    final h = newHarness();
    await seed(tester, h, withPlan: false);
    await openEditor(tester, h);
    final states = watchStates(tester);
    await tapVisible(tester, find.text('Add busy time'));
    await tapSave(tester);
    await settleAttention(tester);
    expect(states, isEmpty);
  }, variant: bothPlatforms);

  testWidgets('a plan whose sessions are all over raises nothing', (
    tester,
  ) async {
    final h = newHarness();
    final ids = await seedStudent(tester, h);
    await tester.runAsync(
      () => h.addSession(ids.essay, '2026-10-11', 16, 0), // yesterday
    );
    await openEditor(tester, h, minutes: [at(20), at(21)]);
    final states = watchStates(tester);
    await addMondayEvening(tester);
    await settleAttention(tester);
    expect(states, isEmpty);
  }, variant: bothPlatforms);
}

/// Opens the new Monday evening chip and shortens it.
Future<void> addChipTapEdit(WidgetTester tester) async {
  await tapVisible(tester, studyChip('Monday', '20:00', '21:00'));
  await tapRow(tester, 'Start, 20:00');
  await tapRow(tester, 'End, 21:00');
  await tapSave(tester);
}
