import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/errors/error_log.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/zone_converter.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/clock_builder.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/settings_list.dart';
import '../application/backup_providers.dart';
import '../application/backup_service.dart';

/// Copy of Settings > Backup (UX_FLOWS §10).
abstract final class BackupCopy {
  static const title = 'Backup';
  static const never = 'Never backed up';
  static const backUpNow = 'Back up now';
  static const saved = 'Backup saved';
  static const savedDateNotStored =
      "Backup saved. The last backup date couldn't be updated.";

  static String last(String date) => 'Last backup: $date';
}

/// Settings > Backup: when the last one was saved, and "Back up now".
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  /// Held by this page only: a dialog that never answers (spike L4) is left
  /// behind by going back.
  bool _busy = false;

  /// Whether this page is what the student is looking at: not left (it is
  /// still mounted while it slides away), covered, or in a hidden tab.
  bool _onScreen() =>
      mounted &&
      (ModalRoute.of(context)?.isCurrent ?? false) &&
      TickerMode.valuesOf(context).enabled;

  Future<void> _backUp() async {
    if (_busy) return;
    setState(() => _busy = true);
    // All read before the first wait: the page may be gone when it ends.
    final service = ref.read(backupServiceProvider);
    final log = ref.read(errorLogProvider);
    final messenger = ScaffoldMessenger.of(context);
    String? message;
    try {
      message = switch (await service.backUp(stillWanted: _onScreen)) {
        BackupOutcome.saved => BackupCopy.saved,
        BackupOutcome.savedDateNotStored => BackupCopy.savedDateNotStored,
        BackupOutcome.cancelled => null,
      };
    } on Object catch (error, stack) {
      final failure = recordFailure(log, error, stack);
      message = '${failure.userMessage} (${failure.code})';
    }
    if (message != null && messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    if (mounted) setState(() => _busy = false);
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
              busy: _busy,
              expand: true,
              onPressed: _busy ? null : _backUp,
            ),
          ),
        ],
      ),
    );
  }
}
