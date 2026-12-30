import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/backup/data/backup_file_gateway.dart';

/// Stands in for the dialogs: saving answers "saved" at once, or what the test
/// set; opening hands over [picked] as a file.
class FakeBackupGateway implements BackupFileGateway {
  final calls = <({Uint8List bytes, String fileName})>[];

  /// How the next calls answer: true saved, false cancelled.
  bool saves = true;

  /// The next calls throw [BackupSaveFailure].
  bool fails = false;

  /// The next calls stay open until the test completes this.
  Completer<bool>? open;

  int cleanups = 0;

  /// The next cleanups wait for this.
  Completer<void>? cleaning;

  /// The file the next open dialogs give; null is a cancel.
  Uint8List? picked;

  /// The next open dialogs throw this.
  Object? openFails;

  /// The next open dialogs stay open until the test completes this.
  Completer<void>? picking;

  int picks = 0;

  @override
  Future<T?> pick<T>(Future<T> Function(String path) read) async {
    picks++;
    await picking?.future;
    if (openFails case final error?) throw error;
    final bytes = picked;
    if (bytes == null) return null;
    final folder = Directory.systemTemp.createTempSync('semesteros_pick');
    try {
      final file = File('${folder.path}/picked')..writeAsBytesSync(bytes);
      return await read(file.path);
    } finally {
      folder.deleteSync(recursive: true);
    }
  }

  @override
  Future<void> deleteLeftovers() async {
    cleanups++;
    await cleaning?.future;
  }

  @override
  Future<bool> save(Uint8List bytes, {required String fileName}) async {
    calls.add((bytes: bytes, fileName: fileName));
    if (fails) throw const BackupSaveFailure();
    return open?.future ?? saves;
  }
}
