import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Commands and paths in README.md, CONTRIBUTING.md and docs/RELEASE.md exist,
/// and relative links in them and in docs/*.md resolve. Nothing is run or fetched.

const _shells = {'bash', 'sh', 'shell', 'zsh', 'console'};

/// Not part of this repository; `use` is `fvm use <version>`.
const _otherTools = {'use', 'git', 'keytool', 'mkdir'};

/// Allowed `flutter` / `dart` subcommands.
const _subcommands = {
  'flutter': {
    '--version',
    'analyze',
    'build',
    'clean',
    'devices',
    'doctor',
    'pub',
    'run',
    'test',
  },
  'dart': {'analyze', 'format', 'pub', 'run', 'test'},
};
const _buildTargets = {'apk', 'appbundle', 'ios', 'ipa'};
const _pubCommands = {
  'add',
  'deps',
  'get',
  'outdated',
  'remove',
  'run',
  'upgrade',
};

final _fence = RegExp(
  r'^[ \t]*(`{3,}|~{3,})(?![`~])[ \t]*([\w-]*)[^\n]*\n([\s\S]*?)'
  r'^[ \t]*\1[`~]*[ \t]*$',
  multiLine: true,
);

/// An unlabelled block that runs a repository script is a shell block too.
final _scriptLine = RegExp(r'^[ \t]*(\$[ \t]+)?\./tool/', multiLine: true);

/// The fenced shell blocks of [doc], each as its simple commands: comments,
/// prompts, redirects and line continuations removed. In a `console` block only
/// prompt lines are commands.
List<List<String>> shellBlocks(String doc) {
  final blocks = <List<String>>[];
  for (final block in _fence.allMatches(doc)) {
    final language = block[2]!.toLowerCase();
    if (!_shells.contains(language) &&
        !(language.isEmpty && _scriptLine.hasMatch(block[3]!))) {
      continue;
    }
    final commands = <String>[];
    final body = block[3]!.replaceAll(RegExp(r'\\\r?\n\s*'), ' ');
    for (var line in body.split('\n')) {
      line = line.trim();
      final prompt = RegExp(r'^[$%>]\s+').firstMatch(line);
      if (language == 'console' && prompt == null) continue;
      line = line
          .substring(prompt?.end ?? 0)
          .replaceFirst(RegExp(r'(^|\s)#.*$'), '')
          .replaceAll(RegExp(r'(^|\s)[0-9&]?>>?\s*(&\d|[^\s;&|]+)'), '');
      commands.addAll(
        line
            .split(RegExp(r'&&|\|\||;|\|'))
            .map((c) => c.trim().replaceAll(RegExp(r'\s+'), ' '))
            .where((c) => c.isNotEmpty),
      );
    }
    blocks.add(commands);
  }
  return blocks;
}

bool _exists(String path) =>
    FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

/// Why [command], run in [dir] (empty or ending in `/`), cannot work in this
/// repository, or null.
String? commandProblem(String command, [String dir = '']) {
  final words = command.split(RegExp(r'\s+'))
    ..removeWhere((w) => RegExp(r'^[A-Z_][A-Z0-9_]*=').hasMatch(w));
  if (words.firstOrNull == 'fvm') words.removeAt(0);
  if (words.isEmpty) return null; // only `NAME=value`
  final program = words.first;
  final args = words.skip(1).toList();
  if (_otherTools.contains(program)) return null;
  // A tool of the Android SDK, such as "$ANDROID_HOME/.../apksigner".
  if (program.contains(r'$')) return null;
  if (program == 'cd') {
    final target = args.firstOrNull ?? '';
    if (target.contains('<') || Directory('$dir$target').existsSync()) {
      return null;
    }
    return 'no directory $dir$target';
  }
  if (program == 'bash') {
    final script = args.where((a) => !a.startsWith('-')).firstOrNull;
    return script != null && File('$dir$script').existsSync()
        ? null
        : 'no script in "$command"';
  }
  if (program.contains('/')) {
    final file = File('$dir$program');
    if (!file.existsSync()) return 'no script $dir$program';
    if (file.statSync().mode & 0x49 == 0) return '$program is not executable';
  } else if (_subcommands[program] case final allowed?) {
    final sub = args.firstOrNull;
    final next = args.elementAtOrNull(1);
    if (!allowed.contains(sub)) return 'unknown "$program $sub"';
    if (sub == 'build' && !_buildTargets.contains(next)) {
      return 'unknown build target in "$command"';
    }
    if (sub == 'pub' && !_pubCommands.contains(next)) {
      return 'unknown "$program pub $next"';
    }
  } else {
    return '"$program" is not on the allow-list';
  }
  for (final a in args) {
    if (a.startsWith('-') || a.contains('<')) continue;
    if (!a.contains('/') && !a.endsWith('.dart')) continue;
    if (!_exists('$dir$a')) return 'no file $dir$a';
  }
  return null;
}

