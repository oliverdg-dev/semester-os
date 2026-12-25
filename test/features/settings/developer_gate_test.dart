import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// "Unreachable in non-debug configuration." `kDebugMode` is a constant, true
/// in every test, so this only guards the source against the easy mistakes: a
/// new importer, an export, an unguarded or loosely guarded use. It is a text
/// scan, not a parser. The proof is searching a release binary for the menu's
/// strings and seed titles.

/// Declared in these files, so their own mentions are not uses.
const _own = [
  'lib/core/dev/dev_tools.dart',
  'lib/core/dev/seed_semester.dart',
  'lib/features/settings/presentation/developer_screen.dart',
];

final _uses = RegExp(
  r'\b(DeveloperScreen|DeveloperCopy|developerHere|Routes\.developer|'
  r'SeedSemester|devHostProvider|DevHost|hasUserData|dumpDatabase|'
  r'devClockOffset)\b',
);

/// Who may import the menu's files. Nothing may export them.
const _importers = {
  'dev_tools.dart': [
    'lib/app/app.dart',
    'lib/app/bootstrap.dart',
    'lib/features/settings/presentation/developer_screen.dart',
  ],
  'developer_screen.dart': [
    'lib/app/router.dart',
    'lib/features/settings/presentation/settings_screen.dart',
  ],
  'seed_semester.dart': ['lib/app/bootstrap.dart'],
};

List<String> _badDirectives(String path, String source) => [
  for (final d in RegExp(
    r'^(import|export)\s[^;]*;',
    multiLine: true,
  ).allMatches(source))
    for (final MapEntry(key: file, value: allowed) in _importers.entries)
      if (d[0]!.contains(file) && (d[1] == 'export' || !allowed.contains(path)))
        '$path: ${d[1]} $file',
];

/// Imports and whole-line comments blanked, offsets kept. A trailing comment
/// stays: cutting at any `//` would also cut what follows one in a string.
String _code(String source) => source.replaceAllMapped(
  RegExp(r'^[ \t]*//[^\n]*|^import [^;]*;', multiLine: true),
  (m) => ' ' * m[0]!.length,
);

/// The only accepted guard: `kDebugMode`, alone or followed by `&&` terms with
/// no `||` and no parentheses.
final _guard = RegExp(r'if \(kDebugMode( && [^()|]*)?\)');

/// The stretches of [code] that a release build drops: what follows a guard up
/// to the end of that element, statement or block, and never past an `else`.
List<(int, int)> _guarded(String code) {
  final spans = <(int, int)>[];
  for (final guard in _guard.allMatches(code)) {
    var depth = 0;
    var i = guard.start;
    for (; i < code.length; i++) {
      final c = code[i];
      if ('([{'.contains(c)) depth++;
      if (')]}'.contains(c)) {
        depth--;
        if (depth < 0 || (depth == 0 && c == '}')) break;
      }
      if (depth == 0 && (c == ',' || c == ';')) break;
    }
    final otherwise = code
        .substring(guard.start, i)
        .indexOf(RegExp(r'\belse\b'));
    spans.add((guard.start, otherwise < 0 ? i : guard.start + otherwise));
  }
  return spans;
}

List<String> _ungated(String path, String source) {
  var code = _code(source);
  // The one ternary form in use, with nothing joined to its condition.
  code = code.replaceAll(
    RegExp(
      r'(?<=[:=]\s*)kDebugMode\s*\?\s*ref\.read\(devHostProvider\)\?\.notice\s*:',
    ),
    '',
  );
  // The route names are declarations; unreferenced, they are dropped.
  code = code.replaceAll(RegExp(r'static String developer\w*\('), '(');
  final spans = _guarded(code);
  return [
    for (final use in _uses.allMatches(code))
      if (!spans.any((s) => use.start > s.$1 && use.start < s.$2))
        '$path: ${use[0]}',
  ];
}

void main() {
  test('every use of the Developer menu is behind kDebugMode', () {
    final ungated = <String>[];
    var uses = 0;
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      ungated.addAll(_badDirectives(file.path, source));
      if (_own.contains(file.path) || file.path.endsWith('.g.dart')) continue;
      uses += _uses.allMatches(_code(source)).length;
      ungated.addAll(_ungated(file.path, source));
    }
    expect(ungated, isEmpty);
    expect(uses, greaterThan(5), reason: 'the scan looked at nothing');
  });

  test('the check itself sees an unguarded use', () {
    for (final planted in [
      'final x = [DeveloperScreen()];',
      'if (kDebugMode) a(); DeveloperScreen();',
      'x = [if (kDebugMode) 1, DeveloperScreen()];',
      'if (kDebugMode || flag) { SeedSemester.load(db); }',
      'if (kDebugMode && seed) { a(); } SeedSemester.load(db);',
      'if (kDebugMode && a || flag) { SeedSemester.load(db); }',
      'x = [if (kDebugMode) a else DeveloperScreen()];',
      'if (kDebugMode) { a(); } else { SeedSemester.load(db); }',
      "final u = 'https://x'; DeveloperScreen();",
      'final o = devClockOffset(c, now, zone);',
      'x = flag || kDebugMode ? ref.read(devHostProvider)?.notice : null;',
    ]) {
      expect(_ungated('planted', planted), isNotEmpty, reason: planted);
    }
  });

  test('the check itself sees a new importer and an export', () {
    expect(
      _badDirectives('lib/x.dart', "import '../core/dev/dev_tools.dart';"),
      isNotEmpty,
    );
    expect(
      _badDirectives(
        'lib/app/bootstrap.dart',
        "export '../core/dev/dev_tools.dart'\n    show DevHost;",
      ),
      isNotEmpty,
    );
  });

  test('only the guarded files and the menu know the developer path', () {
    final holders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            file.readAsStringSync().contains("'developer'"))
          file.path,
    ];
    expect(holders, ['lib/app/router.dart']);
  });

  test('no platform manifest declares a deep link into the app', () {
    for (final path in [
      'android/app/src/main/AndroidManifest.xml',
      'ios/Runner/Info.plist',
    ]) {
      final text = File(path).readAsStringSync();
      expect(text, isNot(contains('android:scheme')), reason: path);
      expect(text, isNot(contains('CFBundleURLTypes')), reason: path);
    }
  });
}
