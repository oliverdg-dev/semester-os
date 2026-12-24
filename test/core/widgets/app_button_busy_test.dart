import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';
import 'package:semester_os/core/widgets/app_button.dart';

import '../../support/ui_helpers.dart';

/// A busy [AppButton] says so to a screen reader and gives keyboard focus back.
void main() {
  final busy = ValueNotifier(false);

  Future<void> pump(WidgetTester tester, {bool secondary = false}) async {
    busy.value = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: busy,
            builder: (context, working, _) {
              final onPressed = working ? null : () => busy.value = true;
              return Column(
                children: [
                  AppButton.text(label: 'Before', onPressed: () {}),
                  if (secondary)
                    AppButton.secondary(
                      label: 'Go',
                      busy: working,
                      onPressed: onPressed,
                    )
                  else
                    AppButton.filled(
                      label: 'Go',
                      busy: working,
                      onPressed: onPressed,
                    ),
                  AppButton.text(label: 'After', onPressed: () {}),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  bool focused(WidgetTester tester, String label) {
    final context = FocusManager.instance.primaryFocus?.context;
    return context != null &&
        find
            .descendant(
              of: find.widgetWithText(AppButton, label),
              matching: find.byElementPredicate((e) => e == context),
            )
            .evaluate()
            .isNotEmpty;
  }

  Future<void> tabTo(WidgetTester tester, String label) async {
    for (var i = 0; i < 8 && !focused(tester, label); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focused(tester, label), isTrue, reason: 'Tab reaches $label');
  }

  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('busy is said, live, and only while busy', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(
      tester.getSemantics(find.text('Go')),
      isSemantics(label: 'Go', isLiveRegion: false, isEnabled: true),
    );
    busy.value = true;
    await frames(tester);
    expect(
      tester.getSemantics(find.text('Go')),
      isSemantics(
        label: 'Loading\nGo',
        isLiveRegion: true,
        isButton: true,
        isEnabled: false,
      ),
    );
    busy.value = false;
    await frames(tester);
    expect(
      tester.getSemantics(find.text('Go')),
      isSemantics(label: 'Go', isLiveRegion: false),
    );
    semantics.dispose();
  }, variant: bothPlatforms);

  for (final secondary in [false, true]) {
    final kind = secondary ? 'secondary' : 'filled';

    testWidgets('a $kind button gets keyboard focus back', (tester) async {
      await pump(tester, secondary: secondary);
      await tabTo(tester, 'Before');
      await tabTo(tester, 'Go');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await frames(tester);
      expect(busy.value, isTrue);
      expect(focused(tester, 'Go'), isFalse);
      busy.value = false;
      await frames(tester);
      expect(focused(tester, 'Go'), isTrue);
    }, variant: bothPlatforms);
  }

  testWidgets('focus the student moved stays there', (tester) async {
    await pump(tester);
    await tabTo(tester, 'Go');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await frames(tester);
    await tabTo(tester, 'After');
    busy.value = false;
    await frames(tester);
    expect(focused(tester, 'After'), isTrue);
  }, variant: bothPlatforms);

  testWidgets('a button that had no focus takes none', (tester) async {
    await pump(tester);
    busy.value = true;
    await frames(tester);
    busy.value = false;
    await frames(tester);
    expect(focused(tester, 'Go'), isFalse);
  }, variant: bothPlatforms);

  // Plan generation opens its review in the frame that ends the busy state.
  testWidgets('nothing is taken from a page that opens as it ends', (
    tester,
  ) async {
    await pump(tester);
    await tabTo(tester, 'Go');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await frames(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Above')),
      ),
    );
    busy.value = false;
    await frames(tester);
    await tester.pump(const Duration(seconds: 1));
    final button = find.widgetWithText(AppButton, 'Go', skipOffstage: false);
    final context = FocusManager.instance.primaryFocus?.context;
    expect(context, isNotNull);
    expect(
      find.descendant(
        of: button,
        matching: find.byElementPredicate(
          (e) => e == context,
          skipOffstage: false,
        ),
        skipOffstage: false,
      ),
      findsNothing,
    );
  }, variant: bothPlatforms);
}
