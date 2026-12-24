import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/widgets/app_button.dart';
import '../domain/session_timing.dart';
import 'session_actions.dart';
import 'session_copy.dart';
import 'working_session_builder.dart';

/// The mini session bar (UX_FLOWS §7, DESIGN_SYSTEM §7): above the navigation
/// while a session is running or paused, or parked past its end (which reads
/// as paused), on every screen but Today and the timer. One row: a status
/// icon, the task, the studied minutes and Pause or Resume; a tap on the task
/// opens the timer. It shows nothing when no session is in progress, so it
/// takes no room then.
///
/// It reads the same session as Today's next-action block ([workingSession])
/// and lives in the shell, so it survives navigation; after a restart it is
/// right because the session comes from the database. A screen reader hears
/// whole minutes, not every second.
class MiniSessionBar extends ConsumerWidget {
  static const double _maxHeightShare = 0.35;

  const MiniSessionBar({super.key, required this.onOpen});

  /// Opens the timer.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(sessionBusyProvider);
    return WorkingSessionBuilder(
      builder: (context, now, working, loaded) {
        if (working == null) return const SizedBox.shrink();
        final session = working.session;
        final nowMs = now.toUtc().millisecondsSinceEpoch;
        final running = session.status == SessionStatus.active;
        final seconds = elapsedSeconds(session, nowMs);
        final planned = formatMinutes(session.plannedMinutes);
        final theme = Theme.of(context);
        final ios = isCupertinoPlatform(theme.platform);
        final scheme = theme.colorScheme;
        final actions = SessionActions(context, ref, (_) => working.title);
        final studied = formatMinutes(seconds ~/ 60);
        final line = running ? '$studied of $planned' : '$studied so far';
        final spoken =
            '${running ? SessionCopy.studying : SessionCopy.paused} '
            '${working.title}, ${spokenDurations(line)}';
        final info = Semantics(
          container: true,
          button: true,
          label: '$spoken. ${SessionCopy.miniBarOpen}',
          excludeSemantics: true,
          onTap: onOpen,
          child: InkWell(
            onTap: onOpen,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: Space.iosMinTarget + Space.xs * 2,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.lg,
                  vertical: Space.sm,
                ),
                child: Row(
                  children: [
                    Icon(
                      running
                          ? (ios
                                ? CupertinoIcons.play_circle
                                : Icons.play_circle_outline)
                          : (ios
                                ? CupertinoIcons.pause_circle
                                : Icons.pause_circle_outline),
                      size: 20,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(working.title, style: theme.textTheme.bodyLarge),
                          Text(
                            line,
                            style: context.appText.numericSmall.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final button = AppButton.text(
          label: running ? SessionCopy.pause : SessionCopy.resume,
          flush: false,
          onPressed: busy
              ? null
              : () => running
                    ? actions.pause(session.id)
                    : actions.resume(session),
        );
        return Material(
          color: scheme.surfaceContainerHigh,
          shape: Border(
            top: BorderSide(color: scheme.outlineVariant, width: 0.5),
          ),
          // The surface reaches the window edge; the text and the button stay
          // clear of the gesture area and of side insets.
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * _maxHeightShare,
              ),
              // A long title (or a large text size) never pushes the page
              // away: the bar stops at a share of the window and its task
              // text scrolls.
              child: Row(
                children: [
                  Expanded(child: SingleChildScrollView(child: info)),
                  button,
                  const SizedBox(width: Space.xs),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
