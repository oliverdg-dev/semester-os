import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/backup/data/backup_file_gateway.dart';

/// The real gateway against a scripted plugin channel.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_file_dialog');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final bytes = Uint8List.fromList([123, 125]);
  const gateway = PlatformBackupFileGateway();

  void answer(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, handler);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  test(
    'hands the bytes and name to the dialog; a location is a save',
    () async {
      final calls = <MethodCall>[];
      answer((call) async {
        calls.add(call);
        return '/document/primary:Download/semesteros.json';
      });
      expect(await gateway.save(bytes, fileName: 'b.json'), isTrue);
      expect(calls.single.method, 'saveFile');
      final args = calls.single.arguments as Map;
      expect(args['data'], bytes);
      expect(args['fileName'], 'b.json');
      expect(args['mimeTypesFilter'], ['application/json']);
      expect(args['sourceFilePath'], isNull);
    },
  );

  test('no location is a cancel', () async {
    answer((_) async => null);
    expect(await gateway.save(bytes, fileName: 'b.json'), isFalse);
  });

  for (final code in ['save_file_failed', 'already_active']) {
    test('$code is SEM-BACKUP-021, without the path', () async {
      answer(
        (_) async => throw PlatformException(
          code: code,
          message: '/storage/emulated/0/secret.json',
        ),
      );
      await expectLater(
        gateway.save(bytes, fileName: 'b.json'),
        throwsA(
          isA<BackupSaveFailure>().having(
            (f) => '$f ${f.userMessage}',
            'text',
            isNot(contains('secret')),
          ),
        ),
      );
    });
  }

  test('a missing plugin is SEM-BACKUP-021', () async {
    await expectLater(
      gateway.save(bytes, fileName: 'b.json'),
      throwsA(isA<BackupSaveFailure>()),
    );
  });

  group('leftover copies', () {
    late Directory temp;
    late Directory outside;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('semesteros_temp');
      outside = Directory.systemTemp.createTempSync('semesteros_outside');
      addTearDown(() => temp.deleteSync(recursive: true));
      addTearDown(() => outside.deleteSync(recursive: true));
    });

    PlatformBackupFileGateway cleaner() =>
        PlatformBackupFileGateway(tempDirectory: () async => temp);

    File file(Directory dir, String name) =>
        File('${dir.path}/$name')..writeAsStringSync('data');

    test('deletes only its own files, directly in the directory', () async {
      final android = file(temp, 'semesteros-backup-2026-10-12-0900.json1234');
      final ios = file(temp, 'semesteros-backup-2026-10-11-0900.json');
      final other = file(temp, 'other.json');
      final nested = file(
        Directory('${temp.path}/sub')..createSync(),
        'semesteros-backup-nested.json',
      );
      final folder = Directory('${temp.path}/semesteros-backup-folder')
        ..createSync();
      final inFolder = file(folder, 'semesteros-backup-in.json');
      final target = file(outside, 'semesteros-backup-target.json');
      final link = Link('${temp.path}/semesteros-backup-link')
        ..createSync(target.path);
      final dirLink = Link('${temp.path}/dirlink')..createSync(outside.path);

      await cleaner().deleteLeftovers();

      expect(android.existsSync(), isFalse);
      expect(ios.existsSync(), isFalse);
      for (final kept in [other, nested, inFolder, target]) {
        expect(kept.existsSync(), isTrue, reason: kept.path);
      }
      expect(link.existsSync(), isTrue);
      expect(dirLink.existsSync(), isTrue);
    });

    test('keeps the copy of a dialog still open, then lets it go', () async {
      final reply = Completer<Object?>();
      answer((_) => reply.future);
      const name = 'semesteros-backup-2026-10-12-0900.json';
      final saving = cleaner().save(bytes, fileName: name);
      final own = file(temp, '${name}99');
      final old = file(temp, 'semesteros-backup-2025-01-01-0000.json5');
      // Another instance, as after a recovery restart of the app.
      await cleaner().deleteLeftovers();
      expect(own.existsSync(), isTrue);
      expect(old.existsSync(), isFalse);
      reply.complete(null);
      expect(await saving, isFalse);
      await cleaner().deleteLeftovers();
      expect(own.existsSync(), isFalse);
    });

    test('a failed dialog frees its copy too', () async {
      answer((_) async => throw PlatformException(code: 'x'));
      const name = 'semesteros-backup-2026-10-12-0901.json';
      await expectLater(
        cleaner().save(bytes, fileName: name),
        throwsA(isA<BackupSaveFailure>()),
      );
      final own = file(temp, name);
      await cleaner().deleteLeftovers();
      expect(own.existsSync(), isFalse);
    });

    test('never throws', () async {
      await PlatformBackupFileGateway(
        tempDirectory: () async => throw StateError('no directory'),
      ).deleteLeftovers();
      await PlatformBackupFileGateway(
        tempDirectory: () async => Directory('${temp.path}/missing'),
      ).deleteLeftovers();
      final stuck = file(temp, 'semesteros-backup-stuck.json');
      Process.runSync('chmod', ['500', temp.path]);
      addTearDown(() => Process.runSync('chmod', ['700', temp.path]));
      await cleaner().deleteLeftovers();
      expect(stuck.existsSync(), isTrue);
    });
  });

  group('pick', () {
    late Directory temp;
    late Directory outside;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('semesteros_temp');
      outside = Directory.systemTemp.createTempSync('semesteros_outside');
      addTearDown(() => temp.deleteSync(recursive: true));
      addTearDown(() => outside.deleteSync(recursive: true));
    });

    PlatformBackupFileGateway gateway({bool ios = false}) =>
        PlatformBackupFileGateway(tempDirectory: () async => temp, ios: ios);

    File file(String path, [int length = 2]) => File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(Uint8List(length));

    /// What the Android plugin leaves: a folder of its own with the picked
    /// file's own name in it.
    String androidCopy([int length = 2]) =>
        file('${temp.path}/file_dialog-1234/My semester.pdf', length).path;

    /// iOS: the inbox folder, and the file moved next to it.
    String iosCopy([int length = 2]) {
      Directory('${temp.path}/dev.oliverdg.semester_os-Inbox').createSync();
      return file('${temp.path}/My semester.json', length).path;
    }

    bool empty() => temp.listSync().isEmpty;

    test('asks for any file, with parameters (iOS refuses none)', () async {
      final calls = <MethodCall>[];
      answer((call) async {
        calls.add(call);
        return null;
      });
      var reads = 0;
      expect(await gateway().pick((_) async => ++reads), isNull);
      expect(reads, 0);
      expect(calls.single.method, 'pickFile');
      final args = calls.single.arguments as Map;
      expect(args['mimeTypesFilter'], isNull);
      expect(args['fileExtensionsFilter'], isNull);
      expect(args['copyFileToCacheDir'], isTrue);
    });

    for (final ios in [false, true]) {
      final platform = ios ? 'iOS' : 'Android';

      test('$platform: the copy is read, then gone', () async {
        final original = file('${outside.path}/My semester.json');
        final copy = ios ? iosCopy() : androidCopy();
        answer((_) async => copy);
        expect(
          await gateway(ios: ios).pick((path) async => File(path).lengthSync()),
          2,
        );
        expect(empty(), isTrue);
        expect(original.existsSync(), isTrue);
      });

      test('$platform: the copy is gone after a refusal too', () async {
        final copy = ios ? iosCopy() : androidCopy();
        answer((_) async => copy);
        await expectLater(
          gateway(ios: ios)
              .pick<void>((_) async => throw const BackupDamagedFailure()),
          throwsA(isA<BackupDamagedFailure>()),
        );
        expect(empty(), isTrue);
      });

      test('$platform: 10 MB exactly is read, one byte over is not', () async {
        for (final over in [0, 1]) {
          final length = AppLimits.backupMaxBytes + over;
          final copy = ios ? iosCopy(length) : androidCopy(length);
          answer((_) async => copy);
          var reads = 0;
          final picked = gateway(ios: ios).pick((_) async => ++reads);
          if (over == 0) {
            expect(await picked, 1);
          } else {
            await expectLater(picked, throwsA(isA<BackupTooLargeFailure>()));
            expect(reads, 0);
          }
          expect(empty(), isTrue);
        }
      });

      test(
        '$platform: a killed process left copies: removed at start',
        () async {
          ios ? iosCopy() : androidCopy();
          if (ios) file('${temp.path}/dev.oliverdg.semester_os-Inbox/x.json');
          final other = file('${temp.path}/sub/keep.json');
          await gateway(ios: ios).deleteLeftovers();
          expect(temp.listSync().map((e) => e.uri.pathSegments), hasLength(1));
          expect(other.existsSync(), isTrue);
        },
      );
    }

    test('a failed pick is 015 without the path, and its half copy goes', () {
      androidCopy();
      answer(
        (_) async => throw PlatformException(
          code: 'file_copy_failed',
          message: '/storage/emulated/0/secret.json',
        ),
      );
      return expectLater(
        gateway()
            .pick((_) async => 1)
            .whenComplete(() => expect(empty(), isTrue)),
        throwsA(
          isA<BackupOpenFailure>().having(
            (f) => '$f ${f.userMessage}',
            'text',
            isNot(contains('secret')),
          ),
        ),
      );
    });

    test('nothing at the path, a folder, or a link: 015, never read', () async {
      final target = file('${outside.path}/target.json');
      final link = Link('${temp.path}/link.json')..createSync(target.path);
      for (final path in ['${temp.path}/gone', outside.path, link.path]) {
        answer((_) async => path);
        var reads = 0;
        await expectLater(
          gateway().pick((_) async => ++reads),
          throwsA(isA<BackupOpenFailure>()),
          reason: path,
        );
        expect(reads, 0, reason: path);
      }
      expect(target.existsSync(), isTrue);
    });

    test('while a pick is open, a clean-up leaves its copy alone', () async {
      final reply = Completer<Object?>();
      answer((_) => reply.future);
      final picking = gateway(ios: true).pick((path) async => path);
      final copy = iosCopy();
      final android = androidCopy();
      await gateway(ios: true).deleteLeftovers();
      expect(File(copy).existsSync(), isTrue);
      expect(File(android).existsSync(), isTrue);
      reply.complete(copy);
      expect(await picking, copy);
      expect(empty(), isTrue);
    });
  });
}
