import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/bootstrap.dart';

/// App start clears the copy of the data an earlier save dialog left behind.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<void> start({required String support, String? temp}) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') return support;
      if (temp != null) return temp;
      throw PlatformException(code: 'no temporary directory');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final onError = FlutterError.onError;
    final platformError = PlatformDispatcher.instance.onError;
    try {
      final host = await bootstrap() as AppHost;
      await host.initial.db!.close();
    } finally {
      FlutterError.onError = onError;
      PlatformDispatcher.instance.onError = platformError;
    }
  }

  Directory make(String name) {
    final dir = Directory.systemTemp.createTempSync(name);
    addTearDown(() => dir.deleteSync(recursive: true));
    return dir;
  }

  test('a leftover copy is gone after the start', () async {
    final temp = make('semesteros_start_temp');
    final left = File('${temp.path}/semesteros-backup-old.json7')
      ..writeAsStringSync('data');
    await start(support: make('semesteros_start').path, temp: temp.path);
    for (var i = 0; i < 100 && left.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(left.existsSync(), isFalse);
  });

  test('the app starts when there is no temporary directory', () async {
    await start(support: make('semesteros_start').path);
  });
}
