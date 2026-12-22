import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// A tap that lands on something else fails the test instead of only printing a
/// warning: the test would otherwise pass without doing what it says.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  WidgetController.hitTestWarningShouldBeFatal = true;
  await testMain();
}
