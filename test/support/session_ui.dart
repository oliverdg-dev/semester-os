import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/mini_session_bar.dart';

import 'plan_harness.dart';
import 'today_ui.dart';

/// The mini session bar.
final miniBar = find.byType(MiniSessionBar);

/// [finder] inside the mini session bar.
Finder inBar(Finder finder) => find.descendant(of: miniBar, matching: finder);

/// A label inside the bar.
Finder barText(String label) => inBar(find.text(label));

/// Whether the bar shows anything (it builds to nothing without a session).
bool barShown(WidgetTester tester) =>
    inBar(find.byType(Text)).evaluate().isNotEmpty;

/// The bottom navigation of the current layout: the tab bar, the bar, the
/// rail or the drawer.
Finder get navigation => find.byWidgetPredicate(
  (w) =>
      w is NavigationBar ||
      w is CupertinoTabBar ||
      w is NavigationRail ||
      w is NavigationDrawer,
);

/// A paused session of [task] that had run [seconds] seconds, started 30
/// minutes before the harness clock.
Future<String> pausedSession(
  WidgetTester tester,
  PlanHarness h,
  String task, {
  int seconds = 754,
  int minutes = 60,
}) async {
  final started = h.now.subtract(const Duration(minutes: 30));
  final s = await seed(
    tester,
    () => h.sessions.create(
      NewStudySession(
        taskId: task,
        plannedStart: started,
        plannedEnd: started.add(Duration(minutes: minutes)),
        status: SessionStatus.paused,
        startedAt: started,
        accumulatedSeconds: seconds,
      ),
    ),
  );
  return s.id;
}

/// A session studied in part, then switched away from ("Pause and switch"):
/// planned, pinned, studied time kept, ended [endedMinutesAgo] minutes ago.
Future<String> parkedSession(
  WidgetTester tester,
  PlanHarness h,
  String task, {
  int endedMinutesAgo = 10,
  int minutes = 30,
  int seconds = 600,
}) async {
  final end = h.now.subtract(Duration(minutes: endedMinutesAgo));
  final s = await seed(
    tester,
    () => h.sessions.create(
      NewStudySession(
        taskId: task,
        plannedStart: end.subtract(Duration(minutes: minutes)),
        plannedEnd: end,
        isPinned: true,
        startedAt: end.subtract(Duration(minutes: minutes)),
        accumulatedSeconds: seconds,
      ),
    ),
  );
  return s.id;
}

/// Opens the timer from the mini session bar.
Future<void> openTimerFromBar(WidgetTester tester) async {
  await tester.tap(inBar(find.byType(InkWell)).first);
  await settleUi(tester);
}

/// Moves the harness clock [by] one second at a time, pumping a second of fake
/// time between steps, so timers that wait for an instant (a parked session's
/// end, the long-running line) fire as they would in the app.
Future<void> runClock(WidgetTester tester, PlanHarness h, Duration by) async {
  for (var i = 0; i < by.inSeconds; i++) {
    h.advance(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }
}

/// Pushes the named route on the app's router, as a tap on a link would.
Future<void> pushRoute(
  WidgetTester tester,
  String name, {
  Map<String, String> params = const {},
}) async {
  unawaited(
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .pushNamed<void>(name, pathParameters: params),
  );
  await settleUi(tester);
}
