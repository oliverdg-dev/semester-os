import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/app/theme/tokens.dart';
import 'package:semester_os/core/time/civil_format.dart';
import 'package:semester_os/core/widgets/adaptive_segmented.dart';
import 'package:semester_os/features/onboarding/domain/onboarding.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/tasks/presentation/task_form_copy.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskPriority;

import '../../support/load_fonts.dart';
import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/pump_app.dart';
import '../../support/ui_helpers.dart';

/// No label of a segmented control is cut or broken inside a word at any text
/// size, the track, segments and thumb are one height, and a tap on a label
/// chooses it.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  List<String> minutes(List<int> values) => [
    for (final m in values) formatMinutes(m),
  ];

  // Every use of the control. A stored value adds a segment of its own.
  final uses = <String, List<String>>{
    'session length': minutes(OnboardingChoices.sessionMinutes),
    'session length, one stored': minutes([
      ...OnboardingChoices.sessionMinutes,
      210,
    ]),
    'break': minutes(OnboardingChoices.breakMinutes),
    'daily limit': minutes(OnboardingChoices.dailyLimitMinutes),
    'daily limit, one stored': minutes([
      ...OnboardingChoices.dailyLimitMinutes,
      210,
    ]),
    'theme': [
      for (final t in OnboardingChoices.themes) OnboardingCopy.theme(t),
    ],
    'priority': [
      for (final p in TaskPriority.values) TaskFormCopy.priorityName(p),
    ],
    'list': ['Tasks', 'Subjects'],
  };

  Future<void> show(
    WidgetTester tester,
    List<String> labels,
    double width,
    double scale,
    ValueNotifier<int> selected,
  ) async {
    setWindowSize(tester, 400, 900);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light, platform: defaultTargetPlatform),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: ValueListenableBuilder(
                valueListenable: selected,
                builder: (context, value, _) => AdaptiveSegmentedControl<int>(
                  selected: value,
                  onChanged: (v) => selected.value = v,
                  segments: [
                    for (var i = 0; i < labels.length; i++) (i, labels[i]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  RenderParagraph paragraphOf(WidgetTester tester, String label) =>
      tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(label), matching: find.byType(RichText)),
      );

  Rect drawn(RenderBox box) => MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );

  /// The boxes a segment's height can be read from.
  Finder segments() => isIos
      ? find.byWidgetPredicate(
          (w) =>
              w is ConstrainedBox &&
              w.constraints ==
                  const BoxConstraints(minHeight: Space.iosMinTarget),
        )
      : find.byType(TextButton);

  for (final MapEntry(key: use, value: labels) in uses.entries) {
    for (final width in [256.0, 320.0, 360.0, 390.0]) {
      testWidgets('$use in $width', (tester) async {
        for (final scale in [1.0, 1.3, 2.0, 3.0, 3.2]) {
          final reason = '$use in $width at $scale';
          final selected = ValueNotifier<int>(labels.length - 1);
          await tester.pumpWidget(const SizedBox());
          await show(tester, labels, width, scale, selected);
          final control = tester.getRect(
            find.byType(AdaptiveSegmentedControl<int>),
          );
          for (final label in labels) {
            final paragraph = paragraphOf(tester, label);
            expect(
              paragraph.size.width + 0.5,
              greaterThanOrEqualTo(
                paragraph.getMinIntrinsicWidth(double.infinity),
              ),
              reason: '$reason: "$label" breaks inside a word',
            );
            expect(
              paragraph.size.height + 0.5,
              greaterThanOrEqualTo(
                paragraph.getMaxIntrinsicHeight(paragraph.size.width),
              ),
              reason: '$reason: "$label" is cut off',
            );
            final rect = drawn(paragraph);
            expect(
              rect.left >= control.left - 0.5 &&
                  rect.right <= control.right + 0.5 &&
                  rect.top >= control.top - 0.5 &&
                  rect.bottom <= control.bottom + 0.5,
              isTrue,
              reason: '$reason: "$label" at $rect outside $control',
            );
          }
          // The track, with no strip of it showing under the segments and the
          // thumb, which takes a segment's size.
          expect(segments(), findsNWidgets(labels.length), reason: reason);
          final track = isIos
              ? tester
                        .getSize(
                          find.byType(CupertinoSlidingSegmentedControl<int>),
                        )
                        .height -
                    4
              : tester.getSize(find.byType(SegmentedButton<int>)).height;
          for (var i = 0; i < labels.length; i++) {
            expect(
              tester.getSize(segments().at(i)).height,
              closeTo(track, 0.5),
              reason: '$reason: segment $i',
            );
          }
          for (var i = 0; i < labels.length; i++) {
            await tester.tapAt(drawn(paragraphOf(tester, labels[i])).center);
            await tester.pumpAndSettle();
            expect(selected.value, i, reason: '$reason: tap "${labels[i]}"');
          }
          expect(tester.takeException(), isNull, reason: reason);
        }
      }, variant: bothPlatforms);
    }
  }

  // The same control, not remounted, on a narrower window or with one segment
  // more (a stored value outside the options adds one): it is as tall as a new
  // one would be.
  testWidgets('a rebuild at a new width and count measures again', (
    tester,
  ) async {
    final selected = ValueNotifier<int>(0);
    final two = ['1 h 30 m', '2 h'];
    final five = ['1 h 30 m', '2 h', '3 h', '4 h', '6 h'];
    double height() =>
        tester.getSize(find.byType(AdaptiveSegmentedControl<int>)).height;
    for (final (what, from, to) in [
      ('narrower', (two, 390.0), (two, 180.0)),
      ('wider', (two, 180.0), (two, 390.0)),
      ('more segments', (two, 320.0), (five, 320.0)),
      ('fewer segments', (five, 320.0), (two, 320.0)),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await show(tester, to.$1, to.$2, 1.3, selected);
      final fresh = height();
      await tester.pumpWidget(const SizedBox());
      await show(tester, from.$1, from.$2, 1.3, selected);
      // Otherwise the case could not fail.
      expect(height(), isNot(closeTo(fresh, 0.5)), reason: what);
      await show(tester, to.$1, to.$2, 1.3, selected);
      expect(height(), closeTo(fresh, 0.5), reason: what);
      expect(tester.takeException(), isNull, reason: what);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  // The reported case: iPad landscape's 360 dp list pane.
  testWidgets('"Subjects" is whole in the list pane at 3.1', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3.1;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, width: 1180, height: 820);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await goToTab(tester, 'Tasks');
    final paragraph = paragraphOf(tester, 'Subjects');
    expect(
      paragraph.size.width + 0.5,
      greaterThanOrEqualTo(paragraph.getMinIntrinsicWidth(double.infinity)),
    );
  }, variant: bothPlatforms);

  // On the real screens, inside their sections and scroll views (nothing
  // there may ask the control for an intrinsic size).
  for (final (width, scale) in [(390.0, 2.0), (320.0, 1.3)]) {
    for (final screen in ['planning defaults', 'onboarding']) {
      testWidgets('$screen: "1 h 30 m" is whole and chosen by a tap, '
          '$width at $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        if (screen == 'onboarding') {
          await pumpOnboarding(tester, PlanHarness(), width: width);
        } else {
          await pumpApp(tester, width: width, height: 844);
        }
        addTearDown(() => tester.pumpWidget(const SizedBox()));
        if (screen == 'onboarding') {
          await getStarted(tester);
          await tapText(tester, OnboardingCopy.continueLabel);
        } else {
          await openPlanningDefaults(tester);
        }
        await tester.ensureVisible(find.text('1 h 30 m'));
        await tester.pumpAndSettle();
        final paragraph = paragraphOf(tester, '1 h 30 m');
        expect(
          paragraph.size.height + 0.5,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicHeight(paragraph.size.width),
          ),
        );
        await tester.tapAt(drawn(paragraph).center);
        await tester.pumpAndSettle();
        final control = find.ancestor(
          of: find.text('1 h 30 m'),
          matching: find.byType(AdaptiveSegmentedControl<int>),
        );
        expect(
          tester.widget<AdaptiveSegmentedControl<int>>(control).selected,
          90,
        );
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }
  }
}
