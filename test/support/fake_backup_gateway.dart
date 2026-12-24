import 'dart:async';
import 'dart:typed_data';

import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/backup/data/backup_file_gateway.dart';

/// Stands in for the save dialog: it answers "saved" at once, or what the test
/// set.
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
