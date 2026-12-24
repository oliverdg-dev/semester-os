import 'package:flutter/material.dart';

import '../../app/theme/tokens.dart';
import 'app_button.dart';
import 'page_scaffold.dart';

/// Headline, one sentence and at most one action (DESIGN_SYSTEM §7), placed at
/// the top of the page on the gutter, where the content will appear once it
/// exists, so the layout does not jump. The action is omitted until the
/// feature behind it exists: every visible control works.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.headline,
    required this.message,
    this.actionLabel,
    this.onAction,
  }) : assert((actionLabel == null) == (onAction == null));

  final String headline;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(headline, style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: Space.xs),
          Text(
            message,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (onAction != null) ...[
            const SizedBox(height: Space.lg),
            AppButton.filled(label: actionLabel!, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}

/// An [EmptyState] that is a page's whole body ("this is gone"): on the page
/// gutter, clear of side insets, and it scrolls when the window is shorter than
/// the words.
class EmptyStatePage extends StatelessWidget {
  const EmptyStatePage({
    super.key,
    required this.headline,
    required this.message,
  });

  final String headline;
  final String message;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        primary: false,
        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Space.lg),
        child: EmptyState(headline: headline, message: message),
      ),
    );
  }
}