/// The problems of one shell block; a `cd` moves the commands after it.
List<String> blockProblems(List<String> commands) {
  final problems = <String>[];
  var dir = '';
  for (final (i, command) in commands.indexed) {
    // The one `cd` into a folder that does not exist yet: it is the clone, so
    // later commands still run at the repository root.
    if (command == 'cd semester-os' &&
        i > 0 &&
        commands[i - 1] == 'git clone <url>') {
      continue;
    }
    final problem = commandProblem(command, dir);
    if (problem != null) {
      problems.add(problem);
    } else if (command.startsWith('cd ') && !command.contains('<')) {
      dir = '$dir${command.split(' ')[1]}/';
    }
  }
  return problems;
}

/// Repository paths written as inline code, such as `tool/gen.sh`.
List<String> inlinePaths(String doc) => [
  for (final m in RegExp(r'`([^`\n]+)`').allMatches(doc.replaceAll(_fence, '')))
    if (RegExp(
      r'^(\./)?(tool|packages|lib|test|docs|assets|drift_schemas|android|ios|'
      r'\.github|\.claude)/[^\s<*{]*(\s|$)',
    ).hasMatch(m[1]!))
      m[1]!.split(' ').first,
];

/// Link and image targets of [markdown], without code blocks and code spans.
List<String> linkTargets(String markdown) {
  final text = markdown
      .replaceAll(_fence, '')
      .replaceAll(RegExp(r'`[^`\n]*`'), '``');
  return [
    for (final pattern in [
      RegExp(r'\]\(\s*(<[^>\n]*>|[^)\n]*?)(?:\s+"[^"\n]*")?\s*\)'),
      // Reference definitions; `[^1]:` is a footnote.
      RegExp(r'^\s*\[(?!\^)[^\]\n]+\]:\s*(<[^>\n]*>|\S+)', multiLine: true),
      RegExp(r'<(?:img|a)\b[^>]*?\s(?:src|href)="([^"]*)"'),
    ])
      for (final m in pattern.allMatches(text)) m[1]!,
  ];
}

/// The anchors GitHub gives the headings of [markdown].
Set<String> anchors(String markdown) {
  final seen = <String, int>{};
  return {
    for (final m in RegExp(
      r'^#{1,6}\s+(.*?)\s*#*\s*$',
      multiLine: true,
    ).allMatches(markdown.replaceAll(_fence, '')))
      () {
        final slug = m[1]!
            .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (l) => l[1]!)
            .toLowerCase()
            .replaceAll(RegExp(r'[^\p{L}\p{N}\p{M} _-]', unicode: true), '')
            .replaceAll(' ', '-');
        final n = seen.update(slug, (n) => n + 1, ifAbsent: () => 0);
        return n == 0 ? slug : '$slug-$n';
      }(),
  };
}

/// Why the link [target] written in [from] is broken, or null. External links
/// are not checked.
String? linkProblem(String from, String target) {
  var link = target;
  final bracketed = link.startsWith('<') && link.endsWith('>');
  if (bracketed) link = link.substring(1, link.length - 1);
  if (RegExp(r'^([a-zA-Z][\w+.-]*:|//)').hasMatch(link)) return null;
  if (!bracketed && link.contains(RegExp(r'\s'))) {
    return 'unencoded space in "$link"';
  }
  final hash = link.indexOf('#');
  final path = Uri.decodeComponent(hash < 0 ? link : link.substring(0, hash));
  final file = path.isEmpty
      ? from
      : Uri.file(from).resolve(Uri.file(path).path).path;
  if (!_exists(file)) return 'no file $file';
  if (hash < 0 || !file.endsWith('.md')) return null;
  final anchor = Uri.decodeComponent(link.substring(hash + 1));
  return anchors(File(file).readAsStringSync()).contains(anchor)
      ? null
      : 'no heading #$anchor in $file';
}

