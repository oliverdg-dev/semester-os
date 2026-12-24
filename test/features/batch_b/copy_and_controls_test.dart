import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/attention_banner.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/planner/presentation/plan_copy.dart';
import 'package:semester_os/features/sessions/presentation/session_copy.dart';

import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';
import 'support.dart';

/// Text on the margin (finding 10), the banner's announcement (12), the step
/// of onboarding (13), the iOS segmented control and two reworded lines.
void main() {
  for (final width in widths) {
    for (final scale in scales) {
      testWidgets('"Add study time" starts on the text margin and keeps its '
          'target, $width at $scale', (tester) async {
        useScale(tester, scale);
        final h = layoutHarness();
        await seedWeek(tester, h);
        await pumpPlan(tester, h, width: width, height: 1800);
        final button = appButton(AppButtonKind.text, PlanCopy.addStudyTime);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.text(PlanCopy.addStudyTime)).left,
          tester.getRect(find.text(PlanCopy.trayHeader)).left,
        );
        final size = tester.getSize(
          find.descendant(
            of: button,
            matching: find.byWidgetPredicate(
              (w) => w is TextButton || w is CupertinoButton,
            ),
          ),
        );
        final target = isIos ? 44.0 : 48.0;
        expect(size.height, greaterThanOrEqualTo(target));
        expect(size.width, greaterThanOrEqualTo(target));
      }, variant: bothPlatforms);
    }
  }

  group('the attention banner is announced once', () {
    Widget app(TargetPlatform platform, String title, int rebuild) =>
        ProviderScope(
          child: MaterialApp(
            theme: buildTheme(Brightness.light, platform: platform),
            home: Scaffold(
              body: Column(
                children: [
                  Text('$rebuild'),
                  AttentionBanner(title: title, message: 'Message'),
                ],
              ),
            ),
          ),
        );

    testWidgets('on appearing, not on rebuilds, and again for a new one', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final platform = isIos ? TargetPlatform.iOS : TargetPlatform.android;
      tester.takeAnnouncements();
      await tester.pumpWidget(app(platform, 'First', 0));
      await tester.pumpWidget(app(platform, 'First', 1));
      await tester.pumpWidget(app(platform, 'First', 2));
      final said = [for (final a in tester.takeAnnouncements()) a.message];
      expect(said, isIos ? ['First'] : isEmpty);
      // Android: a live region, which speaks when its words change only.
      expect(
        tester.getSemantics(find.text('First')).flagsCollection.isLiveRegion,
        !isIos,
      );
      await tester.pumpWidget(app(platform, 'Second', 3));
      expect([
        for (final a in tester.takeAnnouncements()) a.message,
      ], isIos ? ['Second'] : isEmpty);
      handle.dispose();
    }, variant: bothPlatforms);
  });

  for (final width in widths) {
    for (final scale in scales) {
      testWidgets('onboarding says its step, $width at $scale', (tester) async {
        useScale(tester, scale);
        final handle = tester.ensureSemantics();
        final h = PlanHarness(now: '2026-10-12 01:00');
        await pumpOnboarding(tester, h, width: width, height: tall);
        Future<void> expectStep(int n) async {
          final words = 'Step $n of 4';
          await tester.ensureVisible(find.text(words));
          await tester.pumpAndSettle();
          expect(find.text(words).hitTestable(), findsOneWidget);
          expect(find.bySemanticsLabel(RegExp(words)), findsWidgets);
        }

        await expectStep(1);
        await tapText(tester, OnboardingCopy.getStarted);
        await expectStep(2);
        await tapText(tester, OnboardingCopy.continueLabel);
        await expectStep(3);
        await tapText(tester, OnboardingCopy.continueLabel);
        await expectStep(4);
        expect(tester.takeException(), isNull);
        handle.dispose();
      }, variant: bothPlatforms);
    }
  }

  testWidgets('custom study times are still step 2', (tester) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    await pumpOnboarding(tester, h);
    await tapText(tester, OnboardingCopy.getStarted);
    await tapText(tester, OnboardingCopy.custom);
    expect(find.text('Step 2 of 4').hitTestable(), findsOneWidget);
  }, variant: bothPlatforms);

  test('the daily limit line promises only what the planner does', () {
    expect(
      OnboardingCopy.limitsBody,
      'SemesterOS fits new sessions within this. Sessions you start, pin or '
      'move can take a day over it.',
    );
  });

  test('the parked-session review lines, word for word', () {
    expect(
      PlanCopy.parkedOverlaps,
      'Set aside, and it overlaps another session',
    );
    expect(
      PlanCopy.parkedHolds('Essay'),
      'Essay was set aside and still holds this time',
    );
    expect(
      SessionCopy.overlapsParked('Essay', 'Tue 13 Oct'),
      'Essay was set aside and still holds Tue 13 Oct.',
    );
  });

  test('a day\'s figure says neither "planned" nor "studied"', () {
    expect(PlanCopy.load(100, 240), '1 h 40 m of study');
    expect(PlanCopy.load(270, 240), '4 h 30 m of study, over your 4 h limit');
    expect(
      PlanCopy.dayChipLabel(
        date: CivilDate.parse('2026-10-13'),
        isToday: false,
        sessions: 1,
        plannedMinutes: 60,
        dailyLimitMinutes: 240,
      ),
      'Tue 13 Oct, 1 session, 1 hour of study',
    );
  });

  for (final dark in [false, true]) {
    testWidgets('the selected segment is lighter than its track, '
        '${dark ? 'dark' : 'light'}', (tester) async {
      if (dark) useDark(tester);
      await pumpApp(tester, database: await testDatabase(tester));
      await goToTab(tester, 'Tasks');
      final control = tester.widget<CupertinoSlidingSegmentedControl<Object>>(
        find.byWidgetPredicate((w) => w is CupertinoSlidingSegmentedControl),
      );
      double light(Color c) => c.computeLuminance();
      double ratio(Color a, Color b) {
        final (hi, lo) = light(a) > light(b) ? (a, b) : (b, a);
        return (light(hi) + 0.05) / (light(lo) + 0.05);
      }

      final thumb = control.thumbColor;
      final track = control.backgroundColor;
      expect(light(thumb), greaterThan(light(track)));
      if (dark) expect(ratio(thumb, track), greaterThanOrEqualTo(2));
      final ink = Theme.of(tester.element(find.text('Subjects')))
          .colorScheme
          .onSurface;
      expect(ratio(thumb, ink), greaterThanOrEqualTo(4.5));
      expect(ratio(track, ink), greaterThanOrEqualTo(4.5));
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }
}
