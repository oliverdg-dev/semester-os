import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/tasks/presentation/quick_add_sheet.dart';

import '../fixtures/seed_semester.dart';
import '../support/load_fonts.dart';
import '../support/onboarding_ui.dart' show pumpOnboarding;
import '../support/plan_harness.dart';
import '../support/plan_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// Every screen of the app on the sample semester, at large text: which words
/// are still drawn on two lines. A new one fails the test, and so does an
/// entry that no longer splits. In its own file: the real fonts would change
/// the contrast readings of other tests.
///
/// The window is as tall as a whole page, so lists build every row.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    await loadIosStandInFont();
  });

  const height = 8000.0;

  /// The words drawn on more than one line on the route on top, each with its
  /// width and the width it was given.
  Set<String> splits(WidgetTester tester, String screen, [Finder? within]) {
    final found = <String>{};
    final texts = within == null
        ? find.byType(RichText)
        : find.descendant(of: within, matching: find.byType(RichText));
    for (final element in texts.evaluate()) {
      // Under a sheet, the page behind it is not this screen.
      if (ModalRoute.of(element)?.isCurrent == false) continue;
      final paragraph = element.renderObject! as RenderParagraph;
      // No-break spaces are part of a word; spaces and line breaks are not,
      // and a line may end after a hyphen ("long-term").
      for (final word in RegExp(
        r'[^ \n-]+-?',
      ).allMatches(paragraph.text.toPlainText())) {
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: word.start, extentOffset: word.end),
        );
        if ({for (final box in boxes) box.top.round()}.length < 2) continue;
        final width = boxes.fold(0.0, (sum, box) => sum + box.right - box.left);
        found.add(
          '$screen: ${word[0]} ${width.round()} in '
          '${paragraph.constraints.maxWidth.round()}',
        );
      }
    }
    return found;
  }

  /// What is left, by platform, width and scale: `screen: word width in room`.
  /// Under "fits the row" the word is narrower than the screen's whole row and
  /// something beside it takes the room: the task and subject rows' buttons, a
  /// card or field's own padding, a preset's check, or a range that wraps at
  /// its dash. The others are wider than the row even alone.
  const left = <String, Set<String>>{
    'android 320.0 2.0': {
      // Fits the row.
      'setup study times: 10–16 96 in 232',
    },
    'iOS 320.0 2.0': {
      // Fits the row.
      'setup study times: 18–21 102 in 224',
    },
    'android 320.0 3.12': {
      // Fits the row.
      'review plan: Comparative 284 in 256',
      'review plan: households 260 in 256',
      'tasks: Comparative 284 in 192',
      'tasks: economic 218 in 192',
      'tasks: households 260 in 192',
      'tasks: chapters 196 in 192',
      'tasks: Psychology 221 in 176',
      'tasks: Research 209 in 192',
      'tasks: summary 210 in 192',
      'tasks: document 227 in 192',
      'tasks: Engineering 232 in 176',
      'tasks: Academic 194 in 176',
      'tasks: Completed 215 in 192',
      'quick add: Assignment 264 in 227',
      'new task: Assignment 264 in 227',
      'subjects: Academic 221 in 212',
      'subjects: Psychology 252 in 212',
      'subjects: Engineering 265 in 212',
      'weekly review: Comparative 284 in 262',
      'today: Comparative 284 in 262',
      'today, paused: Comparative 284 in 262',
      'setup study times: Weekends 233 in 232',
      // Wider than the whole row.
      'today: Problem 294 in 288',
      'insights: Assignments 289 in 288',
      'session detail: 18:00⁠–⁠19:00 298 in 288',
      'today, paused: Midterm 292 in 288',
      'today, paused: 08:30⁠–⁠09:30 298 in 288',
      'study timer: Midterm 292 in 288',
      'setup welcome: Welcome 322 in 288',
      'setup welcome: SemesterOS 431 in 288',
    },
    'iOS 320.0 3.12': {
      // Fits the row.
      'tasks: Comparative 284 in 192',
      'tasks: economic 218 in 192',
      'tasks: households 260 in 192',
      'tasks: chapters 196 in 192',
      'tasks: Psychology 221 in 176',
      'tasks: Research 209 in 192',
      'tasks: summary 210 in 192',
      'tasks: document 227 in 192',
      'tasks: Engineering 232 in 176',
      'tasks: Academic 194 in 176',
      'tasks: Completed 215 in 192',
      'subjects: Academic 221 in 212',
      'subjects: Psychology 252 in 212',
      'subjects: Engineering 265 in 212',
      'insights: Psychology 252 in 236',
      'today: Comparative 284 in 262',
      'today, paused: Comparative 284 in 262',
      'setup study times: Weekends 248 in 224',
      // Wider than the whole row.
      'today: Problem 294 in 288',
      'review plan: Comparative 284 in 224',
      'review plan: households 260 in 224',
      'quick add: Assignment 281 in 230',
      'new task: Assignment 281 in 230',
      'insights: Engineering 265 in 256',
      'insights: Engineering 265 in 236',
      'insights: assignment 259 in 256',
      'insights: Assignments 289 in 256',
      'weekly review: Comparative 284 in 230',
      'weekly review: households 260 in 230',
      'session detail: 18:00⁠–⁠19:00 317 in 256',
      'study times: 18:00⁠–⁠21:00 311 in 232',
      'settings: Reminders 257 in 230',
      'settings: diagnostics 270 in 230',
      'planning defaults: Assignment 281 in 256',
      'reminders: notifications 294 in 256',
      'about: diagnostics 270 in 256',
      'today, paused: Midterm 292 in 288',
      'today, paused: 08:30⁠–⁠09:30 298 in 288',
      'study timer: Midterm 292 in 288',
      'setup welcome: Welcome 322 in 288',
      'setup welcome: SemesterOS 431 in 288',
    },
    'android 375.0 2.0': {},
    'iOS 375.0 2.0': {},
    'android 375.0 3.12': {
      // Fits the row.
      'tasks: Comparative 284 in 247',
      'tasks: households 260 in 247',
      'tasks: Engineering 232 in 231',
      // Wider than the whole row.
      'setup welcome: SemesterOS 431 in 343',
    },
    'iOS 375.0 3.12': {
      // Fits the row.
      'review plan: Comparative 284 in 279',
      'tasks: Comparative 284 in 247',
      'tasks: households 260 in 247',
      'tasks: Engineering 232 in 231',
      'study times: 18:00⁠–⁠21:00 311 in 287',
      // Wider than the whole row.
      'session detail: 18:00⁠–⁠19:00 317 in 311',
      'setup welcome: SemesterOS 431 in 343',
    },
  };

  GoRouter router(WidgetTester tester) =>
      GoRouter.of(tester.element(find.byType(Scaffold).first));

  Future<void> sweep(
    WidgetTester tester,
    Set<String> found,
    String screen, [
    Finder? within,
  ]) async {
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: screen);
    found.addAll(splits(tester, screen, within));
  }

  Future<void> push(
    WidgetTester tester,
    Set<String> found,
    String screen,
    String route, {
    Map<String, String> params = const {},
  }) async {
    unawaited(router(tester).pushNamed<void>(route, pathParameters: params));
    await sweep(tester, found, screen);
    expect(router(tester).state.name, route, reason: screen);
    router(tester).pop();
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, Set<String> found, String name) async {
    router(tester).goNamed(name);
    await sweep(tester, found, name);
    expect(router(tester).state.name, name);
  }

  Future<Set<String>> app(WidgetTester tester, double width) async {
    final found = <String>{};
    final db = await testDatabase(tester, seed: true);
    final h = PlanHarness(now: '2026-10-12 01:00', database: db);
    await addStudyTimes(tester, db);
    await pumpToday(tester, h, width: width, height: height, settle: true);
    await sweep(tester, found, 'today');

    await tab(tester, found, Routes.plan);
    await presentRichReview(tester, h, (
      essay: SeedSemester.essayDraft,
      reading: SeedSemester.readChapters,
    ));
    await sweep(tester, found, 'review plan');
    await systemBack(tester);

    await tab(tester, found, Routes.tasks);
    await openQuickAdd(tester);
    await sweep(tester, found, 'quick add', find.byType(QuickAddForm));
    await systemBack(tester);
    await push(
      tester,
      found,
      'task form',
      Routes.taskEdit,
      params: {'id': SeedSemester.midterm},
    );
    await push(tester, found, 'new task', Routes.taskNew);
    await tapSegment(tester, 'Subjects');
    await sweep(tester, found, 'subjects');

    await tab(tester, found, Routes.insights);
    await push(tester, found, 'weekly review', Routes.insightsWeeklyReview);

    await tab(tester, found, Routes.today);
    final session =
        (await rowOf(
              tester,
              db,
              "SELECT id FROM study_sessions WHERE status = 'planned' "
              'AND deleted_at IS NULL ORDER BY planned_start DESC',
            ))!['id']!
            as String;
    await push(
      tester,
      found,
      'session detail',
      Routes.sessionDetail(Routes.today),
      params: {'id': session},
    );
    for (final (screen, route) in [
      ('study times', Routes.studyTimes),
      ('settings', Routes.settings),
      ('planning defaults', Routes.planningDefaults),
      ('reminders', Routes.reminders),
      ('backup', Routes.backup),
      ('about', Routes.about),
    ]) {
      await push(tester, found, screen, route(Routes.today));
    }

    final started = h.now.subtract(const Duration(minutes: 30));
    await seed(
      tester,
      () => h.sessions.create(
        NewStudySession(
          taskId: SeedSemester.midterm,
          plannedStart: started,
          plannedEnd: started.add(const Duration(hours: 1)),
          status: SessionStatus.paused,
          startedAt: started,
          accumulatedSeconds: 754,
        ),
      ),
    );
    await sweep(tester, found, 'today, paused');
    await push(tester, found, 'study timer', Routes.timer(Routes.today));
    // The mini session bar, on another tab.
    router(tester).goNamed(Routes.plan);
    await sweep(tester, found, 'plan, paused');
    return found;
  }

  Future<Set<String>> setup(WidgetTester tester, double width) async {
    final found = <String>{};
    await tester.pumpWidget(const SizedBox());
    final h = PlanHarness(now: '2026-10-12 01:00');
    await pumpOnboarding(tester, h, width: width, height: height);
    // Unmounted before the database closes, or a failure waits on it.
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await sweep(tester, found, 'setup welcome');
    for (final (screen, route) in [
      ('setup study times', Routes.onboardingStudyTimes),
      ('setup own times', Routes.onboardingCustom),
      ('setup rhythm', Routes.onboardingRhythm),
      ('setup limits', Routes.onboardingLimits),
    ]) {
      router(tester).goNamed(route);
      await sweep(tester, found, screen);
      expect(router(tester).state.name, route, reason: screen);
    }
    return found;
  }

  for (final width in [320.0, 375.0]) {
    for (final scale in [2.0, 3.12]) {
      testWidgets('split words $width wide at $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final found = {
          ...await app(tester, width),
          ...await setup(tester, width),
        };
        expect(found, left['${defaultTargetPlatform.name} $width $scale']);
      }, variant: bothPlatforms);
    }
  }
}
