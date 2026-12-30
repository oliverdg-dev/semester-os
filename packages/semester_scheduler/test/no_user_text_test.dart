import 'dart:io';

import 'package:test/test.dart';

/// The engine emits structured reason codes only; the app renders every
/// user-facing word (SCHEDULING_ALGORITHM §1). This scan fails when a library
/// file contains a string literal with letters in it, except where the
/// statement is an import/export/library directive or builds an exception or
/// assert message (those are for developers, not users).

/// A string literal found in source, with the statement text before it.
class Literal {
  Literal(this.text, this.line, this.statementPrefix);
  final String text;
  final int line;
  final String statementPrefix;
}

final _directive = RegExp(r'^\s*(import|export|part|library)\b');
final _developerMessage = RegExp(
  r'\b(throw|assert|rethrow)\b|'
  r'\b(ArgumentError|StateError|RangeError|FormatException|'
  r'UnsupportedError|UnimplementedError|AssertionError)\b',
);
final _letters = RegExp(r'[A-Za-z]{2,}');
final _simpleString = RegExp(r'''(?:'[^'\n]*'|"[^"\n]*")''');

/// Whether the literal that follows [prefix] is an argument of the last
/// `throw`/`assert`/exception-constructor in the statement, i.e. it sits inside
/// parentheses opened after that token and not yet closed. A literal that is
/// merely in the same statement (`cond ? throw X : 'Text'`,
/// `throw X('m') ? ... : 'Text'`) is user-facing.
bool _isDeveloperArgument(String prefix) {
  final matches = _developerMessage.allMatches(prefix).toList();
  if (matches.isEmpty) return false;
  final after = prefix
      .substring(matches.last.end)
      .replaceAll(_simpleString, "''");
  var depth = 0;
  for (final c in after.split('')) {
    if (c == '(') depth++;
    if (c == ')') depth--;
  }
  return depth > 0;
}

/// Finds string literals outside comments, with the text of the statement they
/// sit in up to the literal (statements end at `;`, `{` or `}`).
List<Literal> findLiterals(String source) {
  final found = <Literal>[];
  var i = 0;
  var line = 1;
  var statementStart = 0;
  void newlines(String s) => line += '\n'.allMatches(s).length;

  while (i < source.length) {
    final c = source[i];
    if (c == '/' && i + 1 < source.length && source[i + 1] == '/') {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
      continue;
    }
    if (c == '/' && i + 1 < source.length && source[i + 1] == '*') {
      final end = source.indexOf('*/', i + 2);
      final stop = end == -1 ? source.length : end + 2;
      newlines(source.substring(i, stop));
      i = stop;
      continue;
    }
    if (c == '\n') {
      line++;
      i++;
      continue;
    }
    if (c == ';' || c == '{' || c == '}') {
      statementStart = i + 1;
      i++;
      continue;
    }
    final raw =
        c == 'r' &&
        i + 1 < source.length &&
        (source[i + 1] == "'" || source[i + 1] == '"') &&
        (i == 0 || !RegExp(r'[A-Za-z0-9_$]').hasMatch(source[i - 1]));
    if (c == "'" || c == '"' || raw) {
      final start = raw ? i + 1 : i;
      final quote = source[start];
      final triple = source.startsWith(quote * 3, start);
      final open = triple ? 3 : 1;
      final bodyStart = start + open;
      var j = bodyStart;
      final body = StringBuffer();
      while (j < source.length) {
        final ch = source[j];
        if (!raw && ch == r'\') {
          j += 2;
          body.write(' ');
          continue;
        }
        if (!raw && ch == r'$') {
          // Interpolation: skip `$name` or `${...}` (with nested braces).
          if (j + 1 < source.length && source[j + 1] == '{') {
            var depth = 1;
            j += 2;
            while (j < source.length && depth > 0) {
              if (source[j] == '{') depth++;
              if (source[j] == '}') depth--;
              j++;
            }
          } else {
            j++;
            while (j < source.length &&
                RegExp(r'[A-Za-z0-9_]').hasMatch(source[j])) {
              j++;
            }
          }
          body.write(' ');
          continue;
        }
        if (source.startsWith(quote * open, j)) break;
        body.write(ch);
        j++;
      }
      final text = body.toString();
      found.add(Literal(text, line, source.substring(statementStart, i)));
      newlines(source.substring(i, (j + open).clamp(0, source.length)));
      i = j + open;
      continue;
    }
    i++;
  }
  return found;
}

