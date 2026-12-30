import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Signing keys and their passwords never reach git (docs/RELEASE.md). Asks git
/// itself, so a later `!` rule that brings a file back also fails.
void main() {
  test('git ignores key.properties and keystores', () {
    for (final path in [
      'key.properties',
      'upload.jks',
      'upload.keystore',
      'android/key.properties',
      'android/app/upload.jks',
      'android/app/upload.keystore',
      'ios/upload.jks',
    ]) {
      final result = Process.runSync('git', [
        // The developer's own global ignore file must not make this pass.
        '-c', 'core.excludesFile=/dev/null',
        'check-ignore', '--quiet', '--no-index', path,
      ]);
      expect(result.exitCode, 0, reason: '$path is not ignored');
    }
  });
}
