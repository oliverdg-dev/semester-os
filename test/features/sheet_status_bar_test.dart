import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/widgets/adaptive_dialogs.dart';
import 'package:semester_os/features/sessions/presentation/session_sheets.dart';
import 'package:semester_os/features/tasks/presentation/quick_add_sheet.dart';

import '../support/pump_app.dart';
import '../support/ui_helpers.dart';

/// An Android sheet that fills a short window stops under the status bar: its
/// controls are not drawn, or out of reach, beneath the clock.
void main() {
  const status = 24.0;

  void shortWindow(WidgetTester tester) {
    setWindowSize(tester, 568, 320);
    tester.view.padding = const FakeViewPadding(top: status, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: status, bottom: 24);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  final sheets = <String, void Function(BuildContext)>{
    'an action list': (context) => unawaited(
      showActionList<int>(
        context,
        title: 'Title',
        actions: [
          for (var i = 0; i < 12; i++)
            AdaptiveAction(label: 'Row $i', value: i),
        ],
      ),
    ),
    'the Complete sheet': (context) => unawaited(
      showCompleteSheet(
        context,
        taskTitle: 'A long task name that takes several lines ' * 4,
        prefillMinutes: 25,
        onSave: (_) async {},
      ),
    ),
  };
  for (final MapEntry(key: name, value: show) in sheets.entries) {
    testWidgets('$name stays under the status bar', (tester) async {
      shortWindow(tester);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildTheme(
              Brightness.light,
              platform: defaultTargetPlatform,
            ),
            home: const Scaffold(body: Text('home')),
          ),
        ),
      );
      show(tester.element(find.text('home')));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(BottomSheet)).top, status);
      expect(tester.takeException(), isNull);
    });
  }

  for (final keyboard in [0.0, 200.0]) {
    testWidgets('quick add stays under the status bar, keyboard $keyboard', (
      tester,
    ) async {
      await pumpApp(tester, database: await testDatabase(tester));
      shortWindow(tester);
      await tester.pumpAndSettle();
      await openQuickAdd(tester);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      final sheet = tester.getRect(find.byType(BottomSheet));
      expect(sheet.top, greaterThanOrEqualTo(status));
      expect(find.byType(QuickAddForm), findsOneWidget);
      expect(find.text('Save').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
