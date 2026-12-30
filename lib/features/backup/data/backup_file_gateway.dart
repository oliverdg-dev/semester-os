import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/config/app_limits.dart';
import '../../../core/errors/failure.dart';
import '../domain/backup_document.dart';

/// The platform's save and open dialogs, and the only code that knows which
/// plugin shows them (Phase 7 spike), so tests use a fake and the plugin can be swapped.
abstract interface class BackupFileGateway {
  /// Offers to save [bytes] as [fileName]. True when the platform reports the
  /// file written (BD7: it cannot be read back), false when the student
  /// cancelled, [BackupSaveFailure] when the dialog or the write failed.
  ///
  /// May never complete (spike L4), so nothing may wait on it for the screen
  /// to stay usable.
  Future<bool> save(Uint8List bytes, {required String fileName});

  /// Lets the student pick a file and hands [read] the path of a private copy
  /// of it, at most [AppLimits.backupMaxBytes] long. The copy is gone when this
  /// completes, however it completes; the student's own file is never touched.
  /// Null when cancelled. [BackupTooLargeFailure] without reading it,
  /// [BackupOpenFailure] when the pick or the copy failed; what [read] throws
  /// passes through. May never complete, like [save].
  Future<T?> pick<T>(Future<T> Function(String path) read);

  /// Removes the copies of the data a dialog left behind (a killed process, a
  /// dialog that never answered). Never throws.
  Future<void> deleteLeftovers();
}

/// Where the plugin writes its temporary copies: the app cache on Android
/// (`File.createTempFile`), `NSTemporaryDirectory()` on iOS, which is not what
/// path_provider calls temporary there (Library/Caches).
Future<Directory> pluginTempDirectory() async =>
    Platform.isIOS ? Directory.systemTemp : await getTemporaryDirectory();

final class PlatformBackupFileGateway implements BackupFileGateway {
  const PlatformBackupFileGateway({
    this._tempDirectory = pluginTempDirectory,
    this._ios,
  });

  final Future<Directory> Function() _tempDirectory;

  /// Null asks the platform; a test sets it.
  final bool? _ios;

  /// Picks still open in this process: their copy may be being written.
  static var _picking = 0;

  /// The names offered by dialogs still open in this process: their copies are
  /// in use.
  static final _open = <String>[];

  /// What a pick leaves (read from the plugin 3.3.3 source). Android copies
  /// the file, under its own name, to `file_dialog-<uuid>/` in the app cache.
  /// iOS copies it to `<bundle id>-Inbox/` in `NSTemporaryDirectory()`, then
  /// moves it next to that folder, under its own name too. So on iOS every
  /// file directly in that temporary directory is a leftover: nothing else of
  /// the app keeps one there.
  @override
  Future<void> deleteLeftovers() async {
    final ios = _ios ?? Platform.isIOS;
    try {
      final directory = await _tempDirectory();
      // Only what is directly in it: no link is followed, and only the two
      // folders the plugin makes are removed.
      await for (final entry in directory.list(followLinks: false)) {
        final name = p.basename(entry.path);
        final leftover = switch (entry) {
          Directory() =>
            _picking == 0 &&
                (name.startsWith('file_dialog-') ||
                    (ios && name.endsWith('-Inbox'))),
          // Android adds digits after the name.
          File() =>
            !_open.any(name.startsWith) &&
                (name.startsWith(backupFileNamePrefix) ||
                    (ios && _picking == 0)),
          _ => false,
        };
        if (!leftover) continue;
        try {
          await entry.delete(recursive: true);
        } on Object {
          // The next run tries again.
        }
      }
    } on Object {
      // Tidying up never fails an export, an import or a start.
    }
  }

  @override
  Future<T?> pick<T>(Future<T> Function(String path) read) async {
    _picking++;
    try {
      final String? path;
      try {
        // No type filter: providers disagree about what a .json file is, and
        // the name and type prove nothing anyway. iOS refuses a call without
        // parameters.
        path = await FlutterFileDialog.pickFile(
          params: const OpenFileDialogParams(),
        );
        if (path == null) return null;
        // A link or a folder is not read.
        if (await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file) {
          throw const BackupOpenFailure();
        }
        if (await File(path).length() > AppLimits.backupMaxBytes) {
          throw const BackupTooLargeFailure();
        }
      } on Failure {
        rethrow;
      } on Object catch (_, stack) {
        // The plugin's and the file system's messages hold paths.
        Error.throwWithStackTrace(const BackupOpenFailure(), stack);
      }
      return await read(path);
    } finally {
      _picking--;
      // Also the half-written copy of a failed pick.
      await deleteLeftovers();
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
