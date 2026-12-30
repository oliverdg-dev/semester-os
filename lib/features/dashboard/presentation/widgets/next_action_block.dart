import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/widgets/app_button.dart';

/// Today's single visual anchor (DESIGN_SYSTEM §7, UX_FLOWS §3): what to do
/// next, one supporting line and at most one primary action. It sits at the
/// top of Today on the page gutter. Its headline is one step above every
/// other content heading so it reads first at a glance.
class NextActionBlock extends StatelessWidget {
  const NextActionBlock({
    super.key,
    required this.headline,
    this.supporting,
    this.spokenSupporting,
    this.supportingWidget,
    this.detail,
    this.primary,
    this.secondary = const [],
  }) : assert((supporting == null) != (supportingWidget == null));

  final String headline;

  /// The supporting line as text, or [supportingWidget] when it ticks.
  final String? supporting;

  /// What a screen reader says instead of [supporting].
  final String? spokenSupporting;
  final Widget? supportingWidget;

  /// A second line under [supporting] (a date with its distance), on its own
  /// line so a date never wraps mid-way.
  final String? detail;

  /// The only filled button on Today.
  final NextActionButton? primary;

  /// Text buttons beside it ("Complete", "Skip", "Open Plan").
  final List<NextActionButton> secondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(headline, style: theme.textTheme.headlineSmall),
        ),
        const SizedBox(height: Space.xs),
        supportingWidget ??
            Text(
              supporting!,
              semanticsLabel: spokenSupporting,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        if (detail != null)
          Text(
            detail!,
            style: context.appText.numeric.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        if (primary != null || secondary.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          Wrap(
            // Text buttons have no side padding; the gap separates them.
            spacing: Space.lg,
            runSpacing: Space.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (primary != null)
                AppButton.filled(
                  label: primary!.label,
                  onPressed: primary!.onPressed,
                ),
              for (final b in secondary)
                AppButton.text(label: b.label, onPressed: b.onPressed),
            ],
          ),
        ],
      ],
    );
  }
}

/// A button of the block. A null [onPressed] shows it disabled (an action is
/// running).
class NextActionButton {
  const NextActionButton(this.label, this.onPressed);

  final String label;
  final VoidCallback? onPressed;
}
