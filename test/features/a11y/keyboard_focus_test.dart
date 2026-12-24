import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/subjects/presentation/widgets/subject_color_picker.dart';

import '../../support/a11y_ui.dart';
import '../../support/load_fonts.dart';
import '../../support/onboarding_ui.dart';
import '../../support/plan_harness.dart';
import '../../support/plan_layout_ui.dart';
import '../../support/plan_ui.dart';
import '../../support/ui_helpers.dart';

/// Real Tab and Shift+Tab presses over every main screen: each stop is inside
/// the window and looks different with the focus than without it. Enter and
/// Space work the app's own controls.
Future<void> _settings(WidgetTester tester) async {
  await tester.tap(
    isIos
        ? find.bySemanticsLabel('Settings').first
        : find.byTooltip('Settings'),
  );
  await tester.pumpAndSettle();
}

final _screens = <String, Future<void> Function(WidgetTester)>{
  'Today': (t) async {},
  'Plan': (t) => goToTab(t, 'Plan'),
  'Tasks': (t) => goToTab(t, 'Tasks'),
  'Insights': (t) => goToTab(t, 'Insights'),
  'Settings': _settings,
  'Planning defaults': (t) async {
    await _settings(t);
    await t.tap(find.text('Planning defaults'));
    await t.pumpAndSettle();
  },
  'Study times': (t) async {
    await _settings(t);
    await t.tap(find.text('Study times'));
    await t.pumpAndSettle();
  },
  'session detail': (t) async {
    await goToTab(t, 'Plan');
    final row = find.text('Essay').first;
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
  },
  'quick add': (t) async {
    await goToTab(t, 'Tasks');
    await openQuickAdd(t);
  },
  'task form': (t) async {
    await goToTab(t, 'Tasks');
    await t.tap(find.text('Essay').first);
    await t.pumpAndSettle();
  },
  'proposal review': (t) async {
    await goToTab(t, 'Plan');
    final action = find.widgetWithText(
      AppButton,
      'Update plan',
      skipOffstage: false,
    );
    await t.ensureVisible(action);
    await t.pumpAndSettle();
    await t.drag(action, const Offset(0, 80), warnIfMissed: false);
    await t.pumpAndSettle();
    await t.tap(action);
    await t.pumpAndSettle();
    expect(find.text('Review plan'), findsOneWidget);
  },
  'weekly review': (t) async {
    await goToTab(t, 'Plan');
    await _tapText(t, 'Weekly review');
    expect(find.text('Plan this week'), findsOneWidget);
  },
  'Subjects list': (t) async {
    await goToTab(t, 'Tasks');
    await _tapText(t, 'Subjects');
    expect(find.text('Biology'), findsOneWidget);
  },
  'subject form': (t) async {
    await goToTab(t, 'Tasks');
    await _tapText(t, 'Subjects');
    await _tapText(t, 'Biology');
    expect(find.byType(SubjectColorPicker), findsOneWidget);
  },
  'study time form': (t) async {
    await _settings(t);
    await _tapText(t, 'Study times');
    final add = find.bySemanticsLabel('Add study time, Monday');
    await t.ensureVisible(add);
    await t.pumpAndSettle();
    await t.tap(add);
    await t.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
  },
  'busy time form': (t) async {
    await _settings(t);
    await _tapText(t, 'Study times');
    await _tapText(t, 'Add busy time');
    expect(find.text('Save'), findsOneWidget);
  },
  'About': (t) async {
    await _settings(t);
    await _tapText(t, 'About & diagnostics');
  },
  'timer': (t) async => _timer(t),
  'session sheet': (t) async {
    await _timer(t);
    await _tapText(t, 'Complete');
    expect(find.text('How long did you study?'), findsOneWidget);
  },
  'skip sheet': (t) async {
    await _timer(t);
    await _tapText(t, 'Skip');
    expect(find.text('Studied some'), findsOneWidget);
  },
  'confirm dialog': (t) async {
    await goToTab(t, 'Tasks');
    await rowAction(t, name: 'Reading', action: 'Delete');
    expect(find.text('Delete Reading?'), findsOneWidget);
  },
};

Future<void> _tapText(WidgetTester tester, String label) async {
  if (find.text(label).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(label),
      150,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(find.text(label).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).first);
  await tester.pumpAndSettle();
}