void main() {
  for (final name in ['README.md', 'CONTRIBUTING.md', 'docs/RELEASE.md']) {
    final doc = File(name).readAsStringSync();

    test('every command in a $name shell block exists', () {
      final blocks = shellBlocks(doc);
      expect(
        blocks.expand((b) => b).length,
        greaterThanOrEqualTo(4),
        reason: 'blocks were read',
      );
      expect(blocks.expand(blockProblems), isEmpty);
    });

    test('every repository path $name names in code exists', () {
      final paths = inlinePaths(doc);
      expect(
        paths.where((p) => p.startsWith('tool/') || p.startsWith('lib/')),
        isNotEmpty,
      );
      expect(paths.where((p) => !_exists(p)), isEmpty);
    });
  }

  test('every relative link in the documents resolves', () {
    final files = [
      'README.md',
      'CONTRIBUTING.md',
      for (final f in Directory('docs').listSync())
        if (f is File && f.path.endsWith('.md')) f.path,
    ];
    expect(files.length, greaterThanOrEqualTo(8));
    var relative = 0;
    final broken = <String>[];
    for (final path in files) {
      for (final target in linkTargets(File(path).readAsStringSync())) {
        if (!target.contains('://')) relative++;
        final problem = linkProblem(path, target);
        if (problem != null) broken.add('$path: $problem');
      }
    }
    expect(relative, greaterThanOrEqualTo(25), reason: 'links were read');
    expect(broken, isEmpty);
  });

  group('the readers themselves', () {
    test('comments, prompts, continuations and chains', () {
      expect(
        shellBlocks('''
```bash
# a comment
\$ ./tool/check.sh   # trailing
flutter build \\
  apk --debug && dart format .
```
```console
\$ flutter run
Launching lib/main.dart
```
```
not/a/shell/block
```
'''),
        [
          ['./tool/check.sh', 'flutter build apk --debug', 'dart format .'],
          ['flutter run'],
        ],
      );
      // Unlabelled with a repository script, and a four-backtick fence.
      expect(shellBlocks('```\n./tool/a.sh > out/log.txt 2>&1\n```\n'), [
        ['./tool/a.sh'],
      ]);
      expect(shellBlocks('````bash\nflutter run\n````\n'), [
        ['flutter run'],
      ]);
    });

    test('commands that cannot work are named', () {
      for (final bad in [
        './tool/nope.sh',
        './README.md',
        'flutter frobnicate',
        'flutter build windows',
        'flutter test test/nope_test.dart',
        'npm install',
        'flutter pub frobnicate',
        'bash tool/nope.sh',
        'cd nope',
      ]) {
        expect(commandProblem(bad), isNotNull, reason: bad);
      }
      for (final good in [
        'TZ=UTC ./tool/check.sh',
        'fvm use 3.47.7',
        'fvm flutter test packages/semester_scheduler',
        'TZ=UTC',
        'flutter clean',
        'flutter devices',
        'flutter --version',
        'flutter pub outdated',
        'git clone https://example.invalid/x.git',
        'bash tool/check.sh',
        'flutter run <device-id>',
      ]) {
        expect(commandProblem(good), isNull, reason: good);
      }
      expect(
        blockProblems(['cd packages/semester_scheduler', 'dart test test']),
        isEmpty,
      );
      expect(
        blockProblems(['cd packages', 'dart test test/scoring_test.dart']),
        hasLength(1),
      );
    });

    test('cd into a fresh clone, and nowhere else', () {
      const clone = 'git clone <url>';
      expect(
        blockProblems([clone, 'cd semester-os', './tool/bootstrap.sh']),
        isEmpty,
      );
      for (final bad in [
        ['cd semester-os'],
        [clone, 'flutter clean', 'cd semester-os'],
        ['git pull', 'cd semester-os'],
        [clone, 'cd semesteros'],
        [clone, 'cd semester-os/lib'],
        [clone, 'cd semester-os', 'cd semester-os'],
        [clone, 'cd semester-os', './tool/nope.sh'],
      ]) {
        expect(blockProblems(bad), hasLength(1), reason: '$bad');
      }
    });

    test('links: external skipped; spaces, anchors and code handled', () {
      expect(
        linkTargets(
          '[a](x.md "t") [b](<a b.md>) `[c](no.md)`\n[d]: y.md\n'
          '<img src="z.png">\n[^1]: A note.\n```\n[e](no.md)\n```\n',
        ),
        ['x.md', '<a b.md>', 'y.md', 'z.png'],
      );
      for (final external in [
        'https://example.invalid/a b',
        'mailto:a@example.invalid',
        '//example.invalid',
      ]) {
        expect(linkProblem('README.md', external), isNull, reason: external);
      }
      expect(linkProblem('README.md', 'docs/nope.md'), isNotNull);
      expect(linkProblem('README.md', 'a b.md'), contains('space'));
      expect(linkProblem('README.md', '#privacy-and-your-data'), isNull);
      expect(linkProblem('README.md', '#no-such-heading'), isNotNull);
      expect(
        linkProblem('docs/ERRORS.md', '../README.md#getting-started'),
        isNull,
      );
      expect(anchors('## 8. A `b`, C\n## X\n## X\n'), {'8-a-b-c', 'x', 'x-1'});
    });
  });
}
