import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/recovery_app.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_format.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/widgets/grouped_list.dart';

import '../support/pump_app.dart';

/// The recovery screen (UX_FLOWS §11): what it offers, that every visible
/// control works, and that it never shows file content.
void main() {
  final platforms = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });

  const restore = 'Restore from a backup';
  const startFresh = 'Start fresh';
  const showDetails = 'Show details';

  Future<void> pumpRecovery(
    WidgetTester tester, {
    Failure failure = const DatabaseCorruptFailure(),
    bool canRestore = true,
    DateTime? backupTime,
    Future<void> Function()? onRestore,
    Future<void> Function()? onStartFresh,
    double width = 400,
    double height = 900,
  }) async {
    setWindowSize(tester, width, height);
    await tester.pumpWidget(
      RecoveryApp(
        failure: failure,
        canRestore: canRestore,
        backupTime: backupTime,
        onRestore: onRestore ?? () async {},
        onStartFresh: onStartFresh ?? () async {},
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the message and all three options when a backup exists', (
    tester,
  ) async {
    await pumpRecovery(tester);
    expect(
      find.text("SemesterOS couldn't open your data safely."),
      findsOneWidget,
    );
    expect(find.text(restore), findsOneWidget);
    expect(find.text(startFresh), findsOneWidget);
    expect(
      find.text('Your current data stays saved as a file; nothing is deleted.'),
      findsOneWidget,
    );
    expect(find.text(showDetails), findsOneWidget);
  }, variant: platforms);

  testWidgets('Restore is absent when there is no usable backup', (
    tester,
  ) async {
    await pumpRecovery(tester, canRestore: false);
    expect(find.text(restore), findsNothing);
    expect(find.text(startFresh), findsOneWidget);
    expect(find.text(showDetails), findsOneWidget);
  }, variant: platforms);

  testWidgets(
    'Restore is absent when canRestore is true but no action is wired',
    (tester) async {
      setWindowSize(tester, 400);
      await tester.pumpWidget(
        const RecoveryApp(failure: DatabaseCorruptFailure(), canRestore: true),
      );
      await tester.pumpAndSettle();
      expect(find.text(restore), findsNothing);
      expect(find.text(startFresh), findsNothing, reason: 'no action, no row');
      expect(find.text(showDetails), findsOneWidget);
    },
    variant: platforms,
  );

  testWidgets(
    'the error code appears only after Show details, and hides again',
    (tester) async {
      await pumpRecovery(tester);
      expect(find.textContaining('SEM-DB-001'), findsNothing);

      await tester.tap(find.text(showDetails));
      await tester.pumpAndSettle();
      expect(find.text('Error code SEM-DB-001'), findsOneWidget);
      expect(find.text('Hide details'), findsOneWidget);

      await tester.tap(find.text('Hide details'));
      await tester.pumpAndSettle();
      expect(find.textContaining('SEM-DB-001'), findsNothing);
      expect(find.text(showDetails), findsOneWidget);
    },
    variant: platforms,
  );

  testWidgets('details hold the code and nothing else (no file content)', (
    tester,
  ) async {
    await pumpRecovery(tester);
    final before = _visibleTexts(tester);
    await tester.tap(find.text(showDetails));
    await tester.pumpAndSettle();
    final added = _visibleTexts(tester)
        .where((t) => !before.contains(t))
        .toList();
    expect(added, ['Hide details', 'Error code SEM-DB-001']);
  }, variant: platforms);

  testWidgets(
    'a newer-version failure explains itself and shows its own code',
    (tester) async {
      await pumpRecovery(
        tester,
        failure: const DatabaseTooNewFailure(found: 3, supported: 1),
      );
      expect(
        find.text('This data was made by a newer version of SemesterOS.'),
        findsOneWidget,
      );
      expect(find.textContaining('Update SemesterOS'), findsOneWidget);
      await tester.tap(find.text(showDetails));
      await tester.pumpAndSettle();
      expect(find.text('Error code SEM-DB-002'), findsOneWidget);
      expect(find.textContaining('3'), findsNothing, reason: 'no version dump');
    },
    variant: platforms,
  );

  testWidgets('a runtime failure shows SEM-DB-004 in details', (tester) async {
    await pumpRecovery(tester, failure: const DatabaseRuntimeCorruptFailure());
    expect(
      find.text("SemesterOS couldn't read your data safely."),
      findsOneWidget,
    );
    await tester.tap(find.text(showDetails));
    await tester.pumpAndSettle();
    expect(find.text('Error code SEM-DB-004'), findsOneWidget);
  }, variant: platforms);

  const undated = 'Use the backup saved on this device.';
  String dated(String day) => 'Use the backup saved on this device on $day.';

  testWidgets('Restore says when the backup was made, also to a screen '
      'reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await withClock(Clock.fixed(DateTime(2026, 12, 23)), () async {
      await pumpRecovery(tester, backupTime: DateTime(2026, 10, 16, 14, 30));
    });
    expect(find.text(dated('Fri 16 Oct')), findsOneWidget);
    expect(find.text(undated), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(r'Restore from a backup[\s\S]*Fri 16 Oct')),
      findsOneWidget,
    );
    semantics.dispose();
  }, variant: platforms);

  testWidgets('a backup from another year names the year', (tester) async {
    await withClock(Clock.fixed(DateTime(2026, 1, 2)), () async {
      await pumpRecovery(tester, backupTime: DateTime(2025, 12, 31, 23, 59));
    });
    expect(find.text(dated('Wed 31 Dec 2025')), findsOneWidget);
  }, variant: platforms);

  testWidgets('the date is the one in the device zone', (tester) async {
    // An instant whose UTC date differs from the local one wherever the
    // offset is not zero.
    final east = !DateTime(2026, 10, 16).timeZoneOffset.isNegative;
    final at = DateTime.utc(2026, 10, 16, east ? 23 : 0, east ? 59 : 1);
    final local = at.toLocal();
    await withClock(Clock.fixed(DateTime(2026, 12, 23)), () async {
      await pumpRecovery(tester, backupTime: at);
    });
    final day = formatCivilDate(CivilDate(local.year, local.month, local.day));
    expect(find.text(dated(day)), findsOneWidget);
  }, variant: platforms);

  testWidgets('an unknown date keeps the undated text', (tester) async {
    await pumpRecovery(tester);
    expect(find.text(undated), findsOneWidget);
  }, variant: platforms);

  testWidgets('each button calls its own action exactly once', (tester) async {
    var restored = 0;
    var fresh = 0;
    await pumpRecovery(
      tester,
      onRestore: () async => restored++,
      onStartFresh: () async => fresh++,
    );
    await tester.tap(find.text(restore));
    await tester.pumpAndSettle();
    expect((restored, fresh), (1, 0));
    await tester.tap(find.text(startFresh));
    await tester.pumpAndSettle();
    expect((restored, fresh), (1, 1));
  }, variant: platforms);

  testWidgets('buttons are disabled while an action runs (no double tap)', (
    tester,
  ) async {
    final gate = Completer<void>();
    var fresh = 0;
    await pumpRecovery(
      tester,
      onStartFresh: () {
        fresh++;
        return gate.future;
      },
    );
    await tester.tap(find.text(startFresh));
    await tester.pump();
    await tester.tap(find.text(startFresh));
    await tester.tap(find.text(restore));
    await tester.pump();
    expect(fresh, 1);
    gate.complete();
    await tester.pumpAndSettle();
  }, variant: platforms);

  testWidgets('a failed action shows SEM-DB-005 and the buttons work again', (
    tester,
  ) async {
    var attempts = 0;
    await pumpRecovery(
      tester,
      onStartFresh: () async {
        attempts++;
        if (attempts == 1) throw const FileSystemExceptionStub();
      },
    );
    await tester.tap(find.text(startFresh));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Couldn't finish. Your files are still on this device. Error code SEM-DB-005",
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Stub'),
      findsNothing,
      reason: 'no raw error text',
    );

    await tester.tap(find.text(startFresh));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.textContaining('SEM-DB-005'), findsNothing, reason: 'cleared');
  }, variant: platforms);

  group('platform controls (BD6)', () {
    testWidgets('Android uses a Material app bar and list tiles', (
      tester,
    ) async {
      await pumpRecovery(tester);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(ListTile), findsNWidgets(3));
      expect(find.byType(CupertinoNavigationBar), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('iOS uses a Cupertino navigation bar and grouped list', (
      tester,
    ) async {
      await pumpRecovery(tester);
      expect(find.byType(CupertinoNavigationBar), findsOneWidget);
      expect(find.byType(GroupedSection), findsOneWidget);
      expect(find.byType(GroupedRow), findsNWidgets(3));
      expect(find.byType(AppBar), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('large text and small windows', () {
    for (final (w, h) in [(360.0, 640.0), (667.0, 375.0), (852.0, 393.0)]) {
      testWidgets('2x text at $w x $h scrolls without overflow', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpRecovery(
          tester,
          width: w,
          height: h,
          backupTime: DateTime(2025, 9, 30),
        );
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(ListView), const Offset(0, -800));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(showDetails), findsOneWidget);
      }, variant: platforms);
    }
  });

  testWidgets('a failed upgrade offers Try again, which retries, and no '
      'Restore', (tester) async {
    setWindowSize(tester, 400);
    var tries = 0;
    await tester.pumpWidget(
      RecoveryApp(
        failure: const DatabaseUpgradeFailure(),
        onRestore: () async {},
        onStartFresh: () async {},
        onRetry: () async => tries++,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't update your data. It is safe and unchanged."),
      findsOneWidget,
    );
    expect(find.text('You can try again now.'), findsOneWidget);
    expect(find.textContaining('space'), findsNothing);
    expect(find.text(restore), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(tries, 1);
    await tester.tap(find.text(showDetails));
    await tester.pumpAndSettle();
    expect(find.textContaining('SEM-DB-006'), findsOneWidget);
  }, variant: platforms);

  testWidgets('a full disk is named', (tester) async {
    setWindowSize(tester, 400);
    await tester.pumpWidget(
      const RecoveryApp(failure: DatabaseUpgradeFailure(diskFull: true)),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Your device is out of storage. Free up some space, then try again.',
      ),
      findsOneWidget,
    );
  }, variant: platforms);

  testWidgets('Try again is only for a failed upgrade', (tester) async {
    setWindowSize(tester, 400);
    await tester.pumpWidget(
      RecoveryApp(
        failure: const DatabaseCorruptFailure(),
        onRetry: () async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsNothing);
  }, variant: platforms);
}

/// An exception whose text must never reach the screen.
class FileSystemExceptionStub implements Exception {
  const FileSystemExceptionStub();
  @override
  String toString() => 'FileSystemExceptionStub: /secret/path/Thesis.db';
}

List<String> _visibleTexts(WidgetTester tester) => [
  for (final w in tester.widgetList<Text>(find.byType(Text)))
    if (w.data != null) w.data!,
  for (final w in tester.widgetList<SelectableText>(
    find.byType(SelectableText),
  ))
    if (w.data != null) w.data!,
];
