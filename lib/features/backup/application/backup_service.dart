import '../../../core/errors/error_log.dart';
import '../../../core/time/zone_converter.dart';
import '../data/backup_file_gateway.dart';
import '../data/backup_repository.dart';
import '../domain/backup_document.dart';

enum BackupOutcome {
  saved,

  /// The file was saved, but this device could not note when.
  savedDateNotStored,
  cancelled,
}

/// "Back up now" and "Restore from a backup" (UX_FLOWS §10). It needs no
/// widget, so a save that finishes after the page is gone is still recorded.
class BackupService {
  const BackupService(
    this._repository,
    this._gateway, {
    required this._zone,
    required this._log,
    this._decode = decodeBackupInIsolate,
  });

  final BackupRepository _repository;
  final BackupFileGateway _gateway;
  final ZoneConverter _zone;
  final ErrorLog _log;
  final BackupDecoder _decode;

  /// The validated contents of a file the student picks, or null when they
  /// cancel. Nothing is written. Throws the failure that says what is wrong.
  Future<BackupDocument?> pick() => _gateway.pick(_decode);

  /// Replaces all data with [document] ([BackupRepository.restore]).
  Future<void> restore(BackupDocument document, {bool finishSetup = false}) =>
      _repository.restore(document, finishSetup: finishSetup);

  /// Throws the export's or the dialog's failure. [stillWanted] is asked before
  /// the dialog opens: it must not open for a page the student already left.
  Future<BackupOutcome> backUp({required bool Function() stillWanted}) async {
    late final int readAt;
    final bytes = await _repository.export(onRead: (at) => readAt = at);
    // Before the check: nothing may wait between it and the dialog.
    await _gateway.deleteLeftovers();
    if (!stillWanted()) return BackupOutcome.cancelled;
    final saved = await _gateway.save(
      bytes,
      fileName: backupFileName(_zone.fromInstant(readAt)),
    );
    if (!saved) return BackupOutcome.cancelled;
    try {
      // When the data was read, not when the dialog closed: what was changed
      // in between is not in the file.
      await _repository.markExported(readAt);
    } on Object catch (error, stack) {
      _log.record(error, stack);
      return BackupOutcome.savedDateNotStored;
    }
    return BackupOutcome.saved;
  }
}
