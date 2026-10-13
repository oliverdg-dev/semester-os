import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/features/settings/presentation/planning_defaults_screen.dart';
import 'package:semester_os/features/settings/presentation/settings_screen.dart';
import 'package:semester_os/features/subjects/presentation/subject_form_screen.dart';
import 'package:semester_os/features/tasks/presentation/task_form_screen.dart';

import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// Pushed pages must carry the platform's transition and back gesture. go_router
/// builds a page with no transition when it does not recognise the app's
/// `MaterialApp`, which silently removed the iOS edge-swipe back and every
/// animation; the router builds Material pages itself (lib/app/router.dart).
PageRoute<void> routeOf(WidgetTester tester, Type screen) =>
    ModalRoute.of(tester.element(find.byType(screen))) as PageRoute<void>;

Future<void> openSettings(WidgetTester tester) async {
  if (isIos) {
    await tester.tap(find.bySemanticsLabel('Settings').first);
  } else {
    await tester.tap(find.byTooltip('Settings'));
  }
  await tester.pumpAndSettle();
}

void main() {
  group('every pushed page has a transition and a back gesture', () {
    for (final (name, open, screen)
        in <(String, Future<void> Function(WidgetTester), Type)>[
          ('Settings', openSettings, SettingsScreen),
          ('Planning defaults', openPlanningDefaults, PlanningDefaultsScreen),
          (
            'New task form',
            (tester) async {
              await goToTab(tester, 'Tasks');
              await openNewTaskForm(tester);
            },
            TaskFormScreen,
          ),
          (
            'New subject form',
            (tester) async {
              await goToTab(tester, 'Tasks');
              await tapSegment(tester, 'Subjects');
              await tapAdd(tester, 'Add subject');
            },
            SubjectFormScreen,
          ),
        ]) {
      testWidgets('$name uses a Material page route', (tester) async {
        await pumpApp(tester);
        await open(tester);
        final route = routeOf(tester, screen);
        expect(
          route.transitionDuration,
          greaterThan(Duration.zero),
          reason: '$name must animate in',
        );
        expect(route.popGestureEnabled, isTrue);
        expect(
          route.runtimeType.toString(),
          isNot(contains('CustomTransition')),
          reason: 'a page without a transition has no iOS edge swipe',
        );
      }, variant: bothPlatforms);
    }
  });

  testWidgets('iOS: the edge swipe goes back from Settings and shows the page '
      'underneath moving', (tester) async {
    await pumpApp(tester);
    await openSettings(tester);
    expect(find.text('About & diagnostics'), findsOneWidget);
    final restingX = tester.getTopLeft(find.text('About & diagnostics')).dx;
    final gesture = await tester.startGesture(const Offset(4, 300));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(15, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      tester.getTopLeft(find.text('About & diagnostics')).dx,
      greaterThan(restingX + 80),
      reason: 'the page follows the finger',
    );
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('About & diagnostics'), findsNothing);
    expect(find.text('Add your first deadline'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS: the navigation bar has the back chevron on a pushed page', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSettings(tester);
    expect(find.byType(CupertinoNavigationBarBackButton), findsOneWidget);
    await tapBackButton(tester);
    expect(find.text('About & diagnostics'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android: back returns from Settings', (tester) async {
    await pumpApp(tester);
    await openSettings(tester);
    await systemBack(tester);
    expect(find.text('About & diagnostics'), findsNothing);
    expect(find.text('Add your first deadline'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
