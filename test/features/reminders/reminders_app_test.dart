import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/app.dart';
import 'package:semester_os/app/bootstrap.dart';
import 'package:semester_os/app/router.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/database/db_files.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/widgets/form_widgets.dart';
import 'package:semester_os/features/backup/application/backup_providers.dart';
import 'package:semester_os/features/dashboard/presentation/today_screen.dart';
import 'package:semester_os/features/onboarding/presentation/onboarding_copy.dart';
import 'package:semester_os/features/reminders/domain/reminder.dart';
import 'package:semester_os/features/reminders/presentation/reminders_screen.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/sessions/presentation/session_detail_screen.dart';
import 'package:semester_os/features/sessions/presentation/session_timer_screen.dart';
import 'package:semester_os/features/settings/data/settings_repository.dart';
import 'package:semester_os/features/tasks/data/task_repository.dart';

import '../../support/builders.dart';
import '../../support/fake_reminder_scheduler.dart';
import '../../support/pump_app.dart';
import '../../support/session_ui.dart';
import '../../support/ui_helpers.dart';

const _unknown = '11111111-1111-4111-8111-111111111111';

final _stale = Reminder(
  sessionId: _unknown,
  fireAt: DateTime.utc(2027),
  title: 'Old',
  body: 'Old',
);

DbFiles _files() {
  final dir = Directory.systemTemp.createTempSync('semesteros_reminders');
  addTearDown(() => dir.deleteSync(recursive: true));
  return DbFiles(dir);
}

class _App {
  _App(this.tester, {bool allowed = true, bool grants = true})
    : fake = FakeReminderScheduler(allowed: allowed, grants: grants);

  final WidgetTester tester;
  final FakeReminderScheduler fake;
  final db = AppDatabase.memory();
  final clock = Clock.fixed(testNow);
  late final ErrorLog log;
  late final TaskRepository tasks = TaskRepository(db, clock: clock);
  late final StudySessionRepository sessions = StudySessionRepository(
    db,
    clock: clock,
  );
  late final SettingsRepository settings = SettingsRepository(db, clock: clock);

  /// A session of a new task, a day from "now".
  Future<StudySession> session([
    String title = 'Essay',
    SessionStatus status = SessionStatus.planned,
  ]) => asyncDb(
    tester,
    () => db.transaction(() async {
      final task = await tasks.create(taskInput(title, date: '2026-10-20'));
      final start = testNow.add(const Duration(days: 1));
      return sessions.create(
        NewStudySession(
          taskId: task.id,
          plannedStart: start,
          plannedEnd: start.add(const Duration(hours: 1)),
          status: status,
          startedAt: status == SessionStatus.paused ? testNow : null,
          accumulatedSeconds: status == SessionStatus.paused ? 60 : 0,
        ),
      );
    }),
  );

  Future<void> on({bool names = true}) => asyncDb(
    tester,
    () => settings.saveReminderPrefs(enabled: true, showTaskNames: names),
  );

