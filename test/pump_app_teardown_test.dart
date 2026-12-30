import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/pump_app.dart';

/// A failed golden records its error inside `runAsync` and the test carries on.
/// The framework then leaves the app mounted, so `pumpApp` must unmount it
/// before closing the database, or the test hangs.
void main() {
  testWidgets(
    'a test that fails with the app mounted still ends',
    (tester) async {
      // Keeps the expected error from failing this test, so that it passes
      // exactly when its teardowns finish.
      final reported = <Object>[];
      final report = reportTestException;
      reportTestException = (details, _) => reported.add(details.exception);
      // Registered first, so it runs after the teardowns of pumpApp.
      addTearDown(() {
        reportTestException = report;
        // The message too: a missed tap above is a FlutterError as well.
        expect((reported.single as FlutterError).message, 'golden');
      });

      await pumpApp(tester);
      // The page whose failed golden hung: it leaves streams that
      // never finish closing while the app is mounted.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Backup'));
      await tester.pumpAndSettle();
      await tester.runAsync<void>(() async => throw FlutterError('golden'));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    timeout: const Timeout(Duration(seconds: 20)),
  );
}
