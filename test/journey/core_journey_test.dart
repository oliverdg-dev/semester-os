import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/widgets/app_button.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/features/onboarding/domain/onboarding.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';

import '../support/onboarding_ui.dart';
import '../support/plan_harness.dart';
import '../support/scripted_dates.dart';
import '../support/session_ui.dart';
import '../support/today_ui.dart';
import '../support/ui_helpers.dart';

/// The core journey of a first week, through the real UI on a real database
/// file: install, onboarding, two tasks, plan, accept, study, pause, restart,
/// resume, complete, midnight, replan, skip, edit a time, delete with Undo and
/// a final restart. A restart disposes the app and its ProviderContainer,
/// closes the file, reopens it and builds a new container. The clock is a
/// fixed one that the test moves by hand. Every step is checked in the
/// database rows, not only on screen.
///
/// Manila time (UTC+8): Mon 12 Oct 2026 17:40 is the first instant.
void main() {
  late Directory dir;
  late File file;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('core_journey');
    file = File('${dir.path}/semesteros.db');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  });

  testWidgets(
    'install to restart: every row is where it was left',
    (tester) async {
      await _Journey(tester, file).run();
    },
    variant: bothPlatforms,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

String _stamp(DateTime utc) =>
    '${utc.year}-${utc.month.toString().padLeft(2, '0')}-'
    '${utc.day.toString().padLeft(2, '0')} '
    '${utc.hour.toString().padLeft(2, '0')}:'
    '${utc.minute.toString().padLeft(2, '0')}';

class _Journey {
  _Journey(this.tester, this.file);

  final WidgetTester tester;
  final File file;
  late PlanHarness h;

  /// Every DataVersion read along the way, in order.
  final versions = <(String, int)>[];

  // The pickers answer from a script: Report's date, then the edited times.
  final dates = ScriptedDates(['2026-10-23']);
  final minutes = ScriptedMinutes([at(20), at(20, 50)]);

  // --- plumbing -----------------------------------------------------------

  Future<void> open(DateTime utc) async {
    final db = (await tester.runAsync(() async => AppDatabase.file(file)))!;
    h = PlanHarness(now: _stamp(utc), database: db);
  }

  Future<void> pumpApp_() => pumpOnboarding(
    tester,
    h,
    settle: false,
    overrides: [dates.override, minutes.override],
  );

  /// Real waits so the database isolate can answer, with frames between.
  Future<void> wait([int rounds = 6]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> until(Finder finder, {String? reason}) async {
    for (var i = 0; i < 150 && finder.evaluate().isEmpty; i++) {
      await wait(1);
    }
    expect(finder, findsWidgets, reason: reason ?? '${texts(tester)}');
  }

  /// Waits for [check] (a database question) to hold.
  Future<void> untilDb(Future<bool> Function() check, String reason) async {
    var ok = false;
    for (var i = 0; i < 150 && !ok; i++) {
      // A read queued behind a write that waits for a frame would never
      // answer while the test sits inside runAsync, so it only gets a moment;
      // the pumps below let the write finish.
      await wait(1);
      ok = (await tester.runAsync(
        () => check().timeout(
          const Duration(milliseconds: 150),
          onTimeout: () => false,
        ),
      ))!;
    }
    expect(ok, isTrue, reason: reason);
    await wait(2);
  }

  /// A running session ticks every second, so the frame loop never settles.
  bool ticking = false;

  Future<void> settleFrames() =>
      ticking ? settleUi(tester) : tester.pumpAndSettle();

  Future<void> tap(Finder finder, {bool settle = true}) async {
    await tester.ensureVisible(finder.first);
    await settleFrames();
    await tester.tap(finder.first);
    await wait(2);
    if (settle) await settleFrames();
  }

  /// Moves the clock and the fake time by [by] together, so every timer that
  /// waits for an instant fires as it would in the app.
  Future<void> jump(Duration by) async {
    h.advance(by);
    await tester.pump(by);
    await wait(2);
  }

  Future<List<Map<String, Object?>>> rows(String sql) async =>
      (await tester.runAsync(
        () async => [
          for (final r in await h.db.customSelect(sql).get())
            Map<String, Object?>.of(r.data),
        ],
      ))!;

  Future<void> version(String step) async {
    final v = (await tester.runAsync(() => dataVersionOf(h.db)))!;
    versions.add((step, v));
  }

  Future<Map<String, List<Map<String, Object?>>>> dump() async =>
      (await tester.runAsync(() => fullDump(h.db)))!;

  /// The app and its container are disposed, the file closed and reopened,
  /// and a new container is built. [downtime] passes while it is closed.
  Future<void> restart({Duration downtime = Duration.zero}) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => h.db.close().timeout(const Duration(seconds: 5)),
    );
    await open(h.now.add(downtime));
    await pumpApp_();
  }

  int ms(String date, int hour, [int minute = 0]) => h.ms(date, hour, minute);

  // --- rows ---------------------------------------------------------------

  Future<List<Map<String, Object?>>> tasks() => rows(
    'SELECT * FROM tasks WHERE deleted_at IS NULL ORDER BY deadline_date',
  );

  Future<List<Map<String, Object?>>> sessions({String? where}) => rows(
    'SELECT s.*, t.title AS task_title FROM study_sessions s '
    'JOIN tasks t ON t.id = s.task_id '
    'WHERE s.deleted_at IS NULL ${where == null ? '' : 'AND $where'} '
    'ORDER BY s.planned_start',
  );

  Future<Map<String, Object?>> session(String where) async =>
      (await sessions(where: where)).single;

  // --- the journey --------------------------------------------------------

  Future<void> run() async {
    final semantics = tester.ensureSemantics();
    // 1. Fresh install: Welcome, nothing stored.
    await open(DateTime.utc(2026, 10, 12, 9, 40)); // Mon 17:40 Manila
    await pumpApp_();
    await until(find.text(OnboardingCopy.welcomeHeadline));
    expect(await rows('SELECT id FROM tasks'), isEmpty);
    expect((await rows('SELECT id FROM availability')), isEmpty);
    expect(
      (await rows('SELECT onboarding_completed_at AS m FROM settings'))
          .single['m'],
      isNull,
    );
    await version('install');

    // 2. Onboarding with the weekday-evenings preset and the defaults.
    await tap(find.text(OnboardingCopy.getStarted));
    await until(find.text(OnboardingCopy.studyTimesHeadline));
    await tap(find.text(StudyPreset.weekdayEvenings.label));
    await tap(find.text(OnboardingCopy.continueLabel));
    await until(find.text(OnboardingCopy.rhythmHeadline));
    await tap(find.text(OnboardingCopy.continueLabel));
    await until(find.text(OnboardingCopy.limitsHeadline));
    await tap(find.text(OnboardingCopy.continueLabel));
    await until(find.text('Save and add another'), reason: 'quick add opens');
    final windows = await rows(
      'SELECT day_of_week d, start_minute s, end_minute e FROM availability '
      'ORDER BY day_of_week',
    );
    expect(
      [for (final w in windows) (w['d'], w['s'], w['e'])],
      [for (var d = 1; d <= 5; d++) (d, 1080, 1260)],
    );
    final settings = (await rows('SELECT * FROM settings')).single;
    expect(settings['preferred_session_minutes'], 50);
    expect(settings['break_minutes'], 10);
    expect(settings['daily_limit_minutes'], 240);
    expect(settings['theme_mode'], 'system');
    expect(settings['onboarding_completed_at'] as int, greaterThan(0));
    await version('onboarding');

    // 3. Two tasks from quick add: Essay due tomorrow, Report on the 23rd.
    await tester.enterText(find.byType(EditableText).first, 'Essay');
    await tester.pump();
    await tap(find.text('Tomorrow').last);
    await tap(find.text('Save').last);
    await untilDb(
      () async =>
          (await h.db.customSelect('SELECT id FROM tasks').get()).length == 1,
      'Essay saved',
    );
    await until(find.text('Task added.'));
    await tester.pump(const Duration(seconds: 11)); // the snackbar goes
    await tapAdd(tester, 'Quick add');
    await until(find.text('Save and add another'));
    await tester.enterText(find.byType(EditableText).first, 'Report');
    await tester.pump();
    await tap(find.text('Choose a date'));
    await tap(find.text('Save').last);
    await untilDb(
      () async =>
          (await h.db.customSelect('SELECT id FROM tasks').get()).length == 2,
      'Report saved',
    );
    await tester.pump(const Duration(seconds: 11));
    final saved = await tasks();
    expect([for (final t in saved) t['title']], ['Essay', 'Report']);
    expect(
      [for (final t in saved) t['deadline_date']],
      ['2026-10-13', '2026-10-23'],
    );
    expect([for (final t in saved) t['estimated_minutes']], [120, 120]);
    expect([for (final t in saved) t['status']], ['incomplete', 'incomplete']);
    final essayId = saved[0]['id']! as String;
    final reportId = saved[1]['id']! as String;
    await version('tasks');
    expect(versions.last.$2, greaterThan(versions.first.$2));

    // 4. Generate the first plan and accept it.
    await goToTab(tester, 'Plan');
    await until(find.text('Generate plan'));
    await tap(appButton(AppButtonKind.filled, 'Generate plan'), settle: false);
    await until(appButton(AppButtonKind.filled, 'Accept'));
    final beforeAccept = versions.last.$2;
    await tap(appButton(AppButtonKind.filled, 'Accept'));
    await untilDb(
      () async =>
          (await h.db.customSelect('SELECT id FROM study_sessions').get())
              .isNotEmpty,
      'the accepted plan is written',
    );
    await until(find.text('Plan updated'));
    final plan = await sessions();
    expect(plan.every((s) => s['status'] == 'planned'), isTrue);
    expect(
      plan.first['task_title'],
      'Essay',
      reason: 'earliest deadline first',
    );
    expect(plan.first['planned_start'], ms('2026-10-12', 18));
    for (final id in [essayId, reportId]) {
      final minutes = plan
          .where((s) => s['task_id'] == id)
          .fold<int>(
            0,
            (sum, s) =>
                sum +
                ((s['planned_end']! as int) - (s['planned_start']! as int)) ~/
                    60000,
          );
      expect(minutes, 120, reason: 'the whole estimate is planned');
    }
    for (final s in plan) {
      final start = s['planned_start']! as int;
      final end = s['planned_end']! as int;
      final dayStart = start - (start + 8 * 3600000) % 86400000;
      expect(start - dayStart, greaterThanOrEqualTo(18 * 3600000));
      expect(end - dayStart, lessThanOrEqualTo(21 * 3600000));
      if (s['task_id'] == essayId) {
        expect(end, lessThanOrEqualTo(ms('2026-10-13', 23, 59)));
      }
    }
    for (var i = 1; i < plan.length; i++) {
      expect(
        plan[i]['planned_start']! as int,
        greaterThanOrEqualTo(plan[i - 1]['planned_end']! as int),
      );
    }
    await version('accept');
    expect(versions.last.$2, greaterThan(beforeAccept));
    final firstId = plan.first['id']! as String;
    final firstPlanned =
        ((plan.first['planned_end']! as int) -
            (plan.first['planned_start']! as int)) ~/
        60000;
    expect(firstPlanned, 50);

    // 5. 18:00: start the first session, study 12 minutes, pause.
    await goToTab(tester, 'Today');
    await jump(const Duration(minutes: 20));
    expect(find.text('Next: Essay'), findsOneWidget);
    await tap(blockText('Start now'));
    ticking = true;
    await untilDb(
      () async =>
          (await h.db
                  .customSelect(
                    "SELECT id FROM study_sessions WHERE status = 'active'",
                  )
                  .get())
              .length ==
          1,
      'the session is active',
    );
    var s = await session("s.id = '$firstId'");
    expect(s['started_at'], ms('2026-10-12', 18));
    expect(
      (await tasks()).first['status'],
      'inProgress',
      reason: 'the first start moves the task along',
    );
    await jump(const Duration(minutes: 12));
    await tap(blockText('Pause'));
    ticking = false;
    await untilDb(
      () async =>
          (await h.db
                  .customSelect(
                    "SELECT id FROM study_sessions WHERE status = 'paused'",
                  )
                  .get())
              .length ==
          1,
      'the session is paused',
    );
    s = await session("s.id = '$firstId'");
    expect(s['accumulated_seconds'], 720);
    expect(s['segment_started_at'], isNull);
    await version('pause');

    // 6. Restart #1, closed for 30 minutes: still paused, still 12 minutes.
    final beforeKill = await dump();
    await restart(downtime: const Duration(minutes: 30));
    await until(find.text('Paused: Essay'));
    expect(find.textContaining('12 m so far'), findsWidgets);
    expect(await dump(), beforeKill, reason: 'nothing changed by a restart');
    s = await session("s.id = '$firstId'");
    expect((s['status'], s['accumulated_seconds']), ('paused', 720));
    await version('restart 1');
    expect(versions.last.$2, versions[versions.length - 2].$2);

    // 7. Resume, study 10 more minutes, complete with 20.
    await tap(blockText('Resume'));
    ticking = true;
    await untilDb(
      () async =>
          (await h.db
                  .customSelect(
                    "SELECT id FROM study_sessions WHERE status = 'active'",
                  )
                  .get())
              .length ==
          1,
      'resumed',
    );
    await jump(const Duration(minutes: 10));
    await tap(blockText('Complete'));
    await until(find.text('How long did you study?'));
    expect(fieldText(tester), '22', reason: '12 before the restart + 10');
    await tester.enterText(find.byType(EditableText).first, '20');
    await tester.pump();
    await tap(saveButton());
    ticking = false;
    await untilDb(
      () async =>
          (await h.db
                  .customSelect(
                    "SELECT id FROM study_sessions WHERE status = 'completed'",
                  )
                  .get())
              .length ==
          1,
      'completed',
    );
    s = await session("s.id = '$firstId'");
    expect((s['status'], s['actual_minutes']), ('completed', 20));
    expect(s['ended_at'], h.now.millisecondsSinceEpoch);
    // 50 planned, 20 studied: 30 min and 60 % off, both over the limits.
    await until(find.text('Your plan needs attention'));
    await version('complete');

    // 8. Midnight passes with the app open: the date moves, nothing is written.
    expect(find.text('Monday 12 October'), findsOneWidget);
    final beforeMidnight = await dump();
    await jump(const Duration(hours: 5, minutes: 13)); // Tue 00:05
    // The midnight recompute stores the missed reasons: let that write end.
    await wait();
    expect(find.text('Tuesday 13 October'), findsOneWidget);
    final afterMidnight = await dump();
    // Exactly the first plan's sessions that ended unstarted are added.
    String reason(Map<String, Object?> r) => '${r['kind']} ${r['subject_id']}';
    final slipped = [
      for (final p in plan)
        if (p['id'] != firstId &&
            (p['planned_end']! as int) <= h.now.millisecondsSinceEpoch)
          'sessionMissed ${p['id']}',
    ];
    expect(slipped, isNotEmpty);
    expect(
      afterMidnight.remove('attention_reasons')!.map(reason),
      unorderedEquals([
        ...beforeMidnight.remove('attention_reasons')!.map(reason),
        ...slipped,
      ]),
    );
    expect(afterMidnight, beforeMidnight, reason: 'missed is derived');
    expect(find.text('Your plan needs attention'), findsOneWidget);

    // 9. Update plan and accept: the banner goes, the finished session stays.
    await goToTab(tester, 'Plan');
    await tap(appButton(AppButtonKind.filled, 'Update plan'), settle: false);
    await until(appButton(AppButtonKind.filled, 'Accept'));
    final beforeReplan = versions.last.$2;
    await tap(appButton(AppButtonKind.filled, 'Accept'));
    await until(find.text('Plan updated'));
    await wait(4);
    expect(find.text('Your plan needs attention'), findsNothing);
    s = await session("s.id = '$firstId'");
    expect((s['status'], s['actual_minutes']), ('completed', 20));
    final oldIds = {for (final p in plan) p['id']};
    final allPlanned = await sessions(where: "s.status = 'planned'");
    // The first plan's sessions that slipped by stay as history, untouched
    // (Missed is derived); every session of the new plan is still ahead.
    for (final p in allPlanned.where((p) => oldIds.contains(p['id']))) {
      expect(
        p['planned_end']! as int,
        lessThanOrEqualTo(h.now.millisecondsSinceEpoch),
        reason: 'a future session of the old plan was replaced',
      );
    }
    final replanned = [
      for (final p in allPlanned)
        if (!oldIds.contains(p['id'])) p,
    ];
    expect(replanned, isNotEmpty);
    for (final p in replanned) {
      expect(
        p['planned_start']! as int,
        greaterThanOrEqualTo(h.now.millisecondsSinceEpoch),
        reason: 'nothing new is planned in the past',
      );
    }
    final essayLeft = replanned
        .where((p) => p['task_id'] == essayId)
        .fold<int>(
          0,
          (sum, p) =>
              sum +
              ((p['planned_end']! as int) - (p['planned_start']! as int)) ~/
                  60000,
        );
    expect(essayLeft, 100, reason: '120 minus the 20 studied');
    await version('replan');
    expect(versions.last.$2, greaterThan(beforeReplan));

    // 10. Skip the next session (Tue 18:00).
    await goToTab(tester, 'Today');
    await jump(const Duration(hours: 17, minutes: 55)); // Tue 18:00
    expect(find.text('Next: Essay'), findsOneWidget);
    final skipId = replanned.first['id']! as String;
    await tap(blockWidget(AppButtonKind.text, 'Details'));
    await until(find.text('Session'));
    await until(find.text('Skip'));
    await tap(find.text('Skip').last);
    await until(find.text('Skip this session?'));
    await tap(find.text("Didn't start"));
    await tap(find.text('Skip session').last);
    await untilDb(
      () async =>
          (await h.db
                  .customSelect(
                    "SELECT id FROM study_sessions WHERE status = 'skipped'",
                  )
                  .get())
              .length ==
          1,
      'skipped',
    );
    s = await session("s.id = '$skipId'");
    expect((s['status'], s['actual_minutes']), ('skipped', 0));
    await version('skip');
    await tap(isIos ? find.bySemanticsLabel('Back') : find.byType(BackButton));
    expect(
      find.text('Your plan needs attention'),
      findsWidgets,
      reason: 'a skipped session raises the banner',
    );

    // 11. Move Wednesday's short Report session to 20:00-20:50.
    await goToTab(tester, 'Plan');
    await tap(find.bySemanticsLabel(RegExp(r'^Wed 14 Oct')));
    await tap(find.bySemanticsLabel(RegExp(r'Report.*19:00')));
    await until(find.text('Session'));
    final moveId = replanned.last['id']! as String;
    expect(replanned.last['task_title'], 'Report');
    await tap(find.text('Edit time').last);
    for (final field in ['Starts', 'Ends']) {
      await tap(
        find.byWidgetPredicate((w) => w is PickerField && w.label == field),
      );
    }
    await tap(saveButton());
    await untilDb(
      () async =>
          (await h.db
                  .customSelect(
                    'SELECT id FROM study_sessions WHERE is_pinned = 1',
                  )
                  .get())
              .length ==
          1,
      'the moved session is pinned',
    );
    s = await session("s.id = '$moveId'");
    expect(s['planned_start'], ms('2026-10-14', 20));
    expect(s['planned_end'], ms('2026-10-14', 20, 50));
    expect((s['status'], s['is_pinned']), ('planned', 1));
    await version('edit time');

    // 12. Delete Report, then Undo.
    await goToTab(tester, 'Tasks');
    final beforeDelete = await sessions(where: "s.task_id = '$reportId'");
    expect(beforeDelete, isNotEmpty);
    await rowAction(tester, name: 'Report', action: 'Delete');
    await until(find.text('Delete Report?'));
    await tapDialogButton(tester, 'Delete');
    await untilDb(
      () async =>
          (await h.db
                  .customSelect(
                    'SELECT id FROM tasks WHERE deleted_at IS NOT NULL',
                  )
                  .get())
              .length ==
          1,
      'Report is deleted',
    );
    expect((await tasks()).map((t) => t['title']), ['Essay']);
    expect(await sessions(where: "s.task_id = '$reportId'"), isEmpty);
    await version('delete');
    await until(find.text('Undo'));
    await tap(find.text('Undo'));
    await untilDb(
      () async =>
          (await h.db
                  .customSelect(
                    'SELECT id FROM tasks WHERE deleted_at IS NOT NULL',
                  )
                  .get())
              .isEmpty,
      'Report is back',
    );
    expect((await tasks()).map((t) => t['title']), ['Essay', 'Report']);
    final afterUndo = await sessions(where: "s.task_id = '$reportId'");
    expect(
      [for (final r in afterUndo) (r['id'], r['status'], r['planned_start'])],
      [
        for (final r in beforeDelete)
          (r['id'], r['status'], r['planned_start']),
      ],
      reason: 'Undo brings the sessions back as they were',
    );
    await version('undo');
    await tester.pump(const Duration(seconds: 11));

    // 13. Final restart: every row is where it was left.
    final last = await dump();
    final lastVersion = versions.last.$2;
    await restart(downtime: const Duration(hours: 1));
    await until(navigation);
    await goToTab(tester, 'Tasks');
    await until(find.text('Essay'));
    expect(find.text('Report'), findsWidgets);
    expect(await dump(), last, reason: 'a restart rewrites nothing');
    final all = await sessions();
    expect(
      all.map((r) => (r['task_title'], r['status'], r['actual_minutes'])),
      containsAll([('Essay', 'completed', 20), ('Essay', 'skipped', 0)]),
    );
    expect(all.where((r) => r['is_pinned'] == 1), hasLength(1));
    final end = (await rows('SELECT * FROM settings')).single;
    expect(end['preferred_session_minutes'], 50);
    expect(end['daily_limit_minutes'], 240);
    expect(end['onboarding_completed_at'] as int, greaterThan(0));
    expect(await rows('SELECT id FROM availability'), hasLength(5));
    await version('final restart');
    expect(versions.last.$2, lastVersion);
    for (var i = 1; i < versions.length; i++) {
      expect(
        versions[i].$2,
        greaterThanOrEqualTo(versions[i - 1].$2),
        reason: 'DataVersion went back at ${versions[i].$1}',
      );
    }

    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => h.db.close().timeout(const Duration(seconds: 5)),
    );
  }
}
