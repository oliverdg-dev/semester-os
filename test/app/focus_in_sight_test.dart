import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/pump_app.dart';

/// The app keeps the control the keyboard is on in sight (lib/app/app.dart).
void main() {
  final both = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });

  Future<(FocusNode, ValueNotifier<bool>)> open(WidgetTester tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    final node = FocusNode();
    addTearDown(node.dispose);
    final shown = ValueNotifier(true);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(
              child: ValueListenableBuilder(
                valueListenable: shown,
                builder: (_, value, _) => Column(
                  children: [
                    const SizedBox(height: 2000),
                    if (value)
                      TextButton(
                        focusNode: node,
                        onPressed: () {},
                        child: const Text('below'),
                      ),
                    const SizedBox(height: 100),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
    await pumpApp(tester, router: router);
    return (node, shown);
  }

  testWidgets('a focused control below the window scrolls into view', (
    tester,
  ) async {
    final (node, _) = await open(tester);
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(find.text('below').hitTestable(), findsOneWidget);
  }, variant: both);

  testWidgets('a control removed by the frame that would show it', (
    tester,
  ) async {
    final (node, shown) = await open(tester);
    node.requestFocus();
    // The focus moves now; the scroll waits for the next frame, which also
    // takes the control away.
    await tester.idle();
    shown.value = false;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, variant: both);
}
