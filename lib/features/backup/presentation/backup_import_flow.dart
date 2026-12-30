import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_log.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../application/backup_providers.dart';
import '../application/backup_service.dart';
import '../domain/backup_document.dart';
import 'backup_screen.dart';

/// Picking, confirming and restoring a backup (UX_FLOWS §10), the same from
/// Settings > Backup and from the first setup page.
mixin BackupImport<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// Whether this page is what the student is looking at: not left (it is
  /// still mounted while it slides away), covered, or in a hidden tab.
  bool onScreen() =>
      mounted &&
      (ModalRoute.of(context)?.isCurrent ?? false) &&
      TickerMode.valuesOf(context).enabled;

  static String _failed(ErrorLog log, Object error, StackTrace stack) {
    final failure = recordFailure(log, error, stack);
    return '${failure.userMessage} (${failure.code})';
  }

  /// Tells the student how an action went. Anything but "Backup saved" is a
  /// dialog, which scrolls where a long snackbar does not fit; a snackbar when
  /// they have left the page.
  Future<void> showOutcome(
    ScaffoldMessengerState messenger,
    String? message,
  ) async {
    if (message == null) return;
    if (message != BackupCopy.saved && mounted && onScreen()) {
      return showNoticeDialog(context, message: message);
    }
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(messageSnackBar(message));
  }

  /// Saves a backup; what to tell the student, or null when they cancelled.
  Future<String?> saveBackup(BackupService service, ErrorLog log) async {
    try {
      return switch (await service.backUp(stillWanted: onScreen)) {
        BackupOutcome.saved => BackupCopy.saved,
        BackupOutcome.savedDateNotStored => BackupCopy.savedDateNotStored,
        BackupOutcome.cancelled => null,
      };
    } on Object catch (error, stack) {
      return _failed(log, error, stack);
    }
  }

  /// Replaces everything with a file the student picks; what to tell them when
  /// that failed, else null. [finishSetup] as in [BackupService.restore].
  Future<String?> importBackup({bool finishSetup = false}) async {
    // All read before the first wait: the page may be gone when it ends.
    final service = ref.read(backupServiceProvider);
    final log = ref.read(errorLogProvider);
    final replaced = ref.read(dataReplacedProvider);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    try {
      final document = await service.pick();
      if (document == null || !mounted || !onScreen()) return null;
      // A restore rebuilds the app, so a form on any tab would lose its edits.
      if (UnsavedChangesGuard.hasAnyUnsaved &&
          !await confirmDiscardChanges(context)) {
        return null;
      }
      // _confirm asks nothing once the student has left the page.
      if (!await _confirm(document, service, log) || !mounted) return null;
      // "Backup saved" may still be up; it is of the data being replaced.
      messenger.clearSnackBars();
      showBlockingProgress(context, BackupCopy.restoring);
      try {
        await service.restore(document, finishSetup: finishSetup);
      } on Object {
        navigator.pop();
        rethrow;
      }
      replaced();
      return null;
    } on Object catch (error, stack) {
      return _failed(log, error, stack);
    }
  }

  /// Asks until the student replaces or cancels; backing up first comes back
  /// to the question. False also when they left the page.
  Future<bool> _confirm(
    BackupDocument document,
    BackupService service,
    ErrorLog log,
  ) async {
    String? note;
    while (true) {
      if (!mounted || !onScreen()) return false;
      final zone = ref.read(zoneConverterProvider);
      final now = ref.read(clockProvider).now().millisecondsSinceEpoch;
      final at = document.exportedAt;
      final date = at == null
          ? null
          : BackupCopy.replaceDate(
              zone.fromInstant(at).date,
              today: zone.fromInstant(now).date,
              scaler: MediaQuery.textScalerOf(context),
            );
      final choice = await showReplaceDialog(
        context,
        title: BackupCopy.replaceTitle(date),
        message: BackupCopy.replaceMessage(
          document.tasks.length,
          document.subjects.length,
        ),
        note: note,
        backUpLabel: BackupCopy.backUpFirst,
        replaceLabel: BackupCopy.replace,
      );
      if (choice == null || !onScreen()) return false;
      if (choice == ReplaceChoice.replace) return true;
      note = await saveBackup(service, log);
    }
  }
}
