import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';

/// A short, mutually exclusive choice shown as a segmented control (BD6): the
/// iOS sliding segmented control, or a Material 3 `SegmentedButton`. Fills the
/// available width; labels wrap rather than overflow at large text sizes.
class AdaptiveSegmentedControl<T extends Object> extends StatelessWidget {
  const AdaptiveSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.semanticLabel,
  });

  /// Value and label of each segment, in order.
  final List<(T, String)> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final control = isCupertinoPlatform(theme.platform)
        ? CupertinoSlidingSegmentedControl<T>(
            groupValue: selected,
            // iOS: the selected segment is the lighter one. In light that is
            // the surface; in dark the surface is darker than the track, so
            // the thumb is the track lifted toward the outline.
            thumbColor: theme.brightness == Brightness.light
                ? theme.colorScheme.surface
                : Color.alphaBlend(
                    theme.colorScheme.outline.withValues(alpha: 0.75),
                    theme.colorScheme.surfaceContainerHighest,
                  ),
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            onValueChanged: (value) {
              if (value != null) onChanged(value);
            },
            children: {
              for (final (value, label) in segments)
                // At least 44 pt tall: the system control is 32 pt, which
                // fails the iOS tap-target guideline.
                value: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: Space.iosMinTarget,
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.md,
                        vertical: Space.sm,
                      ),
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: kIosSystemFontFamily,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
            },
          )
        : SegmentedButton<T>(
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            segments: [
              for (final (value, label) in segments)
                ButtonSegment<T>(value: value, label: Text(label)),
            ],
            selected: {selected},
            onSelectionChanged: (set) => onChanged(set.single),
          );
    return Semantics(
      container: true,
      label: semanticLabel,
      child: SizedBox(width: double.infinity, child: control),
    );
  }
}