Future<void> _timer(WidgetTester tester) async {
  final context = tester.element(find.byType(Scaffold).first);
  GoRouter.of(context).goNamed(Routes.timer(Routes.branches.first));
  await tester.pumpAndSettle();
  expect(find.text('Resume'), findsOneWidget);
}

Future<PlanHarness> _pump(
  WidgetTester tester, {
  required double width,
  required double height,
  bool dark = false,
}) async {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  final h = layoutHarness();
  final ids = await seedWeek(tester, h);
  await tester.runAsync(() async {
    final biology = await h.subjects.create(
      const SubjectInput(name: 'Biology', colorIndex: 0),
    );
    // Paused, so the timer and its bar are there and nothing ticks.
    await h.addSession(
      ids.essay,
      '2026-10-12',
      8,
      0,
      status: SessionStatus.paused,
      startedAt: h.instant('2026-10-12', 8),
      actualMinutes: 10,
    );
    expect(biology.id, isNotEmpty);
  });
  await pumpPlan(tester, h, width: width, height: height, openPlanTab: false);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  return h;
}

void main() {
  setUpAll(loadAppFonts);

  for (final (width, height, dark) in [
    (390.0, 844.0, false),
    (320.0, 640.0, true),
    (1024.0, 900.0, false),
    (852.0, 393.0, true),
  ]) {
    group('$width x $height ${dark ? 'dark' : 'light'}', () {
      for (final MapEntry(:key, :value) in _screens.entries) {
        testWidgets('$key: every stop is on screen and shows focus', (
          tester,
        ) async {
          await _pump(tester, width: width, height: height, dark: dark);
          await value(tester);
          final problems = <String>[];
          for (final back in [false, true]) {
            final (stops, found) = await keyboardWalk(tester, back: back);
            expect(stops, greaterThan(1), reason: 'back $back');
            problems.addAll(found);
          }
          expect(problems.toSet().toList(), isEmpty);
        }, variant: bothPlatforms);
      }
    });
  }

  for (final (width, height, dark) in [
    (390.0, 844.0, false),
    (320.0, 640.0, true),
    (1024.0, 900.0, false),
    (852.0, 393.0, true),
  ]) {
    testWidgets('onboarding at $width x $height: every step shows focus', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final h = PlanHarness();
      await pumpOnboarding(tester, h, width: width, height: height);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      final problems = <String>[];
      Future<void> walk(String step) async {
        for (final back in [false, true]) {
          final (stops, found) = await keyboardWalk(tester, back: back);
          expect(stops, greaterThan(0), reason: '$step, back $back');
          problems.addAll([for (final p in found) '$step: $p']);
        }
      }

      await walk('welcome');
      await getStarted(tester);
      await walk('study times');
      await tapText(tester, OnboardingCopy.continueLabel);
      await walk('rhythm');
      await tapText(tester, OnboardingCopy.continueLabel);
      await walk('limits');
      expect(problems.toSet().toList(), isEmpty);
    }, variant: bothPlatforms);
  }

  for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
    testWidgets('${key.keyLabel.trim()} works a tab and a settings row', (
      tester,
    ) async {
      await _pump(tester, width: 390, height: 844);
      // To the "Tasks" destination by Tab, then the key.
      Future<void> reach(bool Function(BuildContext) wanted) async {
        for (var i = 0; i < 80; i++) {
          await tab(tester);
          final at = FocusManager.instance.primaryFocus?.context;
          if (at != null && wanted(at)) return;
        }
        fail('not reached by Tab');
      }

      bool holds(BuildContext context, String words) {
        var found = false;
        void visit(Element e) {
          final w = e.widget;
          if (w is Text && w.data == words) found = true;
          e.visitChildren(visit);
        }

        (context as Element).visitChildren(visit);
        return found;
      }

      await _settings(tester);
      await reach((c) => holds(c, 'Planning defaults'));
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(find.text('Estimates by type (minutes)'), findsOneWidget);
      await systemBack(tester);
      await systemBack(tester);

      if (isIos) {
        // Flutter's tab bar takes no focus: the icons do.
        for (var i = 0; i < 80; i++) {
          await tab(tester);
          final node = FocusManager.instance.primaryFocus!;
          if (node.rect.top > 780 && node.rect.center.dx > 195) break;
        }
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(find.text('Select a task'), findsNothing);
        expect(find.text('Due Fri 16 Oct, end of day'), findsWidgets);
      }
    }, variant: bothPlatforms);
  }
}
