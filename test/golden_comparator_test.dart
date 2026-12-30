import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_comparator.dart';

/// A white PNG whose first [black] pixels are black.
Future<Uint8List> png({
  int black = 0,
  int width = 100,
  int height = 200,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final paint = ui.Paint()..isAntiAlias = false;
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    paint..color = const ui.Color(0xFFFFFFFF),
  );
  paint.color = const ui.Color(0xFF000000);
  for (var i = 0; i < black; i++) {
    canvas.drawRect(ui.Rect.fromLTWH(i.toDouble(), 0, 1, 1), paint);
  }
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  // 10 of the 20 000 pixels are exactly the limit.
  const atLimit = 10;
  final golden = Uri.parse('a.png');
  const on = {goldenToleranceVariable: '1'};
  late Directory dir;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('golden_comparator');
    File('${dir.path}/a.png').writeAsBytesSync(await png());
  });
  tearDown(() => dir.deleteSync(recursive: true));

  GoldenFileComparator comparator(Map<String, String> environment) =>
      goldenComparatorFor(
        LocalFileComparator(dir.uri.resolve('some_test.dart')),
        environment,
      );

  Matcher failsWith(String text) => throwsA(
    isA<FlutterError>().having((e) => e.message, 'message', contains(text)),
  );

  test('the config installs the tolerant comparator only when asked', () {
    final asked = Platform.environment[goldenToleranceVariable] == '1';
    expect(
      goldenFileComparator.runtimeType,
      asked ? TolerantGoldenComparator : LocalFileComparator,
    );
  });

  test('identical images pass', () async {
    expect(await comparator(on).compare(await png(), golden), isTrue);
  });

  test('a difference of exactly the limit passes', () async {
    expect(atLimit / 20000, TolerantGoldenComparator.limit);
    final image = await png(black: atLimit);
    expect(await comparator(on).compare(image, golden), isTrue);
    expect(Directory('${dir.path}/failures').existsSync(), isFalse);
  });

  test('one pixel over the limit fails and writes the diffs', () async {
    final image = await png(black: atLimit + 1);
    await expectLater(
      comparator(on).compare(image, golden),
      failsWith('11px diff detected'),
    );
    expect(
      File('${dir.path}/failures/a_isolatedDiff.png').existsSync(),
      isTrue,
    );
    expect(File('${dir.path}/failures/a_testImage.png').existsSync(), isTrue);
  });

  test('a different size fails', () async {
    await expectLater(
      comparator(on).compare(await png(height: 201), golden),
      failsWith('image sizes do not match'),
    );
  });

  test('a missing file fails', () async {
    await expectLater(
      comparator(on).compare(await png(), Uri.parse('missing.png')),
      throwsA(isA<TestFailure>()),
    );
  });

  test('switched off, one differing pixel fails', () async {
    for (final environment in [
      <String, String>{},
      {'CI': 'true'},
      {goldenToleranceVariable: '0'},
    ]) {
      await expectLater(
        comparator(environment).compare(await png(black: 1), golden),
        failsWith('1px diff detected'),
      );
    }
  });

  test('update writes next to the test file', () async {
    final image = await png(black: 1);
    await comparator(on).update(Uri.parse('b.png'), image);
    expect(File('${dir.path}/b.png').readAsBytesSync(), image);
  });
}
