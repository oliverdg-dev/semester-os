import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/cupertino.dart' show CupertinoTabBar;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/undo_token.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/widgets/undo_snackbar.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import '../fixtures/seed_semester.dart';
import '../support/a11y_ui.dart';
import '../support/pump_app.dart';
import '../support/study_times_ui.dart';
import '../support/ui_helpers.dart';
import 'availability/study_times_test.dart' show newHarness;

/// Undo after a delete (ARCHITECTURE §8): how long it lasts, what ends it,
/// what a screen reader and a keyboard get, and what a failed restore does.
const _task = 'Problem set 4';
final _monday = DateTime.monday;

Finder get _undo => find.widgetWithText(SnackBarAction, 'Undo');

Animation<double> _bar(WidgetTester tester) =>
    tester.widget<SnackBar>(find.byType(SnackBar)).animation!;

/// Taps [last] (the tap that deletes) and stops at the frame the bar has fully
/// arrived, which is when its 10 seconds start.
Future<void> _tapAndShow(WidgetTester tester, Finder last) async {
  await tester.tap(last);
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 10));
    if (_undo.evaluate().isNotEmpty && _bar(tester).isCompleted) {
      await tester.pump();
      return;
    }
  }
  fail('no Undo snackbar');
}

/// Present just before 10 s, gone just after, and the token with it.
Future<void> _expectTenSeconds(WidgetTester tester) async {
  final registry = ProviderScope.containerOf(tester.element(_undo))
      .read(undoRegistryProvider);
  final token = registry.current!;
  await tester.pump(const Duration(milliseconds: 9950));
  expect(_bar(tester).status, AnimationStatus.completed, reason: 'at 9.95 s');
  expect(_undo, findsOneWidget);
  expect(token.isActive, isTrue);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.pump(const Duration(milliseconds: 16));
  expect(
    _undo.evaluate().isEmpty || _bar(tester).status == AnimationStatus.reverse,
    isTrue,
    reason: 'leaving at 10.03 s',
  );
  await tester.pumpAndSettle();
  expect(_undo, findsNothing);
  expect(token.isActive, isFalse);
}

Future<AppDatabase> _openTasks(
  WidgetTester tester, {
  double width = 400,
  double height = 2400,
  AppDatabase? database,
}) async {
  final db = database ?? await testDatabase(tester, seed: true);
  await pumpApp(tester, width: width, height: height, database: db);
  await goToTab(tester, 'Tasks');
  return db;
}

/// Asks to delete [name] and returns the button that does it.
Future<Finder> _askDelete(WidgetTester tester, [String name = _task]) async {
  await rowAction(tester, name: name, action: 'Delete');
  return find.text('Delete').last;
}

Future<void> _delete(WidgetTester tester, [String name = _task]) async {
  await tester.tap(await _askDelete(tester, name));
  await tester.pumpAndSettle();
  expect(_undo, findsOneWidget);
}

Future<bool> _isDeleted(WidgetTester tester, AppDatabase db) async =>
    (await tester.runAsync(
      () => db
          .customSelect(
            'SELECT deleted_at FROM tasks WHERE id = '
            "'${SeedSemester.problemSet4}'",
          )
          .getSingle(),
    ))!.data['deleted_at'] !=
    null;

void _screenReader(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(accessibleNavigation: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// A page with one button that shows Undo for [token], and that can take the
/// button away, as a deleted row does.
Future<void> _host(WidgetTester tester, UndoToken token) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildTheme(Brightness.light, platform: defaultTargetPlatform),
        builder: (_, child) => AppScaffoldMessenger(child: child!),
        home: Scaffold(body: _Row(token: token)),
      ),
    ),
  );
  await tester.tap(find.text('Delete'));
  await tester.pumpAndSettle();
}

class _Row extends ConsumerStatefulWidget {
  const _Row({required this.token});

  final UndoToken token;

  @override
  ConsumerState<_Row> createState() => _RowState();
}

class _RowState extends ConsumerState<_Row> {
  bool _gone = false;

  @override
  Widget build(BuildContext context) => _gone
      ? const SizedBox()
      : Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showUndoSnackBar(
                context,
                ref,
                message: 'Task deleted',
                token: widget.token,
              );
              setState(() => _gone = true);
            },
            child: const Text('Delete'),
          ),
        );
}

/// An empty page under the app's messenger, to show Undo bars from.
class _Shell {
  _Shell(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  UndoRegistry get registry => ref.read(undoRegistryProvider);

  void show(UndoToken token) =>
      showUndoSnackBar(context, ref, message: 'Task deleted', token: token);
}

Future<_Shell> _shell(WidgetTester tester) async {
  late _Shell shell;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildTheme(Brightness.light, platform: defaultTargetPlatform),
        builder: (_, child) => AppScaffoldMessenger(child: child!),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              shell = _Shell(context, ref);
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ),
  );
  return shell;
}