/// Literals that would show text to a user.
List<String> userFacingLiterals(String source) {
  final offenders = <String>[];
  for (final literal in findLiterals(source)) {
    if (!_letters.hasMatch(literal.text)) continue;
    final prefix = literal.statementPrefix;
    if (_directive.hasMatch(prefix) || _isDeveloperArgument(prefix)) {
      continue;
    }
    offenders.add('line ${literal.line}: "${literal.text}"');
  }
  return offenders;
}

void main() {
  test('lib/ contains no user-facing string literals', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      for (final o in userFacingLiterals(entity.readAsStringSync())) {
        offenders.add('${entity.path} $o');
      }
    }
    expect(offenders, isEmpty);
  });

  group('the scanner itself', () {
    test('flags an English message in a plain statement', () {
      expect(
        userFacingLiterals("String f() => 'You have too much to do';"),
        hasLength(1),
      );
      expect(userFacingLiterals('final s = "Plan updated";'), hasLength(1));
    });

    test('flags a message in a multi-line or raw or triple-quoted literal', () {
      expect(
        userFacingLiterals("final s = '''Not enough\\ntime''';"),
        hasLength(1),
      );
      expect(userFacingLiterals("final s = r'Overdue';"), hasLength(1));
      expect(
        userFacingLiterals("final s = 'Task \${task.key} is late';"),
        hasLength(1),
      );
    });

    test('flags a message returned from a function body', () {
      expect(
        userFacingLiterals("String f() {\n  return 'Too late';\n}"),
        hasLength(1),
      );
    });

    test('allows exception and assert messages', () {
      expect(
        userFacingLiterals(
          "void f() { throw ArgumentError('must be positive'); }",
        ),
        isEmpty,
      );
      expect(
        userFacingLiterals(
          "void f(int x) { assert(x > 0, 'x must be positive'); }",
        ),
        isEmpty,
      );
      expect(
        userFacingLiterals(
          "int g() => v ?? (throw StateError('missing entry for \$v'));",
        ),
        isEmpty,
      );
      expect(
        userFacingLiterals(
          "final e = ArgumentError.value(1, 'x', 'must be 1');",
        ),
        isEmpty,
      );
    });

    test('flags a literal that only shares a statement with a throw', () {
      expect(
        userFacingLiterals(
          "String f(bool c) => c ? throw StateError('x') : 'Text';",
        ),
        hasLength(1),
      );
      expect(
        userFacingLiterals(
          "String f(bool c) => c ? 'Text' : throw StateError('x');",
        ),
        hasLength(1),
      );
      expect(
        userFacingLiterals("String f(bool c) => c ? throw X : 'Text here';"),
        hasLength(1),
      );
      expect(
        userFacingLiterals("final s = assert(ok) ? 'Shown to the user' : '';"),
        hasLength(1),
      );
      expect(
        userFacingLiterals("void f() { throw 'Plain string thrown'; }"),
        hasLength(1),
      );
    });

    test('still allows a message nested inside the exception arguments', () {
      expect(
        userFacingLiterals(
          "void f(bool c) { throw ArgumentError(c ? 'is bad' : 'is worse'); }",
        ),
        isEmpty,
      );
      expect(
        userFacingLiterals(
          "int f(int? v) => v ?? (throw StateError('missing entry for \$v'));",
        ),
        isEmpty,
      );
    });

    test('allows imports, exports and punctuation-only literals', () {
      expect(userFacingLiterals("import 'dart:io';"), isEmpty);
      expect(userFacingLiterals("export 'src/a.dart' show A;"), isEmpty);
      expect(userFacingLiterals("final s = '\$a, \$b';"), isEmpty);
      expect(userFacingLiterals("final s = '(' + ')';"), isEmpty);
      expect(
        userFacingLiterals("final p = x.toString().padLeft(2, '0');"),
        isEmpty,
      );
    });

    test('ignores text in comments', () {
      expect(
        userFacingLiterals(
          "// 'Not a literal at all'\n/* 'nor this' */\nvar a = 1;",
        ),
        isEmpty,
      );
    });

    test('an allowlisted statement does not leak into the next one', () {
      expect(
        userFacingLiterals(
          "void f() { throw StateError('ok message'); }\nfinal s = 'Leaked text';",
        ),
        hasLength(1),
      );
    });
  });
}
