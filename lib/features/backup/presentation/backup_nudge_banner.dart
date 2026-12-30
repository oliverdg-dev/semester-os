import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/widgets/attention_banner.dart';
import '../../../core/widgets/failure_feedback.dart';
import '../application/backup_providers.dart';
import 'backup_screen.dart';

/// Today's backup reminder (E11). "Back up now" opens Settings > Backup, which
/// owns the save dialog and says how it ended; "Later" puts the reminder away.
class BackupNudgeBanner extends ConsumerStatefulWidget {
  const BackupNudgeBanner({super.key});

  @override
  ConsumerState<BackupNudgeBanner> createState() => _BackupNudgeBannerState();
}

class _BackupNudgeBannerState extends ConsumerState<BackupNudgeBanner> {
  bool _storing = false;
  bool _opening = false;

  void _open() {
    // Once the new page is up this one is no longer current; until that frame
    // the flag stops a second tap from opening it twice.
    if (_opening || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _opening = true;
    context.pushNamed(Routes.backupHere(context));
    WidgetsBinding.instance.addPostFrameCallback((_) => _opening = false);
  }

  Future<void> _later() async {
    // Two taps in one frame.
    if (_storing) return;
    _storing = true;
    // A keyboard may be on a button that is about to go. Focus elsewhere, or
    // none at all (a touch), is left as it is.
    final focused = FocusManager.instance.primaryFocus;
    final here =
        focused?.context?.findAncestorStateOfType<_BackupNudgeBannerState>() ==
        this;
    try {
      await ref.read(backupRepositoryProvider).dismissNudge();
      // On to the control after the banner, not back to the one before it.
      if (mounted && here && focused!.hasPrimaryFocus) focused.nextFocus();
    } on Object catch (error, stack) {
      if (mounted) reportFailure(context, ref, error, stack);
    } finally {
      // After the next frame: the taps of this one are still the same tap.
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => _storing = false)
        ..ensureVisualUpdate();
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.lg),
    child: AttentionBanner(
      subject: BannerSubject.backupReminder,
      info: true,
      title: BackupCopy.nudgeTitle,
      message: BackupCopy.nudgeMessage,
      actionLabel: BackupCopy.backUpNow,
      onAction: _open,
      dismissLabel: BackupCopy.later,
      onDismiss: _later,
      icon: Icons.backup_outlined,
      iosIcon: CupertinoIcons.cloud_upload,
    ),
  );
}
