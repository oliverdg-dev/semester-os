import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Checks the OS backup configuration (ARCHITECTURE section 12): the Android
/// manifest and its two rule files must keep the database, its sidecars and
/// the `.bak` copy inside Auto Backup and device transfer, and the iOS side
/// must not opt the database out of device backups.
///
/// The files are read as text; there is no XML dependency in the project, so a
/// small strict parser below turns each file into a tree and fails on anything
/// malformed.
void main() {
  final root = Directory.current.path;
  File file(String relative) => File('$root/$relative');
  const resXml = 'android/app/src/main/res/xml';

  // The file names come from the Dart sources so a rename breaks this test.
  final dbName = _constant(
    file('lib/core/database/app_database.dart').readAsStringSync(),
    r"static const String fileName = '([^']+)';",
  );
  final dbFilesSource = file('lib/core/database/db_files.dart')
      .readAsStringSync();
  final walSuffix = _constant(dbFilesSource, r"walPath => '\$dbPath(-wal)';");
  final shmSuffix = _constant(dbFilesSource, r"shmPath => '\$dbPath(-shm)';");
  final journalSuffix = _constant(
    dbFilesSource,
    r"journalPath => '\$dbPath(-journal)';",
  );
  final bakSuffix = _constant(
    dbFilesSource,
    r"backupPath => '\$dbPath(\.bak)';",
  );
  final databasePaths = {
    dbName,
    '$dbName$walSuffix',
    '$dbName$shmSuffix',
    '$dbName$journalSuffix',
    '$dbName$bakSuffix',
  };
  const notificationCaches = {
    'scheduled_notifications.xml',
    'notification_plugin_cache.xml',
  };

  group('constants read from the Dart sources', () {
    test('give the five database file names', () {
      expect(databasePaths, {
        'semesteros.db',
        'semesteros.db-wal',
        'semesteros.db-shm',
        'semesteros.db-journal',
        'semesteros.db.bak',
      });
    });

    test('the app opens the database in the support directory', () {
      // On Android that is Context.getFilesDir(), the "file" backup domain,
      // path "."; on iOS it is Library/Application Support.
      final bootstrap = file('lib/app/bootstrap.dart').readAsStringSync();
      expect(
        bootstrap,
        contains('final dir = await getApplicationSupportDirectory();'),
      );
      expect(bootstrap, contains('DbFiles(dir)'));
    });
  });

  group('AndroidManifest.xml', () {
    final manifest = _parse(
      file('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
    );
    final application = manifest.child('application')!;
    String? attr(String name) => application.attributes['android:$name'];

    test('turns Auto Backup on', () {
      expect(attr('allowBackup'), 'true');
    });

    test('points both rule attributes at resources that exist', () {
      expect(attr('fullBackupContent'), '@xml/backup_rules');
      expect(attr('dataExtractionRules'), '@xml/data_extraction_rules');
      for (final ref in [
        attr('fullBackupContent')!,
        attr('dataExtractionRules')!,
      ]) {
        expect(ref, startsWith('@xml/'));
        final target = file('$resXml/${ref.substring('@xml/'.length)}.xml');
        expect(target.existsSync(), isTrue, reason: '$ref has no resource');
      }
    });

    test('no other manifest turns backup off', () {
      final manifests = Directory('$root/android/app/src')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('AndroidManifest.xml'));
      expect(manifests, isNotEmpty);
      for (final m in manifests) {
        expect(
          m.readAsStringSync(),
          isNot(contains('allowBackup="false"')),
          reason: m.path,
        );
      }
    });
  });

  group('rule files', () {
    final legacy = _parse(file('$resXml/backup_rules.xml').readAsStringSync());
    final extraction = _parse(
      file('$resXml/data_extraction_rules.xml').readAsStringSync(),
    );

    test('have the expected root elements', () {
      expect(legacy.name, 'full-backup-content');
      expect(extraction.name, 'data-extraction-rules');
      expect(extraction.children.map((c) => c.name), [
        'cloud-backup',
        'device-transfer',
      ]);
    });

    // Each rule set is checked on its own: Android 11 and lower read only the
    // legacy file, Android 12+ read only one section per kind of transfer.
    final ruleSets = <String, _Node>{
      'full-backup-content (Android 11 and lower)': legacy,
      'cloud-backup (Android 12+)': extraction.child('cloud-backup')!,
      'device-transfer (Android 12+)': extraction.child('device-transfer')!,
    };

    for (final MapEntry(key: label, value: rules) in ruleSets.entries) {
      group(label, () {
        final includes = rules.children
            .where((c) => c.name == 'include')
            .toList();
        final excludes = rules.children
            .where((c) => c.name == 'exclude')
            .toList();

        test('only contains include and exclude rules', () {
          expect(
            rules.children.map((c) => c.name).toSet(),
            everyElement(isIn(const {'include', 'exclude'})),
          );
        });

        test(
          'includes the database, its sidecars and .bak in the file domain',
          () {
            final included = {
              for (final i in includes)
                if (i.attributes['domain'] == 'file') i.attributes['path'],
            };
            expect(included, databasePaths);
          },
        );

        test('every include names a file, not a directory or wildcard', () {
          for (final i in includes) {
            final path = i.attributes['path']!;
            expect(path, isNot(anyOf('.', '', endsWith('/'))));
            expect(path, isNot(contains('*')));
          }
        });

        test('excludes the notification plugin caches (sharedpref)', () {
          final excluded = {
            for (final e in excludes)
              if (e.attributes['domain'] == 'sharedpref') e.attributes['path'],
          };
          expect(excluded, notificationCaches);
        });

        test('keeps exclusions minimal: nothing but those two caches', () {
          expect(excludes, hasLength(notificationCaches.length));
        });

        test('no exclude can take the database out of the backup', () {
          for (final e in excludes) {
            final domain = e.attributes['domain'];
            final path = e.attributes['path'] ?? '';
            if (domain != 'file' && domain != 'root') continue;
            for (final db in databasePaths) {
              expect(
                _covers(path, db),
                isFalse,
                reason: 'exclude $domain "$path" covers $db',
              );
            }
          }
          // A bare exclude without a domain would be invalid, but make sure
          // none sneaks in as a way around the check above.
          for (final e in excludes) {
            expect(e.attributes['domain'], isNotNull);
            expect(e.attributes['path'], isNotNull);
          }
        });
      });
    }

    test('the three rule sets are identical', () {
      List<String> flat(_Node n) => [
        for (final c in n.children)
          '${c.name} ${c.attributes['domain']} ${c.attributes['path']}',
      ];
      final base = flat(legacy);
      expect(flat(extraction.child('cloud-backup')!), base);
      expect(flat(extraction.child('device-transfer')!), base);
    });
  });

  group('iOS', () {
    test('nothing marks the database as excluded from device backups', () {
      // Application Support is backed up unless a file opts out with
      // isExcludedFromBackup / NSURLIsExcludedFromBackupKey.
      final sources = [
        ...Directory('$root/ios/Runner')
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (f) =>
                  f.path.endsWith('.swift') ||
                  f.path.endsWith('.m') ||
                  f.path.endsWith('.plist'),
            ),
        ...Directory('$root/lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')),
      ];
      expect(sources, isNotEmpty);
      for (final f in sources) {
        final text = f.readAsStringSync();
        expect(text, isNot(contains('isExcludedFromBackup')), reason: f.path);
        expect(
          text,
          isNot(contains('NSURLIsExcludedFromBackupKey')),
          reason: f.path,
        );
      }
    });

    test(
      'the database directory is Application Support, not Documents or tmp',
      () {
        // Documents is user-visible through the Files app; temporary and cache
        // directories are not backed up. bootstrap.dart picks the directory.
        final text = file('lib/app/bootstrap.dart').readAsStringSync();
        expect(text, contains('getApplicationSupportDirectory()'));
        for (final other in [
          'getTemporaryDirectory',
          'getApplicationCacheDirectory',
          'getApplicationDocumentsDirectory',
        ]) {
          expect(text, isNot(contains(other)));
        }
      },
    );
  });

  group('the test helpers', () {
    test('the XML parser rejects malformed files', () {
      expect(() => _parse('<a><b></a>'), throwsFormatException);
      expect(() => _parse('<a>'), throwsFormatException);
      expect(() => _parse('<a/><b/>'), throwsFormatException);
      expect(() => _parse('<a x=1/>'), throwsFormatException);
      expect(() => _parse(''), throwsFormatException);
    });

    test('_covers sees whole-domain and parent-directory excludes', () {
      expect(_covers('.', 'semesteros.db'), isTrue);
      expect(_covers('', 'semesteros.db'), isTrue);
      expect(_covers('semesteros.db', 'semesteros.db'), isTrue);
      expect(_covers('semesteros.db-wal', 'semesteros.db'), isFalse);
      expect(_covers('other/', 'semesteros.db'), isFalse);
    });
  });
}

