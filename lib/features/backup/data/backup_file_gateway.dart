import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/errors/failure.dart';
import '../domain/backup_document.dart';

/// The platform's save dialog, and the only code that knows which plugin opens
/// it (Phase 7 spike), so tests use a fake and the plugin can be swapped.
abstract interface class BackupFileGateway {
  /// Offers to save [bytes] as [fileName]. True when the platform reports the
  /// file written (BD7: it cannot be read back), false when the student
  /// cancelled, [BackupSaveFailure] when the dialog or the write failed.
  ///
  /// May never complete (spike L4), so nothing may wait on it for the screen
  /// to stay usable.
  Future<bool> save(Uint8List bytes, {required String fileName});

  /// Removes the copies of the data a dialog left behind (a killed process, a
  /// dialog that never answered). Never throws.
  Future<void> deleteLeftovers();
}

/// Where the plugin writes its temporary copy: the app cache on Android
/// (`File.createTempFile`), `NSTemporaryDirectory()` on iOS, which is not what
/// path_provider calls temporary there (Library/Caches).
Future<Directory> pluginTempDirectory() async =>
    Platform.isIOS ? Directory.systemTemp : await getTemporaryDirectory();

final class PlatformBackupFileGateway implements BackupFileGateway {
  const PlatformBackupFileGateway({this._tempDirectory = pluginTempDirectory});

  final Future<Directory> Function() _tempDirectory;

  /// The names offered by dialogs still open in this process: their copies are
  /// in use.
  static final _open = <String>[];

  @override
  Future<void> deleteLeftovers() async {
    try {
      final directory = await _tempDirectory();
      // Only files directly in it: no link is followed, nothing recursed.
      await for (final entry in directory.list(followLinks: false)) {
        final name = p.basename(entry.path);
        // Android adds digits after the name.
        if (entry is! File ||
            !name.startsWith(backupFileNamePrefix) ||
            _open.any(name.startsWith)) {
          continue;
        }
        try {
          await entry.delete();
        } on Object {
          // The next run tries again.
        }
      }
    } on Object {
      // Tidying up never fails an export or a start.
    }
  }

  @override
  Future<bool> save(Uint8List bytes, {required String fileName}) async {
    _open.add(fileName);
    try {
      final location = await FlutterFileDialog.saveFile(
        params: SaveFileDialogParams(
          data: bytes,
          fileName: fileName,
          mimeTypesFilter: const ['application/json'],
        ),
      );
      return location != null;
    } on Object catch (_, stack) {
      // The plugin's message can hold a file path, so it is dropped here.
      Error.throwWithStackTrace(const BackupSaveFailure(), stack);
    } finally {
      _open.remove(fileName);
    }
  }
}
