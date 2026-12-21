import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';

/// The single non-modal banner slot of Today and Plan (DESIGN_SYSTEM §7, §8):
/// an icon, a title, one calm sentence and, when [onAction] is given, one
/// button. Level "attention": the container and ink come from the attention
/// tokens and the icon and the words carry the meaning, never color alone.
class AttentionBanner extends StatelessWidget {
  const AttentionBanner({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.busy = false,
    this.icon = Icons.update,
    this.iosIcon = CupertinoIcons.arrow_2_circlepath,
  }) : assert((actionLabel == null) == (onAction == null));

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final semantic = context.semantic;
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: semantic.attentionContainer,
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
                  Icon(ios ? iosIcon : icon, color: semantic.attention),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(title, style: theme.textTheme.titleSmall),
                        ),
                        const SizedBox(height: Space.xs),
                        Text(message, style: theme.textTheme.bodyMedium),
                      ],
                    ),
                  ),
                ],
              ),
              if (actionLabel != null) ...[
                const SizedBox(height: Space.md),
                OutlinedButton(
                  onPressed: busy ? null : onAction,
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
