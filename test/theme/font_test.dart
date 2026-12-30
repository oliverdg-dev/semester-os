import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/app_theme.dart';

/// DESIGN_SYSTEM §3: IBM Plex Sans 400/500/600 is bundled, declared in
/// pubspec.yaml and used by every text style. Nothing is fetched at runtime.
void main() {
  const weights = {400: 'Regular', 500: 'Medium', 600: 'SemiBold'};

  test('the font files and the OFL licence are bundled', () {
    for (final name in weights.values) {
      final file = File('assets/fonts/IBMPlexSans-$name.ttf');
      expect(file.existsSync(), isTrue, reason: file.path);
      expect(file.lengthSync(), greaterThan(100000), reason: file.path);
    }
    expect(
      File('assets/fonts/OFL.txt').readAsStringSync(),
      contains('SIL Open Font License'),
    );
  });

  test('pubspec declares each weight under the family kAppFontFamily', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- family: $kAppFontFamily'));
    for (final MapEntry(key: weight, value: name) in weights.entries) {
      expect(
        pubspec,
        contains(
          '- asset: assets/fonts/IBMPlexSans-$name.ttf\n'
          '          weight: $weight',
        ),
      );
    }
  });

  test('every text style in both themes uses the bundled family', () {
    for (final brightness in Brightness.values) {
      final theme = buildTheme(brightness);
      final styles = [
        theme.textTheme.displayLarge,
        theme.textTheme.headlineSmall,
        theme.textTheme.titleMedium,
        theme.textTheme.bodyLarge,
        theme.textTheme.bodyMedium,
        theme.textTheme.labelLarge,
        theme.textTheme.labelSmall,
      ];
      for (final style in styles) {
        expect(style?.fontFamily, kAppFontFamily, reason: '$brightness');
      }
    }
  });

  test('numbers use tabular figures (DESIGN_SYSTEM §3)', () {
    for (final brightness in Brightness.values) {
      final styles = buildTheme(brightness).extension<AppTextStyles>()!;
      for (final style in [
        styles.numeric,
        styles.numericLarge,
        styles.timer,
        styles.dateLine,
      ]) {
        expect(
          style.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        expect(style.fontFamily, kAppFontFamily);
      }
      expect(styles.timer.fontSize, greaterThan(48));
    }
  });

  test('iOS bar titles use the system face; content stays IBM Plex Sans', () {
    final ios = buildTheme(Brightness.light, platform: TargetPlatform.iOS);
    expect(ios.appBarTheme.titleTextStyle?.fontFamily, kIosSystemFontFamily);
    expect(ios.textTheme.headlineSmall?.fontFamily, kAppFontFamily);
    final android = buildTheme(
      Brightness.light,
      platform: TargetPlatform.android,
    );
    expect(android.appBarTheme.titleTextStyle?.fontFamily, kAppFontFamily);
  });

  group('letter spacing (impeccable critique 2026-10-13)', () {
    // The Material 3 text theme merged into ThemeData carries tracking
    // tuned for Roboto: +0.5 on body large, +0.4 on body small, +0.1 on label
    // large. Measured with this very check before the fix; IBM Plex Sans is
    // set at zero.
    testWidgets('Material 3 alone would add tracking to Plex (the reason for '
        'the explicit zero)', (tester) async {
      late TextTheme resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true, fontFamily: kAppFontFamily),
          home: Builder(
            builder: (context) {
              resolved = Theme.of(context).textTheme;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(resolved.bodyLarge!.letterSpacing, 0.5);
      expect(resolved.bodySmall!.letterSpacing, 0.4);
      expect(resolved.labelLarge!.letterSpacing, 0.1);
    });

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      for (final brightness in Brightness.values) {
        testWidgets('every role resolves to zero tracking ($platform, '
            '$brightness)', (tester) async {
          late ThemeData resolved;
          await tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(brightness, platform: platform),
              home: Builder(
                builder: (context) {
                  resolved = Theme.of(context);
                  return const SizedBox();
                },
              ),
            ),
          );
          final t = resolved.textTheme;
          final extra = resolved.extension<AppTextStyles>()!;
          for (final (name, style) in {
            'displaySmall': t.displaySmall,
            'headlineSmall': t.headlineSmall,
            'titleLarge': t.titleLarge,
            'titleMedium': t.titleMedium,
            'titleSmall': t.titleSmall,
            'bodyLarge': t.bodyLarge,
            'bodyMedium': t.bodyMedium,
            'bodySmall': t.bodySmall,
            'labelLarge': t.labelLarge,
            'labelMedium': t.labelMedium,
            'labelSmall': t.labelSmall,
            'numeric': extra.numeric,
            'numericSmall': extra.numericSmall,
            'numericLarge': extra.numericLarge,
            'timer': extra.timer,
            'dateLine': extra.dateLine,
            'iosBody': extra.iosBody,
            'iosCaption': extra.iosCaption,
          }.entries.map((e) => (e.key, e.value))) {
            expect(style!.letterSpacing, 0, reason: name);
          }
        });
      }
    }
  });

  test('the new text roles: numericSmall 14 tabular, iOS body 17 and caption '
      '13 in the system face', () {
    for (final brightness in Brightness.values) {
      final extra = buildTheme(brightness).extension<AppTextStyles>()!;
      expect(extra.numericSmall.fontSize, 14);
      expect(
        extra.numericSmall.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(extra.iosBody.fontSize, 17);
      expect(extra.iosBody.fontFamily, kIosSystemFontFamily);
      expect(extra.iosBody.fontWeight, FontWeight.w400);
      expect(extra.iosCaption.fontSize, 13);
      expect(extra.iosCaption.fontFamily, kIosSystemFontFamily);
      expect(extra.iosCaption.fontWeight, FontWeight.w400);
    }
  });

  test('screens and widgets take sizes and radii from the theme tokens', () {
    final offenders = <String>[];
    for (final dir in [
      'lib/core/widgets',
      'lib/features/tasks/presentation',
      'lib/features/settings/presentation',
      'lib/features/subjects/presentation',
      'lib/features/dashboard/presentation',
    ]) {
      for (final file in Directory(dir).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (RegExp(r'fontSize:\s*\d').hasMatch(line) ||
              line.contains('Radius.circular(') ||
              line.contains('BorderRadius.circular(')) {
            offenders.add('${file.path}:${i + 1}: ${line.trim()}');
          }
        }
      }
    }
    expect(offenders, isEmpty, reason: 'use AppTextStyles and Radii tokens');
  });
}
