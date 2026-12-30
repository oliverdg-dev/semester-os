import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/features/availability/presentation/busy_time_form_screen.dart';
import 'package:semester_os/features/availability/presentation/study_time_form_screen.dart';
import 'package:semester_os/features/availability/presentation/study_times_copy.dart';
import 'package:semester_os/features/settings/presentation/planning_defaults_screen.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../support/plan_harness.dart';
import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// Every pushed page is really on screen, from every tab: a nested route that
/// lands in the wrong navigator changes the location and is built underneath
/// its parent, where nobody sees it.
void main() {
  const tabs = ['Today', 'Plan', 'Tasks', 'Insights'];

  Future<({String task, String subject, String session})> open(
    WidgetTester tester, {
    required double width,
  }) async {
    final h = PlanHarness(now: '2026-10-12 01:00');
    final ids = (await tester.runAsync(() async {
      final subject = await h.subjects.create(
        const SubjectInput(name: 'Biology', colorIndex: 0),
      );
      final task = await h.addTask('Essay', subjectId: subject.id);
      final session = await h.addSession(task.id, '2026-10-13', 10, 0);
      return (task: task.id, subject: subject.id, session: session.id);
    }))!;
    await pumpApp(tester, width: width, database: h.db, clock: h.clock);
    // Unmounted before the database closes, or a failure hangs the run.
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return ids;
  }

  GoRouter routerOf(WidgetTester tester) =>
      GoRouter.of(tester.element(find.byType(Scaffold).first));

  /// The page of route [name] is the one that can be touched.
  void expectShown(String name) => expect(
    find
        .byElementPredicate(
          (e) =>
              e.widget is Scaffold && ModalRoute.of(e)?.settings.name == name,
        )
        .hitTestable(),
    findsWidgets,
    reason: '$name is on screen',
  );

  Future<void> tapSettings(WidgetTester tester) async {
    final button = isIos
        ? find.bySemanticsLabel('Settings')
        : find.byTooltip('Settings');
    await tester.tap(button.first);
    await tester.pumpAndSettle();
  }

  Future<void> tapShown(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final width in [390.0, 1280.0]) {
    testWidgets('Settings and every page on it, from every tab, at $width', (
      tester,
    ) async {
      await open(tester, width: width);
      for (var i = 0; i < tabs.length; i++) {
        final branch = Routes.branches[i];
        await goToTab(tester, tabs[i]);
        await tapSettings(tester);
        expectShown(Routes.settings(branch));

        await tapShown(tester, find.text(PlanningDefaultsCopy.title));
        expectShown(Routes.planningDefaults(branch));
        await tapBackButton(tester);
        expectShown(Routes.settings(branch));

        await tapShown(tester, find.text(StudyTimesCopy.title));
        expectShown(Routes.studyTimes(branch));
        await tapShown(
          tester,
          find.bySemanticsLabel(StudyTimesCopy.addLabel(1)),
        );
        expect(find.byType(StudyTimeFormScreen).hitTestable(), findsOne);
        await systemBack(tester);
        await tapShown(tester, find.text(StudyTimesCopy.addBusy));
        expect(find.byType(BusyTimeFormScreen).hitTestable(), findsOne);
        await systemBack(tester);
        expectShown(Routes.studyTimes(branch));
        await tapBackButton(tester);

        await tapShown(tester, find.text('About & diagnostics'));
        expectShown(Routes.about(branch));
        await tapBackButton(tester);
        expectShown(Routes.settings(branch));
        await tapBackButton(tester);
        expect(
          routerOf(tester).state.uri.path,
          '/$branch',
          reason: 'back on the tab',
        );
        expect(find.text(PlanningDefaultsCopy.title), findsNothing);
      }
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);

    // Walks the router's own tree, so a new nested route is covered as soon
    // as it is added.
    testWidgets('every route under every tab opens on screen at $width', (
      tester,
    ) async {
      final ids = await open(tester, width: width);
      final router = routerOf(tester);
      final shell = router.configuration.routes
          .whereType<StatefulShellRoute>()
          .single;
      final seen = <String>[];

      Future<void> walk(GoRoute route) async {
        for (final child in route.routes.cast<GoRoute>()) {
          final name = child.name!;
          // The review closes itself at once without a proposal.
          if (name == Routes.planReview) continue;
          final path = '${route.path}/${child.path}';
          final params = <String, String>{
            if (path.contains('session/:id'))
              'id': ids.session
            else if (path.contains('subject/:id'))
              'id': ids.subject
            else if (path.contains(':id'))
              'id': ids.task,
          };
          unawaited(router.pushNamed(name, pathParameters: params));
          await tester.pumpAndSettle();
          expectShown(name);
          seen.add(name);
          await walk(child);
          router.pop();
          await tester.pumpAndSettle();
        }
      }

      for (var i = 0; i < tabs.length; i++) {
        await goToTab(tester, tabs[i]);
        var root = shell.branches[i].routes.single;
        if (root is ShellRoute) root = root.routes.single;
        await walk(root as GoRoute);
      }
      for (final branch in Routes.branches) {
        expect(
          seen,
          containsAll([
            Routes.planningDefaults(branch),
            Routes.about(branch),
            Routes.sessionEdit(branch),
          ]),
        );
      }
      expect(tester.takeException(), isNull);
    }, variant: bothPlatforms);
  }

  testWidgets('a child of a page that covers the tab covers it too', (
    tester,
  ) async {
    await open(tester, width: 390);
    void check(List<RouteBase> routes, GlobalKey<NavigatorState>? over) {
      for (final route in routes) {
        final key = route is GoRoute ? route.parentNavigatorKey : null;
        if (over != null) {
          expect(key, over, reason: (route as GoRoute).name ?? route.path);
        }
        check(route.routes, over ?? key);
      }
    }

    check(routerOf(tester).configuration.routes, null);
  });

  group('over a task being edited in the pane', () {
    for (final width in [840.0, 1280.0]) {
      testWidgets('Settings and its pages lose nothing at $width', (
        tester,
      ) async {
        await open(tester, width: width);
        await goToTab(tester, 'Tasks');
        await tester.tap(find.text('Essay'));
        await tester.pumpAndSettle();
        await typeInto(tester, 0, 'Essay draft');
        await tapSettings(tester);
        for (final (title, name) in [
          (PlanningDefaultsCopy.title, Routes.planningDefaults('tasks')),
          ('About & diagnostics', Routes.about('tasks')),
        ]) {
          await tapShown(tester, find.text(title));
          expectShown(name);
          // The window crosses the pane breakpoint with the page open.
          for (final w in [839.0, 840.0, width]) {
            setWindowSize(tester, w, 900);
            await tester.pumpAndSettle();
            expectShown(name);
          }
          await tapBackButton(tester);
          expectShown(Routes.settings('tasks'));
        }
        await tapBackButton(tester);
        expect(find.text('Essay draft').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, variant: bothPlatforms);
    }
  });
}
