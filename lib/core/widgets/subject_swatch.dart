import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';

/// The small color dot next to a subject name (DESIGN_SYSTEM §2). Decorative:
/// the subject's name always sits beside it, so it is excluded from semantics.
class SubjectSwatch extends StatelessWidget {
  const SubjectSwatch({super.key, required this.colorIndex, this.size = 12});

  final int colorIndex;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.semantic.subjects;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors[colorIndex.clamp(0, colors.length - 1)],
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(dimension: size),
      ),
    );
  }
}

/// A subject in a session row (DESIGN_SYSTEM §7): its swatch beside its name.
class SubjectLine extends StatelessWidget {
  const SubjectLine({super.key, required this.name, required this.colorIndex});

  final String name;
  final int colorIndex;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SubjectSwatch(colorIndex: colorIndex),
      const SizedBox(width: Space.xs),
      Flexible(child: Text(name, style: Theme.of(context).textTheme.bodySmall)),
    ],
  );
}