UndoRegistry _registry(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(undoRegistryProvider);

void main() {
  group('10 seconds exactly', () {
    testWidgets('a task', (tester) async {
      await _openTasks(tester);
      await _tapAndShow(tester, await _askDelete(tester));
      await _expectTenSeconds(tester);
    }, variant: bothPlatforms);

    for (final deleteTasks in [false, true]) {
      testWidgets('a subject, delete its tasks: $deleteTasks', (tester) async {
        await _openTasks(tester);
        await tapSegment(tester, 'Subjects');
        await rowAction(tester, name: 'Calculus II', action: 'Delete');
        final label = deleteTasks
            ? 'Delete its tasks too'
            : 'Keep its tasks without a subject';
        if (!isIos) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }
        await _tapAndShow(tester, find.text(isIos ? label : 'Delete').last);
        await _expectTenSeconds(tester);
      }, variant: bothPlatforms);
    }

    testWidgets('a study time', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [(_monday, 1080, 1260)]);
      await openEditor(tester, h);
      await tapVisible(tester, studyChip('Monday', '18:00', '21:00'));
      await tester.tap(find.text('Delete study time'));
      await tester.pumpAndSettle();
      await _tapAndShow(tester, find.text('Delete').last);
      await _expectTenSeconds(tester);
    }, variant: bothPlatforms);

    testWidgets('a busy time', (tester) async {
      final h = newHarness();
      await openEditor(tester, h);
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await tapVisible(tester, find.text('Add busy time'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await letSnackBarExpire(tester);
      await tapVisible(
        tester,
        find.bySemanticsLabel('Mon 12 Oct, 09:00–10:00, edit'),
      );
      await tester.tap(find.text('Delete busy time'));
      await tester.pumpAndSettle();
      await _tapAndShow(tester, find.text('Delete').last);
      await _expectTenSeconds(tester);
    }, variant: bothPlatforms);

    testWidgets('a copied day', (tester) async {
      final h = newHarness();
      await seedWindows(tester, h, [(_monday, 1080, 1260)]);
      await openEditor(tester, h);
      await tapVisible(tester, find.text('Copy to weekdays'));
      await _tapAndShow(tester, find.text('Monday').last);
      await _expectTenSeconds(tester);
    }, variant: bothPlatforms);
  });

  group('with a screen reader on', () {
    testWidgets('the bar and Undo stay, and Undo still works', (tester) async {
      _screenReader(tester);
      final db = await _openTasks(tester);
      await _delete(tester);
      await tester.pump(const Duration(minutes: 5));
      await tester.pumpAndSettle();
      expect(_undo, findsOneWidget);
      await tester.tap(_undo);
      await tester.pumpAndSettle();
      expect(await _isDeleted(tester, db), isFalse);
    }, variant: bothPlatforms);

    testWidgets('navigation still ends it', (tester) async {
      _screenReader(tester);
      final db = await _openTasks(tester);
      await _delete(tester);
      final token = _registry(tester).current;
      await goToTab(tester, 'Today');
      expect(_undo, findsNothing);
      expect(token?.isActive ?? false, isFalse);
      expect(await _isDeleted(tester, db), isTrue);
    }, variant: bothPlatforms);

    testWidgets('dismissing the bar ends it', (tester) async {
      _screenReader(tester);
      var restores = 0;
      final token = UndoToken('Task deleted', () async => restores++);
      await _host(tester, token);
      tester
          .state<ScaffoldMessengerState>(find.byType(AppScaffoldMessenger))
          .removeCurrentSnackBar(reason: SnackBarClosedReason.dismiss);
      await tester.pumpAndSettle();
      expect(_undo, findsNothing);
      expect(token.isActive, isFalse);
    }, variant: bothPlatforms);
  });

  testWidgets('announced once, with Undo as a named button, focus unmoved', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _openTasks(tester);
    await _delete(tester);
    const said = 'Task deleted. Undo available.';
    expect(spokenNodes(tester).where((n) => n.contains(said)), [said]);
    expect(
      tester.getSemantics(find.bySemanticsLabel(said)),
      isSemantics(isLiveRegion: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Undo')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    final focused = FocusManager.instance.primaryFocus?.context;
    expect(
      focused?.findAncestorWidgetOfExactType<SnackBar>(),
      isNull,
      reason: 'the bar took no focus',
    );
    handle.dispose();
  }, variant: bothPlatforms);

  for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
    testWidgets('Tab reaches Undo, it shows focus, ${key.keyLabel} uses it', (
      tester,
    ) async {
      final db = await _openTasks(tester, width: 800);
      await _delete(tester);
      bool onUndo() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<SnackBarAction>() !=
          null;
      RenderObject highlight() => Material.of(
        tester.element(
          find.descendant(of: _undo, matching: find.byType(InkWell)).first,
        ),
      ) as RenderObject;
      expect(highlight(), isNot(paints..rect()), reason: 'not focused yet');
      // No time passes between presses: the 10 seconds are not what is tested.
      Future<int> presses({bool back = false}) async {
        var n = 0;
        while (n < 80 && !onUndo()) {
          if (back) {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          n++;
        }
        return n;
      }

      await presses();
      expect(onUndo(), isTrue, reason: 'never reached by Tab');
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      // It sits at the end of the order, so backwards is the short way.
      expect(await presses(back: true), lessThan(10));
      // The ink of the focused button: its highlight fades in.
      await tester.pump(const Duration(milliseconds: 200));
      expect(highlight(), paints..rect(), reason: 'no focus highlight');
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(await _isDeleted(tester, db), isFalse);
    }, variant: bothPlatforms);
  }

  group('navigation ends it', () {
    final ways = <String, Future<void> Function(WidgetTester)>{
      'tapping the open tab again': (t) => goToTab(t, 'Tasks'),
      'a jump to a tab already built (no page pushed)': (t) async {
        GoRouter.of(t.element(find.byType(SnackBar))).goNamed('today');
        await t.pumpAndSettle();
      },
      'opening Settings': (t) async {
        unawaited(
          GoRouter.of(t.element(find.byType(SnackBar)))
              .pushNamed('tasks.settings'),
        );
        await t.pumpAndSettle();
      },
      'opening the timer': (t) async {
        unawaited(
          GoRouter.of(t.element(find.byType(SnackBar)))
              .pushNamed('tasks.timer'),
        );
        await t.pumpAndSettle();
      },
      'opening a menu sheet, even one that is closed again': (t) async {
        await t.tap(find.byTooltip('More actions for Memory quiz'));
        await t.pumpAndSettle();
        await t.tapAt(const Offset(5, 5));
        await t.pumpAndSettle();
      },
    };
    for (final MapEntry(key: name, value: go) in ways.entries) {
      testWidgets(name, (tester) async {
        await _openTasks(tester);
        // Today has been built once, so a jump there pushes nothing.
        await goToTab(tester, 'Today');
        await goToTab(tester, 'Tasks');
        await _delete(tester);
        final token = ProviderScope.containerOf(tester.element(_undo))
            .read(undoRegistryProvider)
            .current!;
        await go(tester);
        expect(token.isActive, isFalse);
        expect(_undo, findsNothing);
      }, variant: bothPlatforms);
    }

    testWidgets('leaving the page Undo is on: Back, or the iOS edge swipe', (
      tester,
    ) async {
      final h = newHarness();
      await seedWindows(tester, h, [(_monday, 1080, 1260)]);
      await openEditor(tester, h);
      await tapVisible(tester, studyChip('Monday', '18:00', '21:00'));
      await confirmDelete(tester, 'Delete study time');
      final token = ProviderScope.containerOf(tester.element(_undo))
          .read(undoRegistryProvider)
          .current!;
      if (isIos) {
        await tester.dragFrom(const Offset(5, 300), const Offset(350, 0));
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(find.text('Study times'), findsOneWidget, reason: 'on Settings');
      expect(token.isActive, isFalse);
      expect(_undo, findsNothing);
    }, variant: bothPlatforms);
  });

  group('not navigation', () {
    testWidgets('a resize or rotation, one pane and two, keeps it', (
      tester,
    ) async {
      final db = await _openTasks(tester);
      await _delete(tester);
      for (final size in const [
        Size(1200, 800),
        Size(390, 844),
        Size(844, 390),
        Size(1024, 768),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(_undo, findsOneWidget, reason: '$size');
      }
      await tester.tap(_undo);
      await tester.pumpAndSettle();
      expect(await _isDeleted(tester, db), isFalse);
    }, variant: bothPlatforms);

    for (final (away, kept) in [(5, true), (20, false)]) {
      testWidgets('$away s in the background: still there is $kept', (
        tester,
      ) async {
        final db = await _openTasks(tester);
        await _delete(tester);
        addTearDown(
          () => tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          ),
        );
        for (final s in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        await tester.pump(Duration(seconds: away));
        for (final s in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        // Not so long that the 10 seconds run out by themselves.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(_undo, kept ? findsOneWidget : findsNothing);
        if (kept) {
          await tester.tap(_undo);
          await tester.pumpAndSettle();
        }
        expect(await _isDeleted(tester, db), !kept);
      }, variant: bothPlatforms);
    }
  });

  testWidgets('a second tap restores once', (tester) async {
    var restores = 0;
    await _host(tester, UndoToken('x', () async => restores++));
    await tester.tap(_undo);
    await tester.tap(_undo);
    await tester.pumpAndSettle();
    expect(restores, 1);
  }, variant: bothPlatforms);

  testWidgets('a database that refuses the restore: code, then Undo again', (
    tester,
  ) async {
    final db = await _openTasks(tester);
    await _delete(tester);
    await asyncDb(tester, () async {
      await db.customStatement(
        'CREATE TRIGGER no_restore BEFORE UPDATE ON tasks '
        'WHEN NEW.deleted_at IS NULL BEGIN '
        "SELECT RAISE(ABORT, 'no'); END",
      );
    });
    // The row that asked is long gone; the message still comes.
    await tester.tap(_undo);
    // The failed write rolls back in real time.
    for (var i = 0; i < 3; i++) {
      await asyncDb(
        tester,
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    expect(
      find.text("Couldn't save. Nothing was changed. (SEM-DB-003)"),
      findsOneWidget,
    );
    expect(_undo, findsOneWidget);
    expect(await _isDeleted(tester, db), isTrue);

    await asyncDb(tester, () async {
      await db.customStatement('DROP TRIGGER no_restore');
    });
    await tester.tap(_undo);
    await tester.pumpAndSettle();
    expect(await _isDeleted(tester, db), isFalse);
    expect(find.text(_task), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  }, variant: bothPlatforms);

  testWidgets('the retry lasts 10 seconds too, then nothing restores', (
    tester,
  ) async {
    var calls = 0;
    final token = UndoToken('x', () async {
      calls++;
      throw const DatabaseWriteFailure();
    });
    await _host(tester, token);
    await tester.tap(_undo);
    await tester.pumpAndSettle();
    expect(_undo, findsOneWidget);
    expect(token.isActive, isTrue);
    await letSnackBarExpire(tester);
    expect(_undo, findsNothing);
    expect(token.isActive, isFalse);
    expect(calls, 1);
  }, variant: bothPlatforms);

  testWidgets('a restore that fails after navigation offers no Undo', (
    tester,
  ) async {
    late UndoRegistry registry;
    final token = UndoToken('x', () async {
      registry.expireAll();
      throw const DatabaseWriteFailure();
    });
    await _host(tester, token);
    registry = _registry(tester);
    await tester.tap(_undo);
    await tester.pumpAndSettle();
    expect(find.textContaining('SEM-DB-003'), findsOneWidget);
    expect(_undo, findsNothing);
    expect(token.isActive, isFalse);
  }, variant: bothPlatforms);

  testWidgets('after a restart there is no Undo and the delete stands', (
    tester,
  ) async {
    final raw = sqlite3.openInMemory();
    addTearDown(raw.close);
    AppDatabase open() =>
        AppDatabase(NativeDatabase.opened(raw, closeUnderlyingOnClose: false));
    final first = open();
    await tester.runAsync(() => SeedSemester.load(first));
    await _openTasks(tester, database: first);
    await _delete(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    final second = open();
    await _openTasks(tester, database: second);
    expect(_undo, findsNothing);
    expect(find.text(_task), findsNothing);
    expect(await _isDeleted(tester, second), isTrue);
  }, variant: bothPlatforms);

  for (final reader in [false, true]) {
    group('every ordering, screen reader $reader', () {
      testWidgets('closing a queued bar never touches the one in front', (
        tester,
      ) async {
        if (reader) _screenReader(tester);
        await _openTasks(tester);
        final page = tester.element(find.byType(CustomScrollView).first);
        showConfirmationSnackBar(page, 'Task saved');
        await tester.pumpAndSettle();
        await tester.tap(await _askDelete(tester));
        // The confirmation is still leaving: the Undo bar is queued.
        await tester.pump(const Duration(milliseconds: 20));
        final token = ProviderScope.containerOf(page)
            .read(undoRegistryProvider)
            .current!;
        await tester.tap(
          find.descendant(
            of: find.byType(isIos ? CupertinoTabBar : NavigationBar),
            matching: find.text('Today'),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(token.isActive, isFalse);
        expect(_undo, findsNothing);
      }, variant: bothPlatforms);

      testWidgets('navigation right after a restore that failed at once', (
        tester,
      ) async {
        if (reader) _screenReader(tester);
        final shell = await _shell(tester);
        final token = UndoToken('x', () async {
          throw const DatabaseWriteFailure();
        });
        shell.show(token);
        await tester.pumpAndSettle();
        await tester.tap(_undo);
        await tester.pump(const Duration(milliseconds: 20));
        shell.registry.expireAll();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(token.isActive, isFalse);
        expect(_undo, findsNothing);
      }, variant: bothPlatforms);

      for (final phase in ['entrance', 'exit']) {
        testWidgets('a second delete during the first bar\'s $phase', (
          tester,
        ) async {
          if (reader) _screenReader(tester);
          final shell = await _shell(tester);
          final restored = <String>[];
          UndoToken token(String name) =>
              UndoToken(name, () async => restored.add(name));
          final first = token('first'), second = token('second');
          shell.show(first);
          if (phase == 'exit') {
            await tester.pumpAndSettle();
            shell.registry.expireAll();
          }
          await tester.pump(const Duration(milliseconds: 100));
          shell.show(second);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(first.isActive, isFalse);
          expect(second.isActive, isTrue);
          expect(_undo, findsOneWidget);
          await tester.tap(_undo);
          await tester.pumpAndSettle();
          expect(restored, ['second']);
        }, variant: bothPlatforms);
      }

      testWidgets('three deletes and an expiry in the frame of showing', (
        tester,
      ) async {
        if (reader) _screenReader(tester);
        final shell = await _shell(tester);
        final tokens = [
          for (var i = 0; i < 3; i++) UndoToken('$i', () async {}),
        ];
        tokens.forEach(shell.show);
        shell.registry.expireAll();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(_undo, findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(tokens.where((t) => t.isActive), isEmpty);
      }, variant: bothPlatforms);

      testWidgets('expiry of a queued bar leaves the one in front', (
        tester,
      ) async {
        if (reader) _screenReader(tester);
        final shell = await _shell(tester);
        showConfirmationSnackBar(shell.context, 'First');
        await tester.pump();
        ScaffoldMessenger.of(shell.context)
            .showSnackBar(const SnackBar(content: Text('Second')));
        final token = UndoToken('x', () async {});
        shell.show(token);
        await tester.pump(const Duration(milliseconds: 20));
        shell.registry.expireAll();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Second'), findsOneWidget);
        expect(_undo, findsNothing);
      }, variant: bothPlatforms);
    });
  }

  group('the screen reader switched while the bar shows', () {
    testWidgets('on: the bar and the token stay', (tester) async {
      final shell = await _shell(tester);
      final token = UndoToken('x', () async {});
      shell.show(token);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      _screenReader(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(_undo, findsOneWidget);
      expect(token.isActive, isTrue);
    }, variant: bothPlatforms);

    for (final after in [3, 15]) {
      testWidgets('off $after s after showing: 10 more seconds', (
        tester,
      ) async {
        _screenReader(tester);
        final shell = await _shell(tester);
        final token = UndoToken('x', () async {});
        shell.show(token);
        await tester.pumpAndSettle();
        await tester.pump(Duration(seconds: after));
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 9900));
        expect(_undo, findsOneWidget, reason: 'at 9.9 s');
        expect(token.isActive, isTrue);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(_undo, findsNothing);
        expect(token.isActive, isFalse);
      }, variant: bothPlatforms);
    }
  });

  for (final refusal in const <Failure>[
    InvalidInputFailure([]),
    NotFoundFailure(),
  ]) {
    testWidgets('a refusal (${refusal.code}) offers no Undo again', (
      tester,
    ) async {
      final token = UndoToken('x', () async => throw refusal);
      await _host(tester, token);
      await tester.tap(_undo);
      await tester.pumpAndSettle();
      expect(find.textContaining(refusal.code), findsOneWidget);
      expect(_undo, findsNothing);
      expect(token.isActive, isFalse);
    }, variant: bothPlatforms);
  }

  testWidgets('a late failure does not take another bar away', (tester) async {
    final shell = await _shell(tester);
    shell.show(
      UndoToken('x', () async {
        shell.registry.expireAll();
        // Something else is on screen by the time the write fails.
        await Future<void>.delayed(const Duration(seconds: 1));
        throw const DatabaseWriteFailure();
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(_undo);
    await tester.pumpAndSettle();
    showConfirmationSnackBar(shell.context, 'Other');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Other'), findsOneWidget);
    // The message waits its turn.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('SEM-DB-003'), findsOneWidget);
  }, variant: bothPlatforms);
}
