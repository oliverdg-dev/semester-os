import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Android release build must not log the names or document paths of the
/// student's backup files (flutter_file_dialog does, at debug level and in the
/// exceptions it hands to Log.e). android/app/proguard-rules.pro removes those
/// calls, and only takes effect while R8 shrinks and optimizes the release.
///
/// This reads the configuration as text. Whether R8 obeyed it shows only in the
/// dex of a release build (docs/RELEASE.md).
void main() {
  // Without comments, so that a commented-out line does not count.
  String read(String path, String comment) =>
      File(path).readAsStringSync().replaceAll(RegExp('$comment.*'), '');

  test('the rules remove debug, verbose and exception log calls', () {
    final rules = read('android/app/proguard-rules.pro', '#');
    final block = RegExp(
      r'-assumenosideeffects\s+class\s+android\.util\.Log\s*\{([^}]*)\}',
    ).firstMatch(rules);
    expect(block, isNotNull);
    final methods = block!
        .group(1)!
        .split(';')
        .map((m) => m.trim())
        .where((m) => m.isNotEmpty);
    expect(methods, [
      'public static int v(...)',
      'public static int d(...)',
      'public static int e(java.lang.String, java.lang.String, '
          'java.lang.Throwable)',
    ]);
    expect(rules, isNot(contains('-dontoptimize')));
  });

  test('the Flutter Gradle plugin still adds the rules to release', () {
    // Nothing in the project names the file: the plugin adds it by its path.
    expect(
      read('android/app/build.gradle.kts', '//'),
      contains('id("dev.flutter.flutter-gradle-plugin")'),
    );
    final plugin = File(
      '${Platform.environment['FLUTTER_ROOT']}/packages/flutter_tools/gradle/'
      'src/main/kotlin/FlutterPlugin.kt',
    ).readAsStringSync();
    expect(plugin, contains('releaseBuildType.isMinifyEnabled = true'));
    expect(plugin, contains('"proguard-android-optimize.txt"'));
    expect(plugin, contains(r'"${project.projectDir}/proguard-rules.pro"'));
  });

  test('nothing turns shrinking or optimization off', () {
    final gradle = read('android/app/build.gradle.kts', '//');
    // A debuggable build is not optimized, so its log calls stay.
    expect(
      gradle,
      isNot(matches(RegExp(r'\b(isMinifyEnabled|isDebuggable)\b'))),
    );
    for (final off in [
      'proguard-android.txt',
      'setProguardFiles',
      'proguardFiles.clear',
    ]) {
      expect(gradle, isNot(contains(off)));
    }
    expect(
      read('android/gradle.properties', '#'),
      isNot(matches(RegExp(r'^\s*shrink\s*=\s*false', multiLine: true))),
    );
  });
}
