import 'dart:convert';

import 'package:flutter/services.dart';

/// Loads every font in the bundled FontManifest (IBM Plex Sans and Material
/// icons) so golden images show real glyphs instead of the test font.
Future<void> loadAppFonts() async {
  final manifest = await rootBundle.loadString('FontManifest.json');
  for (final family in jsonDecode(manifest) as List<dynamic>) {
    final entry = family as Map<String, dynamic>;
    final loader = FontLoader(entry['family'] as String);
    for (final font in entry['fonts'] as List<dynamic>) {
      final asset = (font as Map<String, dynamic>)['asset'] as String;
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
}

/// Stands in for SF on iOS: the test font is one em per letter, far wider than
/// any real face, so a "does it fit" check needs a real one.
Future<void> loadIosStandInFont() async {
  // Display is the large navigation title.
  for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
    final loader = FontLoader(family)
      ..addFont(rootBundle.load('assets/fonts/IBMPlexSans-Regular.ttf'));
    await loader.load();
  }
}
