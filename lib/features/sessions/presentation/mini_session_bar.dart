import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/text_widths.dart';
import '../domain/session_timing.dart';
import 'session_actions.dart';
import 'session_copy.dart';
import 'working_session_builder.dart';

/// The mini session bar (UX_FLOWS §7, DESIGN_SYSTEM §7): above the navigation
/// while a session is running or paused, or parked past its end (which reads
/// as paused), on every screen but Today and the timer. One row: a status
/// icon, the task over its studied minutes, and Pause or Resume; a tap on the
/// task opens the timer. Where the text beside the button would split a word,
/// the button goes under it and the task takes one line. It shows nothing when
/// no session is in progress, so it takes no room then.
///
/// Where the window is short ([WidthClass.compactMaxHeight]), or large text
/// leaves it too little height, the task and the minutes share one line and the
/// task is cut with an ellipsis (a screen reader still hears all of it). Minutes
/// too wide to sit beside the task go under it, each on its own line.
///
/// It reads the same session as Today's next-action block ([workingSession])
/// and lives in the shell, so it survives navigation; after a restart it is
/// right because the session comes from the database. A screen reader hears
/// whole minutes, not every second.
class MiniSessionBar extends ConsumerWidget {
  static const double _maxHeightShare = 0.35;

  /// Window height each step of text scale needs to keep the two-line bar.
  static const double _heightPerTextScale = 240;

  /// The short bar cannot hold the task, the minutes and the button at more.
  static const double _oneLineMaxTextScale = 1.6;

  static const double _oneLineMinutesWidth = 360;

  static const double _iconSize = 20;

  /// The most the bar takes in this window, the system inset not counted. The
  /// bar is held to it, so a snackbar can count on it.
  static double maxHeightIn(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final scaler = MediaQuery.textScalerOf(context);
    final most = height * _maxHeightShare;
    if (!_oneLine(height, scaler.scale(16) / 16)) return most;
    final short = scaler.clamp(maxScaleFactor: _oneLineMaxTextScale);
    double line(TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(style: style),
        textDirection: TextDirection.ltr,
        textScaler: short,
      );
      final height = painter.preferredLineHeight.ceilToDouble();
      painter.dispose();
      return height;
    }