  Future<void> start({
    double width = 390,
    double height = 844,
    bool onboarding = false,
  }) async {
    log = await pumpApp(
      tester,
      width: width,
      height: height,
      database: db,
      onboarding: onboarding,
      overrides: [reminderSchedulerProvider.overrideWithValue(fake)],
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  Future<void> openReminders() async {
    await tester.tap(
      isIos
          ? find.bySemanticsLabel('Settings').first
          : find.byTooltip('Settings'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(ReminderCopy.title));
    await tester.pumpAndSettle();
  }

  Future<void> toggle(String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  bool isOn(String label) {
    if (isIos) {
      return tester
          .widget<CupertinoSwitch>(
            find.descendant(
              of: find.ancestor(
                of: find.text(label),
                matching: find.byType(Row),
              ),
              matching: find.byType(CupertinoSwitch),
            ),
          )
          .value;
    }
    return tester
        .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, label))
        .value;
  }

  Future<bool> enabled() async =>
      (await asyncDb(tester, settings.reminderPrefs)).enabled;

  Future<void> resume() async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  Future<void> tapNotification(String payload) async {
    fake.tap(payload);
    await tester.pumpAndSettle();
  }
}

/// The session detail on screen, by the session it shows.
String? _shownSession(WidgetTester tester) {
  final found = find.byType(SessionDetailScreen).evaluate();
  return found.isEmpty ? null : (found.single.widget as SessionDetailScreen).id;
}

bool _onToday(WidgetTester tester) =>
    _shownSession(tester) == null &&
    find.byType(TodayScreen).evaluate().isNotEmpty;

void _both(String name, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(name, body, variant: bothPlatforms);

void main() {
  group('no permission is requested', () {
    _both('on first launch, in onboarding', (tester) async {
      final app = _App(tester, allowed: false);
      await app.start(onboarding: true);
      expect(app.fake.requests, 0);
      expect(app.fake.pending, isEmpty);
      expect(find.byType(CupertinoAlertDialog), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    _both('on app open with a restored "on"', (tester) async {
      final app = _App(tester, allowed: false);
      await app.on();
      await app.session();
      await app.start();
      await app.resume();
      expect(app.fake.requests, 0);
      expect(app.fake.pending, isEmpty);
    });

    _both('by opening the screen', (tester) async {
      final app = _App(tester, allowed: false);
      await app.start();
      await app.openReminders();
      expect(app.fake.requests, 0);
      expect(app.isOn(ReminderCopy.toggle), isFalse);
      expect(app.isOn(ReminderCopy.taskNames), isTrue);
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      expect(
        find.text(
          '${ReminderCopy.when} '
          '${ios ? ReminderCopy.iosLate : ReminderCopy.androidLate}',
        ),
        findsOneWidget,
      );
      expect(find.text(ReminderCopy.offTitle), findsNothing);
    });
  });

  group('turning reminders on', () {
    _both('asks first; "Not now" leaves it off', (tester) async {
      final app = _App(tester, allowed: false);
      await app.start();
      await app.openReminders();
      await app.toggle(ReminderCopy.toggle);
      expect(
        find.text(
          'SemesterOS can remind you 10 minutes before each study session. '
          'Allow notifications?',
        ),
        findsOneWidget,
      );
      expect(app.fake.requests, 0, reason: 'only after "Allow"');
      await tapDialogButton(tester, ReminderCopy.notNow);
      expect(app.fake.requests, 0);
      expect(await app.enabled(), isFalse);
      expect(app.isOn(ReminderCopy.toggle), isFalse);
    });

    _both('"Allow" asks the system once and plans', (tester) async {
      final app = _App(tester, allowed: false);
      await app.session();
      await app.start();
      await app.openReminders();
      await app.toggle(ReminderCopy.toggle);
      await tapDialogButton(tester, ReminderCopy.allow);
      expect(app.fake.requests, 1);
      expect(await app.enabled(), isTrue);
      expect(app.fake.list.map((r) => r.title), ['Essay']);
      expect(find.text(ReminderCopy.offTitle), findsNothing);

      await app.toggle(ReminderCopy.toggle);
      expect(app.fake.pending, isEmpty);
      // Already allowed: no question again.
      await app.toggle(ReminderCopy.toggle);
      expect(app.fake.requests, 1);
      expect(app.fake.pending, hasLength(1));
    });

    _both('refused by the system: says so, with a way to settings', (
      tester,
    ) async {
      final app = _App(tester, allowed: false, grants: false);
      await app.session();
      await app.start();
      await app.openReminders();
      await app.toggle(ReminderCopy.toggle);
      await tapDialogButton(tester, ReminderCopy.allow);
      expect(await app.enabled(), isTrue);
      expect(find.text(ReminderCopy.offTitle), findsOneWidget);
      expect(find.text(ReminderCopy.offMessage), findsOneWidget);
      // SEM-NOTIF-001, word for word (docs/ERRORS.md).
      expect(
        File('docs/ERRORS.md').readAsStringSync(),
        contains('"${ReminderCopy.offTitle}. ${ReminderCopy.offMessage}"'),
      );
      expect(app.fake.pending, isEmpty);
      await app.toggle(ReminderCopy.openSettings);
      expect(app.fake.settingsOpened, 1);

      // Granted in system settings, then back to the app.
      app.fake.allowed = true;
      await app.resume();
      expect(find.text(ReminderCopy.offTitle), findsNothing);
      expect(app.fake.pending, hasLength(1));
    });

    _both('revoked outside the app: visible on resume, then asked again', (
      tester,
    ) async {
      final app = _App(tester);
      await app.on();
      await app.session();
      await app.start();
      await app.openReminders();
      expect(app.fake.pending, hasLength(1));
      app.fake.allowed = false;
      await app.resume();
      expect(find.text(ReminderCopy.offTitle), findsOneWidget);
      expect(app.fake.pending, isEmpty);
      expect(app.fake.requests, 0);

      await app.toggle(ReminderCopy.allowAgain);
      await tapDialogButton(tester, ReminderCopy.allow);
      expect(app.fake.requests, 1);
      expect(find.text(ReminderCopy.offTitle), findsNothing);
      expect(app.fake.pending, hasLength(1));
    });

    _both('two quick taps ask one question', (tester) async {
      final app = _App(tester, allowed: false);
      await app.start();
      await app.openReminders();
      // Both before any frame: a tester tap would let the question come up
      // and take the second one itself.
      final row = tester.widget<SwitchRow>(
        find.widgetWithText(SwitchRow, ReminderCopy.toggle),
      );
      row.onChanged(true);
      row.onChanged(true);
      await tester.pumpAndSettle();
      expect(find.text(ReminderCopy.prePrompt), findsOneWidget);
      await tapDialogButton(tester, ReminderCopy.notNow);
      expect(find.text(ReminderCopy.prePrompt), findsNothing);
      // The next tap works again.
      await app.toggle(ReminderCopy.toggle);
      expect(find.text(ReminderCopy.prePrompt), findsOneWidget);
      await tapDialogButton(tester, ReminderCopy.notNow);
    });
  });

  _both('task names off: generic words only', (tester) async {
    final app = _App(tester);
    await app.on();
    await app.session('Secret essay');
    await app.start();
    await app.openReminders();
    await app.toggle(ReminderCopy.taskNames);
    expect(app.isOn(ReminderCopy.taskNames), isFalse);
    final r = app.fake.list.single;
    expect('${r.title}|${r.body}', isNot(contains('Secret')));
    expect(r.title, 'Study session soon');
  });

  _both('changes made while the app runs are followed', (tester) async {
    final app = _App(tester);
    await app.on();
    await app.start();
    expect(app.fake.pending, isEmpty);
    final s = await app.session();
    expect(app.fake.list.map((r) => r.title), ['Essay']);
    await asyncDb(
      tester,
      () =>
          app.tasks.update(s.taskId, taskInput('Renamed', date: '2026-10-20')),
    );
    expect(app.fake.list.map((r) => r.title), ['Renamed']);
    await asyncDb(tester, () => app.tasks.complete(s.taskId));
    expect(app.fake.pending, isEmpty);
  });

  _both('a scheduling failure: one line in Settings, no interruption', (
    tester,
  ) async {
    final app = _App(tester)..fake.failAtSlot = 0;
    await app.on();
    await app.session();
    await app.start();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(app.log.entries.map((e) => e.code), contains('SEM-NOTIF-002'));
    await app.openReminders();
    const line = "Reminders couldn't be updated. (SEM-NOTIF-002)";
    expect(find.text(line), findsOneWidget);
    app.fake.failAtSlot = null;
    await app.resume();
    expect(find.text(line), findsNothing);
    expect(app.fake.pending, hasLength(1));
  });

  group('"Allow notifications" on the banner', () {
    Future<_App> banner(WidgetTester tester, {required bool grants}) async {
      final app = _App(tester, allowed: false, grants: grants);
      await app.on();
      await app.session();
      await app.start();
      await app.openReminders();
      await app.toggle(ReminderCopy.allowAgain);
      return app;
    }

    _both('refused without a prompt: opens system settings', (tester) async {
      final app = await banner(tester, grants: false);
      await tapDialogButton(tester, ReminderCopy.allow);
      expect(app.fake.requests, 1);
      expect(app.fake.settingsOpened, 1);
    });

    _both('granted or "Not now": no settings', (tester) async {
      final app = await banner(tester, grants: true);
      await tapDialogButton(tester, ReminderCopy.notNow);
      expect(app.fake.requests, 0);
      await app.toggle(ReminderCopy.allowAgain);
      await tapDialogButton(tester, ReminderCopy.allow);
      expect(app.fake.settingsOpened, 0);
      expect(app.fake.pending, hasLength(1));
    });

    _both('a refusal after the switch opens nothing', (tester) async {
      final app = _App(tester, allowed: false, grants: false);
      await app.start();
      await app.openReminders();
      await app.toggle(ReminderCopy.toggle);
      await tapDialogButton(tester, ReminderCopy.allow);
      expect(app.fake.requests, 1);
      expect(app.fake.settingsOpened, 0);
    });
  });

  _both('a switch-off that could not cancel is not silent', (tester) async {
    final app = _App(tester);
    await app.on();
    await app.session();
    await app.start();
    await app.openReminders();
    app.fake.failCancel = true;
    await app.toggle(ReminderCopy.toggle);
    expect(app.isOn(ReminderCopy.toggle), isFalse);
    expect(app.fake.pending, hasLength(1));
    const line = "Reminders couldn't be updated. (SEM-NOTIF-002)";
    expect(find.text(line), findsOneWidget);
    app.fake.failCancel = false;
    await app.resume();
    expect(app.fake.pending, isEmpty);
    expect(find.text(line), findsNothing);
  });

  group('tapping a reminder', () {
    _both('opens the session, from any tab', (tester) async {
      final app = _App(tester);
      final s = await app.session();
      await app.start();
      await goToTab(tester, 'Tasks');
      await app.tapNotification(s.id);
      expect(_shownSession(tester), s.id);
      // Back returns to Today.
      await systemBack(tester);
      expect(_onToday(tester), isTrue);
    });

    _both('from one detail to another, and the same again', (tester) async {
      final app = _App(tester);
      final a = await app.session('A');
      final b = await app.session('B');
      await app.start();
      await app.tapNotification(a.id);
      await app.tapNotification(b.id);
      expect(_shownSession(tester), b.id);
      await app.tapNotification(b.id);
      expect(_shownSession(tester), b.id);
      expect(find.text('B'), findsWidgets);
    });

    _both('a payload that is not a live session opens Today silently', (
      tester,
    ) async {
      final app = _App(tester);
      final s = await app.session();
      await app.start();
      for (final payload in [
        '',
        _unknown,
        '../settings',
        '${s.id}0',
        "' OR 1=1 --",
        s.id.toUpperCase(),
      ]) {
        await goToTab(tester, 'Plan');
        await app.tapNotification(payload);
        expect(_shownSession(tester), isNull, reason: payload);
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.takeException(), isNull);
      }
      await asyncDb(tester, () => app.tasks.delete(s.taskId));
      await app.tapNotification(s.id);
      expect(_onToday(tester), isTrue);
      expect(app.log.entries, isEmpty);
    });

    _both('with an unsaved form on Today asks first', (tester) async {
      final app = _App(tester);
      final s = await app.session();
      await app.start();
      await openPlanningDefaults(tester);
      await typeInto(tester, 0, '999');
      await app.tapNotification(s.id);
      expect(find.text('Discard changes?'), findsOneWidget);
      // A second tap meanwhile stacks no second question.
      await app.tapNotification(s.id);
      expect(find.text('Discard changes?'), findsOneWidget);
      await tapDialogButton(tester, 'Keep editing');
      expect(_shownSession(tester), isNull);
      expect(find.text('999'), findsOneWidget);

      await app.tapNotification(s.id);
      await tapDialogButton(tester, 'Discard');
      expect(_shownSession(tester), s.id);
    });

    _both('leaves a form on another tab as it was', (tester) async {
      final app = _App(tester);
      final s = await app.session();
      await app.start();
      await goToTab(tester, 'Tasks');
      await openNewTaskForm(tester);
      await typeInto(tester, 0, 'Half written');
      await app.tapNotification(s.id);
      expect(find.text('Discard changes?'), findsNothing);
      expect(_shownSession(tester), s.id);
      await goToTab(tester, 'Tasks');
      expect(find.text('Half written'), findsOneWidget);
    });

    _both('during a dialog: the question stays, the detail is under it', (
      tester,
    ) async {
      final app = _App(tester, allowed: false);
      final s = await app.session();
      await app.start();
      await app.openReminders();
      await app.toggle(ReminderCopy.toggle);
      await app.tapNotification(s.id);
      expect(tester.takeException(), isNull);
      expect(find.text(ReminderCopy.prePrompt), findsOneWidget);
      await tapDialogButton(tester, ReminderCopy.notNow);
      expect(_shownSession(tester), s.id);
      expect(tester.takeException(), isNull);
    });

    _both('with the timer open', (tester) async {
      final app = _App(tester);
      await app.session('Running', SessionStatus.paused);
      final s = await app.session('Next');
      await app.start();
      await pushRoute(tester, Routes.timer(Routes.today));
      expect(find.byType(SessionTimerScreen), findsOneWidget);
      await app.tapNotification(s.id);
      expect(_shownSession(tester), s.id);
      expect(tester.takeException(), isNull);
    });

    _both('that started the app opens it once', (tester) async {
      final app = _App(tester);
      final s = await app.session();
      app.fake.launch = s.id;
      await app.start();
      expect(_shownSession(tester), s.id);
      expect(app.fake.launchReads, 1);
    });

    _both('during onboarding goes nowhere', (tester) async {
      final app = _App(tester)..fake.launch = _unknown;
      await app.start(onboarding: true);
      await tester.tap(find.text(OnboardingCopy.getStarted));
      await tester.pumpAndSettle();
      expect(find.text(OnboardingCopy.studyTimesHeadline), findsOneWidget);
      await app.tapNotification(_unknown);
      // Not even back to the first step.
      expect(find.text(OnboardingCopy.studyTimesHeadline), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('on a tablet', (tester) async {
      final app = _App(tester);
      final s = await app.session();
      await app.start(width: 1024, height: 768);
      await app.tapNotification(s.id);
      expect(_shownSession(tester), s.id);
    }, variant: bothPlatforms);
  });

  group('the host', () {
    late FakeReminderScheduler fake;
    setUp(() => fake = FakeReminderScheduler(allowed: true));

    testWidgets('an import starts over: planned again, asked nothing, the '
        'launch tap not replayed', (tester) async {
      final app = _App(tester)..fake.allowed = true;
      final s = await app.session();
      app.fake.launch = s.id;
      setWindowSize(tester, 390, 844);
      addTearDown(() => tester.runAsync(app.db.close));
      await tester.pumpWidget(
        AppHost(
          files: _files(),
          log: ErrorLog(),
          initial: DatabaseOpenResult.opened(app.db),
          reminders: app.fake,
          overrides: [clockProvider.overrideWithValue(app.clock)],
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await tester.pumpAndSettle();
      expect(app.fake.pending, isEmpty);
      // What a restore would bring.
      await asyncDb(
        tester,
        () => app.settings.saveReminderPrefs(enabled: true),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SemesterOsApp)),
      );
      container.read(dataReplacedProvider)();
      await tester.pumpAndSettle();
      expect(app.fake.pending, hasLength(1));
      expect(app.fake.requests, 0);
      expect(app.fake.launchReads, 1);
      expect(_shownSession(tester), isNull);
    });

    testWidgets('in recovery nothing is scheduled and no tap is taken', (
      tester,
    ) async {
      fake.launch = _unknown;
      fake.pending[0] = _stale;
      await tester.pumpWidget(
        AppHost(
          files: _files(),
          log: ErrorLog(),
          initial: const DatabaseOpenResult.failed(DatabaseCorruptFailure()),
          reminders: fake,
        ),
      );
      await tester.pumpAndSettle();
      fake.tap(_unknown);
      await tester.pumpAndSettle();
      expect(fake.pending, isEmpty);
      expect(fake.launchReads, 0);
      expect(fake.requests, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('corruption at runtime cancels what was pending', (
      tester,
    ) async {
      final app = _App(tester);
      await app.on();
      await app.session();
      addTearDown(() => tester.runAsync(app.db.close));
      final log = ErrorLog();
      await tester.pumpWidget(
        AppHost(
          files: _files(),
          log: log,
          initial: DatabaseOpenResult.opened(app.db),
          reminders: app.fake,
          overrides: [clockProvider.overrideWithValue(app.clock)],
        ),
      );
      await tester.pumpAndSettle();
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      expect(app.fake.pending, hasLength(1));
      log.record(const DatabaseRuntimeCorruptFailure());
      await tester.pumpAndSettle();
      expect(app.fake.pending, isEmpty);
    });
  });
}