String _constant(String source, String pattern) {
  final match = RegExp(pattern).firstMatch(source);
  if (match == null) {
    throw StateError('Pattern not found in source: $pattern');
  }
  return match.group(1)!;
}

/// True when an exclude `path` in the file domain removes [target] (a path
/// directly inside that domain): the whole domain (`.` or empty), the file
/// itself, or a directory prefix.
bool _covers(String path, String target) {
  if (path == '.' || path.isEmpty || path == './') return true;
  final normalized = path.endsWith('/')
      ? path.substring(0, path.length - 1)
      : path;
  return target == normalized || target.startsWith('$normalized/');
}

class _Node {
  _Node(this.name, this.attributes);
  final String name;
  final Map<String, String> attributes;
  final List<_Node> children = [];

  _Node? child(String name) {
    for (final c in children) {
      if (c.name == name) return c;
    }
    return null;
  }
}

/// A strict parser for the subset of XML in Android config files: one root,
/// properly nested elements, quoted attributes, comments and the XML
/// declaration. No text content, entities, CDATA or namespaces handling beyond
/// treating `xmlns:x` and `android:x` as plain attribute names.
_Node _parse(String source) {
  final text = source.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
  final tag = RegExp(
    r'<(\?[\s\S]*?\?|/\s*([\w:.-]+)\s*|([\w:.-]+)((?:\s+[\w:.-]+\s*=\s*"[^"]*")*)\s*(/?))>',
  );
  final stack = <_Node>[];
  _Node? root;
  var pos = 0;
  for (final m in tag.allMatches(text)) {
    final between = text.substring(pos, m.start);
    if (between.trim().isNotEmpty) {
      throw FormatException('Unexpected text: "${between.trim()}"');
    }
    pos = m.end;
    if (m.group(1)!.startsWith('?')) continue;
    final closing = m.group(2);
    if (closing != null) {
      if (stack.isEmpty || stack.last.name != closing) {
        throw FormatException('Unbalanced </$closing>');
      }
      stack.removeLast();
      continue;
    }
    final attributes = <String, String>{
      for (final a in RegExp(
        r'([\w:.-]+)\s*=\s*"([^"]*)"',
      ).allMatches(m.group(4)!))
        a.group(1)!: a.group(2)!,
    };
    final node = _Node(m.group(3)!, attributes);
    if (stack.isEmpty) {
      if (root != null) throw const FormatException('Second root element');
      root = node;
    } else {
      stack.last.children.add(node);
    }
    if (m.group(5) != '/') stack.add(node);
  }
  if (text.substring(pos).trim().isNotEmpty) {
    throw const FormatException('Malformed markup');
  }
  if (stack.isNotEmpty) {
    throw FormatException('Unclosed <${stack.last.name}>');
  }
  if (root == null) throw const FormatException('No root element');
  return root;
}