    // The task's line, and the minutes under it: on two lines only where the
    // window is narrow or the text large enough to wrap them.
    final width =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    final wraps = scaler.scale(16) > 16 || width < _oneLineMinutesWidth;
    final lines =
        line(Theme.of(context).textTheme.bodyLarge) +
        (wraps ? 2 : 1) * line(context.appText.numericSmall) +
        2 * Space.sm;
    return math.min(most, math.max(Space.iosMinTarget + Space.xs * 2, lines));
  }

  /// Whether the task and its minutes share one line.
  static bool _oneLine(double height, double textScale) =>
      height <
      math.max(WidthClass.compactMaxHeight, _heightPerTextScale * textScale);

  /// Whether the button beside the text leaves a word of it less room than it
  /// needs.
  static bool _splitsAWord(
    BuildContext context,
    double width,
    String title,
    String minutes,
    TextStyle minutesStyle,
    String button,
  ) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final label = textWidths(
      context,
      button,
      ios
          ? CupertinoTheme.of(context).textTheme.actionTextStyle
                .copyWith(fontFamily: kIosSystemFontFamily)
          : theme.textTheme.labelLarge,
    ).line;
    // The side padding of `AppButton.text`: Material's shrinks as text grows,
    // so this is its most.
    final buttonWidth = math.max(
      Space.iosMinTarget,
      label + 2 * (ios ? Space.lg : Space.md),
    );
    final room =
        width - buttonWidth - Space.xs - 2 * Space.lg - _iconSize - Space.md;
    return textWidths(context, title, theme.textTheme.bodyLarge).word > room ||
        textWidths(context, minutes, minutesStyle).word > room;
  }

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
        final height = MediaQuery.sizeOf(context).height;
        final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final oneLine = _oneLine(height, textScale);
        final timeStyle = context.appText.numericSmall.copyWith(
          color: scheme.onSurfaceVariant,
        );
        final time = Text(line, style: timeStyle);
        final button = AppButton.text(
          label: running ? SessionCopy.pause : SessionCopy.resume,
          flush: false,
          onPressed: busy
              ? null
              : () => running
                    ? actions.pause(session.id)
                    : actions.resume(session),
        );
        Widget info({required bool stacked}) => Semantics(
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
                // Stacked, the button's own padding is the space below.
                padding: EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.sm,
                  Space.lg,
                  stacked ? 0 : Space.sm,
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
                      size: _iconSize,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: oneLine
                          ? _ShortText(
                              title: working.title,
                              minutes: line,
                              minutesStyle: timeStyle,
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  working.title,
                                  maxLines: stacked ? 1 : null,
                                  overflow: stacked
                                      ? TextOverflow.ellipsis
                                      : null,
                                  style: theme.textTheme.bodyLarge,
                                ),
                                time,
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final hasButton = running || working.canResume;
        final bar = Material(
          color: scheme.surfaceContainerHigh,
          shape: Border(
            top: BorderSide(color: scheme.outlineVariant, width: 0.5),
          ),
          // The surface reaches the window edge; the text and the button stay
          // clear of the gesture area and of side insets.
          child: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (inside, constraints) {
                // The short bar holds the task to one line instead.
                final stacked =
                    hasButton &&
                    !oneLine &&
                    _splitsAWord(
                      inside,
                      constraints.maxWidth,
                      working.title,
                      line,
                      timeStyle,
                      running ? SessionCopy.pause : SessionCopy.resume,
                    );
                return ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeightIn(context)),
                  // A long title (or a large text size) never pushes the page
                  // away: the bar stops at [maxHeightIn] and its task text
                  // scrolls. One Flex for both arrangements, so the keyboard
                  // focus survives the change.
                  child: Flex(
                    direction: stacked ? Axis.vertical : Axis.horizontal,
                    mainAxisSize: stacked ? MainAxisSize.min : MainAxisSize.max,
                    crossAxisAlignment: stacked
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        fit: stacked ? FlexFit.loose : FlexFit.tight,
                        child: SingleChildScrollView(
                          child: info(stacked: stacked),
                        ),
                      ),
                      if (hasButton)
                        Padding(
                          // Under the text, in line with its margin: at large
                          // text Material's own side padding is only 4.
                          padding: EdgeInsetsDirectional.only(
                            end: stacked && !ios ? Space.md : 0,
                          ),
                          child: button,
                        ),
                      const SizedBox(width: Space.xs),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        // Always wrapped: a wrapper that came and went would rebuild the bar
        // and drop the keyboard focus.
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: oneLine ? _oneLineMaxTextScale : double.infinity,
          child: bar,
        );
      },
    );
  }
}

/// The task and its minutes in a short window: side by side while the minutes
/// fit their [_timeShare] whole, else one under the other. Minutes wider than
/// the whole column shrink to it, never under their size at text 1.0: past
/// that they wrap.
class _ShortText extends StatelessWidget {
  const _ShortText({
    required this.title,
    required this.minutes,
    required this.minutesStyle,
  });

  static const double _timeShare = 0.6;

  final String title;
  final String minutes;
  final TextStyle minutesStyle;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final task = Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      );
      final time = Text(minutes, style: minutesStyle);
      if (textWidths(context, minutes, minutesStyle).line <=
          constraints.maxWidth * _timeShare) {
        return Row(
          children: [
            Expanded(child: task),
            const SizedBox(width: Space.sm),
            time,
          ],
        );
      }
      final size = minutesStyle.fontSize!;
      // At least 1: under it the minutes would wrap in less than the column.
      final textScale = math.max(
        1,
        MediaQuery.textScalerOf(context).scale(size) / size,
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          task,
          FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth * textScale,
              ),
              child: time,
            ),
          ),
        ],
      );
    },
  );
}
