import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import 'app_button.dart';

/// The single non-modal banner slot of Today and Plan (DESIGN_SYSTEM §7, §8):
/// an icon, a title, one calm sentence and, when [onAction] is given, one
/// button, with a quieter second one when [onDismiss] is given. Level
/// "attention", or the calmer "info": the container and ink come from that
/// level's tokens and the icon and the words carry the meaning, never color
/// alone.
///
/// A screen reader hears the title once when the banner appears (or changes to
/// another one), not on rebuilds: a live region on Android, an announcement on
/// iOS. With a [subject], "once" holds for the whole app (Today and Plan show
/// the same one) until [BannerAnnouncements.forget] says it went away.
class AttentionBanner extends ConsumerStatefulWidget {
  const AttentionBanner({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.busy = false,
    this.icon = Icons.update,
    this.iosIcon = CupertinoIcons.arrow_2_circlepath,
    this.subject,
    this.info = false,
    this.dismissLabel,
    this.onDismiss,
  }) : assert((actionLabel == null) == (onAction == null)),
       assert((dismissLabel == null) == (onDismiss == null));

  final String title;
  final String message;
  final String? actionLabel;

  /// Null while [busy] or when the banner has no action.
  final VoidCallback? onAction;

  /// The action is running (inline progress, button disabled).
  final bool busy;

  /// The level's icon (DESIGN_SYSTEM §8); "plan needs attention" by default.
  final IconData icon;
  final IconData iosIcon;

  /// What the banner is about, when more than this one place can show it.
  final BannerSubject? subject;

  /// Neutral information rather than something to look at (DESIGN_SYSTEM §8).
  final bool info;

  final String? dismissLabel;
  final VoidCallback? onDismiss;

  @override
  ConsumerState<AttentionBanner> createState() => _AttentionBannerState();
}

enum BannerSubject { planAttention, overdue, reviewFailure, backupReminder }

/// What a screen reader has been told, app-wide. A banner asks before it
/// speaks; the owner of a subject [forget]s it when the condition clears.
class BannerAnnouncements {
  final _said = <BannerSubject, Set<String>>{};

  bool claim(BannerSubject subject, String title) =>
      (_said[subject] ??= {}).add(title);

  void forget(BannerSubject subject) => _said.remove(subject);
}

final bannerAnnouncementsProvider = Provider<BannerAnnouncements>(
  (_) => BannerAnnouncements(),
);

class _AttentionBannerState extends ConsumerState<AttentionBanner> {
  /// The title this banner is on screen with; null while its page is hidden.
  String? _shown;

  /// This appearance is the one that speaks: a live region only then, or
  /// Android would read a second tab's copy as it comes into view.
  bool _speaks = false;

  void _announce() {
    // Off for a tab that is not the current one.
    if (!TickerMode.valuesOf(context).enabled) {
      _shown = null;
      _speaks = false;
      return;
    }
    if (_shown == widget.title) return;
    _shown = widget.title;
    final subject = widget.subject;
    _speaks =
        subject == null ||
        ref.read(bannerAnnouncementsProvider).claim(subject, widget.title);
    if (!_speaks) return;
    if (!isCupertinoPlatform(Theme.of(context).platform)) return;
    SemanticsService.sendAnnouncement(
      View.of(context),
      widget.title,
      Directionality.of(context),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _announce();
  }

  @override
  void didUpdateWidget(AttentionBanner old) {
    super.didUpdateWidget(old);
    _announce();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final semantic = context.semantic;
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: widget.info
              ? semantic.infoContainer
              : semantic.attentionContainer,
          borderRadius: const BorderRadius.all(Radii.block),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    ios ? widget.iosIcon : widget.icon,
                    color: widget.info ? semantic.info : semantic.attention,
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          liveRegion: !ios && _speaks,
                          child: Text(
                            widget.title,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        const SizedBox(height: Space.xs),
                        Text(widget.message, style: theme.textTheme.bodyMedium),
                      ],
                    ),
                  ),
                ],
              ),
              if (widget.actionLabel != null) ...[
                const SizedBox(height: Space.md),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    AppButton.secondary(
                      label: widget.actionLabel!,
                      onPressed: widget.busy ? null : widget.onAction,
                    ),
                    if (widget.dismissLabel != null)
                      AppButton.text(
                        label: widget.dismissLabel!,
                        onPressed: widget.onDismiss,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
