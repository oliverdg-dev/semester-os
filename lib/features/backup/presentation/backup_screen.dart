import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/clock_provider.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/clock_builder.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/settings_list.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../application/backup_providers.dart';
import '../application/backup_service.dart';
import '../domain/backup_document.dart';

/// Copy of Settings > Backup (UX_FLOWS §10).
abstract final class BackupCopy {
  static const title = 'Backup';
  static const never = 'Never backed up';
  static const backUpNow = 'Back up now';

  /// Today's reminder (UX_FLOWS §10); its other button is [backUpNow].
  static const nudgeTitle = 'Back up your semester';
  static const nudgeMessage = 'Your data lives only on this device.';
  static const later = 'Later';
  static const saved = 'Backup saved';
  static const savedDateNotStored =
      "Backup saved. The last backup date couldn't be updated.";

  static String last(String date) => 'Last backup: $date';

  /// Loads a file the student picks. The recovery screen's button with the
  /// same words is something else: it installs the database copy the app made
  /// on this device before an upgrade.
  static const restore = 'Restore from a backup';
  static const backUpFirst = 'Back up current data first';
  static const replace = 'Replace';
  static const restoring = 'Restoring your backup';
  static const restored = 'Backup restored';

  /// [date] is null for a file that does not say when it was made.
  static String replaceTitle(String? date) =>
      'Replace everything on this device with this backup'
      '${date == null ? '' : ' from $date'}?';

  /// The date in [replaceTitle]. Up to text 1.3 its weekday, day and month do
  /// not break apart; the year may always go to the next line.
  static String replaceDate(
    CivilDate date, {
    required CivilDate today,
    required TextScaler scaler,
  }) {
    final words = formatPastCivilDate(date, today: today);
    if (scaler.scale(1) > 1.3) return words;
    final day = formatCivilDate(date);
    return words.replaceFirst(day, day.replaceAll(' ', '\u00a0'));
  }

  static String replaceMessage(int tasks, int subjects) =>
      '${_count(tasks, 'task')}, ${_count(subjects, 'subject')}. '
      "This can't be undone.";

  static String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
}

/// Settings > Backup: when the last one was saved, "Back up now" and "Restore
/// from a backup".
enum _Action { backUp, restore }

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  /// The action under way. Held by this page only: a dialog that never
  /// answers (spike L4) is left behind by going back.
  _Action? _busy;

  /// Whether this page is what the student is looking at: not left (it is
  /// still mounted while it slides away), covered, or in a hidden tab.
  bool _onScreen() =>
      mounted &&
      (ModalRoute.of(context)?.isCurrent ?? false) &&
      TickerMode.valuesOf(context).enabled;

  static String _failed(ErrorLog log, Object error, StackTrace stack) {
    final failure = recordFailure(log, error, stack);
    return '${failure.userMessage} (${failure.code})';
  }

  /// Ends the action and tells the student how it went. Anything but "Backup
  /// saved" is a dialog, which scrolls where a long snackbar does not fit; a
  /// snackbar when they have left the page.
  Future<void> _finish(
    ScaffoldMessengerState messenger,
    String? message,
  ) async {
    if (mounted) setState(() => _busy = null);
    if (message == null) return;
    if (message != BackupCopy.saved && mounted && _onScreen()) {
      return showNoticeDialog(context, message: message);
    }
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(messageSnackBar(message));
  }

  /// Saves a backup; what to tell the student, or null when they cancelled.
  Future<String?> _save(BackupService service, ErrorLog log) async {
    try {
      return switch (await service.backUp(stillWanted: _onScreen)) {
        BackupOutcome.saved => BackupCopy.saved,
        BackupOutcome.savedDateNotStored => BackupCopy.savedDateNotStored,
        BackupOutcome.cancelled => null,
      };
    } on Object catch (error, stack) {
      return _failed(log, error, stack);
    }
  }

  Future<void> _backUp() async {
    if (_busy != null) return;
    setState(() => _busy = _Action.backUp);
    // All read before the first wait: the page may be gone when it ends.
    final service = ref.read(backupServiceProvider);
    final log = ref.read(errorLogProvider);
    final messenger = ScaffoldMessenger.of(context);
    await _finish(messenger, await _save(service, log));
  }

  Future<void> _restore() async {
    if (_busy != null) return;
    setState(() => _busy = _Action.restore);
    final service = ref.read(backupServiceProvider);
    final log = ref.read(errorLogProvider);
    final replaced = ref.read(dataReplacedProvider);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    String? problem;
    try {
      final document = await service.pick();
      if (document == null || !mounted || !_onScreen()) return;
      // A restore rebuilds the app, so a form on any tab would lose its edits.
      if (UnsavedChangesGuard.hasAnyUnsaved &&
          !await confirmDiscardChanges(context)) {
        return;
      }
      // _confirm asks nothing once the student has left the page.
      if (!await _confirm(document, service, log) || !mounted) return;
      // "Backup saved" may still be up; it is of the data being replaced.
      messenger.clearSnackBars();
      showBlockingProgress(context, BackupCopy.restoring);
      try {
        await service.restore(document);
      } on Object {
        navigator.pop();
        rethrow;
      }
      replaced();
    } on Object catch (error, stack) {
      problem = _failed(log, error, stack);
    } finally {
      await _finish(messenger, problem);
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
      if (!mounted || !_onScreen()) return false;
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
      if (choice == null || !_onScreen()) return false;
      if (choice == ReplaceChoice.replace) return true;
      note = await _save(service, log);
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = ref.watch(lastBackupProvider);
    final zone = ref.watch(zoneConverterProvider);
    final gutter = pageGutter(context);
    return DetailScaffold(
      title: BackupCopy.title,
      body: SettingsColumn(
        children: [
          // Nothing until it is read: "Never" shown while loading would be a
          // lie.
          if (last.hasValue)
            // Rebuilds on return to the app: the zone and the year may differ.
            ClockBuilder(
              wake: (_) => null,
              builder: (context, now) {
                final at = last.value;
                return SettingsSection(
                  tiles: [
                    SettingsTile(
                      title: at == null
                          ? BackupCopy.never
                          : BackupCopy.last(
                              formatPastCivilDate(
                                zone.fromInstant(at).date,
                                today: zone
                                    .fromInstant(now.millisecondsSinceEpoch)
                                    .date,
                              ),
                            ),
                    ),
                  ],
                );
              },
            )
          else if (last.hasError)
            ErrorState(
              error: last.error!,
              onRetry: () => ref.invalidate(lastBackupProvider),
            ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: gutter,
              vertical: Space.lg,
            ),
            child: AppButton.filled(
              label: BackupCopy.backUpNow,
              busy: _busy == _Action.backUp,
              expand: true,
              onPressed: _busy == null ? _backUp : null,
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Space.lg),
            child: AppButton.secondary(
              label: BackupCopy.restore,
              busy: _busy == _Action.restore,
              expand: true,
              onPressed: _busy == null ? _restore : null,
            ),
          ),
        ],
      ),
    );
  }
}
