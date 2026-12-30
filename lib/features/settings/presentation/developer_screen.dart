import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/dev/dev_tools.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/errors/failure.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/adaptive_dialogs.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/settings_list.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../../../core/widgets/unsaved_changes_guard.dart';
import '../../backup/application/backup_providers.dart';
import '../../backup/domain/backup_document.dart';

/// Copy of Settings > Developer (UX_FLOWS §14).
abstract final class DeveloperCopy {
  static const title = 'Developer';
  static const settingsSubtitle = 'Test tools for debug builds';
  static const seed = 'Seed sample semester';
  static const seedSubtitle = 'Dated around 12 October 2026';
  static const seedQuestion = 'Replace your data with the sample semester?';
  static const replace = 'Replace';
  static const reset = 'Reset database';
  static const resetSubtitle = 'Start again as a new install';
  static const resetQuestion = 'Reset the database?';
  static const resetConfirm = 'Reset';
  static const kept = 'Your current data stays saved as a file on this device.';
  static const clock = 'Clock offset';
  static const recovery = 'Force recovery screen';
  static const recoverySubtitle = 'Close and reopen the app to come back';
  static const dump = 'Dump database to JSON';
  static const dumpSubtitle = 'Every table, deleted rows included';
  static const dumped = 'Database saved';

  /// Named like a backup so the clean-up of dialog leftovers covers it.
  static const dumpFileName = '${backupFileNamePrefix}dump.json';

  static String choice(DevClock clock) => switch (clock) {
    DevClock.off => 'Off',
    DevClock.oneDay => '+1 day',
    DevClock.threeDays => '+3 days',
    DevClock.sunday => 'Sunday 20:00',
  };

  static String clockSubtitle(DevClock clock) =>
      '${choice(clock)}. Ends when the app closes.';
}

/// Settings > Developer. Debug builds only: its route and row are behind
/// `kDebugMode`.
class DeveloperScreen extends ConsumerStatefulWidget {
  const DeveloperScreen({super.key});

  @override
  ConsumerState<DeveloperScreen> createState() => _DeveloperScreenState();
}

class _DeveloperScreenState extends ConsumerState<DeveloperScreen> {
  /// One action at a time: a second tap must not seed or reset twice.
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } on Object catch (error, stack) {
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      _busy = false;
    }
  }

  /// False when the student keeps a form that rebuilding the app would drop.
  Future<bool> _mayRebuild() async =>
      mounted &&
      (!UnsavedChangesGuard.hasAnyUnsaved ||
          await confirmDiscardChanges(context));

  Future<void> _seed(DevHost host) async {
    final full = await hasUserData(ref.read(appDatabaseProvider));
    if (!await _mayRebuild() || !mounted) return;
    if (full &&
        !await showConfirmDialog(
          context,
          title: DeveloperCopy.seedQuestion,
          message: DeveloperCopy.kept,
          confirmLabel: DeveloperCopy.replace,
        )) {
      return;
    }
    await host.startOver(reset: full, seed: true);
  }

  Future<void> _reset(DevHost host) async {
    if (!await _mayRebuild() || !mounted) return;
    if (!await showConfirmDialog(
      context,
      title: DeveloperCopy.resetQuestion,
      message: DeveloperCopy.kept,
      confirmLabel: DeveloperCopy.resetConfirm,
    )) {
      return;
    }
    await host.startOver(reset: true, seed: false);
  }

  Future<void> _clock(DevHost host) async {
    final chosen = await showOptionPicker<DevClock>(
      context,
      title: DeveloperCopy.clock,
      options: [
        for (final c in DevClock.values)
          AdaptiveAction(
            label: DeveloperCopy.choice(c),
            value: c,
            isSelected: c == host.clock,
          ),
      ],
    );
    if (chosen == null || chosen == host.clock) return;
    if (!await _mayRebuild() || !mounted) return;
    // From the real time, never from an offset already in force.
    host.setClock(
      chosen,
      devClockOffset(chosen, clock.now(), ref.read(zoneConverterProvider)),
    );
  }

  Future<void> _recovery() async {
    if (!await _mayRebuild() || !mounted) return;
    // The path real corruption takes; the file itself is healthy.
    ref.read(errorLogProvider).record(const DatabaseRuntimeCorruptFailure());
  }

  Future<void> _dump() async {
    final gateway = ref.read(backupFileGatewayProvider);
    final messenger = ScaffoldMessenger.of(context);
    final json = await dumpDatabase(ref.read(appDatabaseProvider));
    await gateway.deleteLeftovers();
    if (!mounted) return;
    final saved = await gateway.save(
      utf8.encode(json),
      fileName: DeveloperCopy.dumpFileName,
    );
    if (!saved || !messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(messageSnackBar(DeveloperCopy.dumped));
  }

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(devHostProvider);
    VoidCallback? withHost(Future<void> Function(DevHost) action) =>
        host == null ? null : () => _run(() => action(host));
    return DetailScaffold(
      title: DeveloperCopy.title,
      body: SettingsColumn(
        children: [
          SettingsSection(
            tiles: [
              SettingsTile(
                title: DeveloperCopy.seed,
                subtitle: DeveloperCopy.seedSubtitle,
                icon: Icons.science_outlined,
                iosIcon: CupertinoIcons.lab_flask,
                isAction: true,
                onTap: withHost(_seed),
              ),
              SettingsTile(
                title: DeveloperCopy.reset,
                subtitle: DeveloperCopy.resetSubtitle,
                icon: Icons.restart_alt,
                iosIcon: CupertinoIcons.arrow_2_circlepath,
                isAction: true,
                onTap: withHost(_reset),
              ),
              SettingsTile(
                title: DeveloperCopy.clock,
                subtitle: DeveloperCopy.clockSubtitle(
                  host?.clock ?? DevClock.off,
                ),
                icon: Icons.more_time,
                iosIcon: CupertinoIcons.time,
                onTap: withHost(_clock),
              ),
              SettingsTile(
                title: DeveloperCopy.recovery,
                subtitle: DeveloperCopy.recoverySubtitle,
                icon: Icons.healing,
                iosIcon: CupertinoIcons.bandage,
                isAction: true,
                onTap: () => _run(_recovery),
              ),
              SettingsTile(
                title: DeveloperCopy.dump,
                subtitle: DeveloperCopy.dumpSubtitle,
                icon: Icons.data_object,
                iosIcon: CupertinoIcons.doc_text,
                isAction: true,
                onTap: () => _run(_dump),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
