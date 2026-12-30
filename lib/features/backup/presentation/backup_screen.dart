import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/clock_builder.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/settings_list.dart';
import '../application/backup_providers.dart';
import 'backup_import_flow.dart';

/// Copy of Settings > Backup (UX_FLOWS §10).
abstract final class BackupCopy {
  static const title = 'Backup';
  static const never = 'Never backed up';
  static const backUpNow = 'Back up now';

  /// Today's reminder (UX_FLOWS §10); its other button is [backUpNow].
  static const nudgeTitle = 'Back up your semester';
  static const nudgeMessage = 'Keep a copy in case you lose this device.';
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

class _BackupScreenState extends ConsumerState<BackupScreen> with BackupImport {
  /// The action under way. Held by this page only: a dialog that never
  /// answers (spike L4) is left behind by going back.
  _Action? _busy;

  Future<void> _finish(
    ScaffoldMessengerState messenger,
    String? message,
  ) async {
    if (mounted) setState(() => _busy = null);
    await showOutcome(messenger, message);
  }

  Future<void> _backUp() async {
    if (_busy != null) return;
    setState(() => _busy = _Action.backUp);
    // All read before the first wait: the page may be gone when it ends.
    final service = ref.read(backupServiceProvider);
    final log = ref.read(errorLogProvider);
    final messenger = ScaffoldMessenger.of(context);
    await _finish(messenger, await saveBackup(service, log));
  }

  Future<void> _restore() async {
    if (_busy != null) return;
    setState(() => _busy = _Action.restore);
    final messenger = ScaffoldMessenger.of(context);
    await _finish(messenger, await importBackup());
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
            padding: EdgeInsets.fromLTRB(gutter, Space.lg, gutter, 0),
            child: Text(
              BackupCopy.nudgeMessage,
              style: Theme.of(context).textTheme.bodySmall,
            ),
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
