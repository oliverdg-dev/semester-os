import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/app/theme/tokens.dart';

import '../support/markdown.dart';

/// The hex colours of DESIGN.md and DESIGN_SYSTEM §2 equal
/// lib/app/theme/tokens.dart. Contrast is checked by contrast_test.dart.

/// Palette roles neither document has to name: role -> why. None today.
const _undocumented = <String, String>{};

final _hex = RegExp(r'#([0-9A-Fa-f]+)\b');

/// `#RGB`, `#RRGGBB` or CSS `#RRGGBBAA` as the ARGB value of a [Color].
int argb(String hex) {
  var h = hex.substring(1);
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  if (h.length == 6) h = '${h}FF';
  if (h.length != 8) throw FormatException('not a colour', hex);
  return int.parse(h.substring(6) + h.substring(0, 6), radix: 16);
}

/// role -> ARGB of one palette, read from the source so a new role is seen.
/// Subject colours are `subject<Name>`.
Map<String, int> _palette(String mode) {
  final source = File('lib/app/theme/tokens.dart').readAsStringSync();
  final start = source.indexOf('static const $mode = AppPalette(');
  expect(start, isNonNegative, reason: '$mode palette');
  final body = source.substring(start, source.indexOf('\n  );', start));
  final parts = body.split('subjects: [');
  final roles = {
    for (final m in RegExp(r'(\w+): Color\(0x(\w{8})\)').allMatches(parts[0]))
      m[1]!: int.parse(m[2]!, radix: 16),
  };
  final subjects = [
    for (final m in RegExp(r'Color\(0x(\w{8})\)').allMatches(parts[1]))
      int.parse(m[1]!, radix: 16),
  ];
  expect(subjects, hasLength(AppPalette.subjectNames.length));
  for (final (i, name) in AppPalette.subjectNames.indexed) {
    roles['subject$name'] = subjects[i];
  }
  final declared = RegExp(
    r'^  final Color (\w+);',
    multiLine: true,
  ).allMatches(source).map((m) => m[1]!).toSet();
  expect(declared.length, greaterThanOrEqualTo(20));
  expect(
    roles.keys.where((r) => !r.startsWith('subject')).toSet(),
    declared,
    reason: 'every role of $mode was read',
  );
  return roles;
}

String _camel(String kebab) =>
    kebab.replaceAllMapped(RegExp(r'-(\w)'), (m) => m[1]!.toUpperCase());

void _compare(Map<String, int> documented, String mode, String doc) {
  final code = _palette(mode);
  for (final MapEntry(key: role, value: value) in documented.entries) {
    expect(code, contains(role), reason: '$doc names a role tokens.dart lacks');
    expect(
      value.toRadixString(16),
      code[role]!.toRadixString(16),
      reason: '$doc, $mode $role',
    );
  }
  expect(
    {...documented.keys, ..._undocumented.keys},
    containsAll(code.keys),
    reason: '$doc must name every $mode role, or list it in _undocumented',
  );
}

void main() {
  test('hex colours are read in every written form', () {
    expect(argb('#abc'), 0xFFAABBCC);
    expect(argb('#0f766E'), 0xFF0F766E);
    expect(argb('#0F766E80'), 0x800F766E);
    for (final bad in ['#abcd', '#12345', '#1234567', '#123456789']) {
      expect(() => argb(bad), throwsFormatException, reason: bad);
    }
  });

  test('the source reading agrees with the compiled palette', () {
    expect(_palette('light')['accent'], AppPalette.light.accent.toARGB32());
    expect(
      _palette('dark')['subjectBrown'],
      AppPalette.dark.subjects.last.toARGB32(),
    );
  });

  test('DESIGN.md front matter colours equal tokens.dart', () {
    final doc = File('DESIGN.md').readAsStringSync();
    final block = RegExp(
      r'^colors:\n((?:  .*\n)+)',
      multiLine: true,
    ).firstMatch(doc);
    expect(block, isNotNull, reason: 'the colors: block');
    final light = <String, int>{};
    final dark = <String, int>{};
    for (final line in block![1]!.trimRight().split('\n')) {
      final m = RegExp(r'^  ([\w-]+): "(#\w+)"$').firstMatch(line);
      expect(m, isNotNull, reason: 'unreadable colour line: $line');
      final name = m![1]!;
      final isDark = name.startsWith('dark-');
      final role = _camel(isDark ? name.substring(5) : name);
      final map = isDark ? dark : light;
      expect(map, isNot(contains(role)), reason: '$name is listed twice');
      map[role] = argb(m[2]!);
    }
    _compare(light, 'light', 'DESIGN.md');
    _compare(dark, 'dark', 'DESIGN.md');

    for (final m in RegExp(r'\{colors\.([\w-]+)\}').allMatches(doc)) {
      expect(light, contains(_camel(m[1]!)), reason: m[0]);
    }
    expect(
      _hex.allMatches(doc.replaceFirst(block[0]!, '')).map((m) => m[0]),
      isEmpty,
      reason: 'a hex value outside colors: is not checked; name the role there',
    );
  });

  test('DESIGN_SYSTEM §2 colours equal tokens.dart', () {
    final doc = File('docs/DESIGN_SYSTEM.md').readAsStringSync();
    var checked = 0;
    // "| role (note) | #hex", "roleContainer #hex", "surface #hex /".
    final named = RegExp(
      r'\b([a-z]\w*)(?: \([^)|]*\))?(?: \|)? (#[0-9A-Fa-f]+)\b',
    );
    final subjectRow = RegExp(
      r'^\| (\d) (\w+) \| (#\w+) \|[^|]*\| (#\w+) \|',
      multiLine: true,
    );
    final subjects = markdownSection(
      doc,
      '### Subject palette (10 colors, stored as `colorIndex`)',
    );
    final rows = subjectRow.allMatches(subjects).toList();
    expect(rows, hasLength(AppPalette.subjectNames.length));
    final heads = RegExp(r'vs (#\w+)').allMatches(subjects).toList();
    expect(heads, hasLength(2), reason: 'the two "vs <surface>" headings');

    for (final (mode, heading, column) in [
      ('light', '### Light', 3),
      ('dark', '### Dark', 4),
    ]) {
      final documented = <String, int>{};
      for (final m in named.allMatches(markdownSection(doc, heading))) {
        final value = argb(m[2]!);
        expect(
          documented.putIfAbsent(m[1]!, () => value),
          value,
          reason: '$mode ${m[1]} has two values',
        );
        checked++;
      }
      for (final (i, row) in rows.indexed) {
        expect('${row[1]} ${row[2]}', '$i ${AppPalette.subjectNames[i]}');
        documented['subject${row[2]}'] = argb(row[column]!);
        checked++;
      }
      expect(
        argb(heads[column - 3][1]!),
        _palette(mode)['surface'],
        reason: '$mode subject contrast heading',
      );
      checked++;
      _compare(documented, mode, 'DESIGN_SYSTEM.md');
    }
    expect(
      _hex.allMatches(doc).length,
      checked,
      reason: 'DESIGN_SYSTEM.md has a hex value this test does not read',
    );
  });
}
