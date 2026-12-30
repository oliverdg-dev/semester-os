import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/golden_comparator.dart';

/// A tap that lands on something else fails the test instead of only printing a
/// warning: the test would otherwise pass without doing what it says.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  WidgetController.hitTestWarningShouldBeFatal = true;
  goldenFileComparator = goldenComparatorFor(
    goldenFileComparator,
    Platform.environment,
  );
  await testMain();
}
