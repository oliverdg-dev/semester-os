import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Set to `1` by the CI goldens job only; everywhere else goldens are exact.
const goldenToleranceVariable = 'SEMESTEROS_GOLDEN_TOLERANCE';

/// A [LocalFileComparator] that accepts a tiny share of differing pixels.
class TolerantGoldenComparator extends LocalFileComparator {
  TolerantGoldenComparator(super.testFile);

  // 0.05%: GitHub's Mac differed from the images by at most 0.02% (104 px).
  static const limit = 0.0005;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    // A size mismatch reports a share of 1, so it never passes.
    if (result.passed || result.diffPercent <= limit) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

/// [current], or its tolerant twin when [environment] asks for one.
GoldenFileComparator goldenComparatorFor(
  GoldenFileComparator current,
  Map<String, String> environment,
) {
  if (environment[goldenToleranceVariable] != '1') return current;
  // The constructor takes a test file and keeps only its directory, so any name
  // in the current directory will do.
  final basedir = (current as LocalFileComparator).basedir;
  return TolerantGoldenComparator(basedir.resolve('any_test.dart'));
}
