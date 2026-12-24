import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/widgets/form_widgets.dart';

/// The 10-color subject palette as a row of swatches (DESIGN_SYSTEM §2). The
/// selected swatch carries a check mark, and each swatch is announced by its
/// color name, so the choice never depends on seeing the color.
class SubjectColorPicker extends StatelessWidget {
  const SubjectColorPicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final int selected;
  final ValueChanged<int> onChanged;

  static const label = 'Color';

  @override
  Widget build(BuildContext context) {
    final colors = context.semantic.subjects;
    final scheme = Theme.of(context).colorScheme;
    final cupertino = isCupertinoPlatform(Theme.of(context).platform);
    return LabeledField(
      label: label,
      child: Wrap(
        children: [
          for (var i = 0; i < colors.length; i++)
            Semantics(
              button: true,
              selected: i == selected,
              label: AppPalette.subjectNames[i],
              excludeSemantics: true,
              onTap: () => onChanged(i),
              // The field's fill is opaque: the focus highlight needs a
              // surface of its own above it.
              child: Material(
                type: MaterialType.transparency,
                child: InkResponse(
                  onTap: () => onChanged(i),
                  radius: 28,
                  child: SizedBox.square(
                    dimension: 48,
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors[i],
                          shape: BoxShape.circle,
                          border: i == selected
                              ? Border.all(color: scheme.onSurface, width: 2)
                              : null,
                        ),
                        child: SizedBox.square(
                          dimension: 32,
                          child: i == selected
                              ? Icon(
                                  cupertino
                                      ? CupertinoIcons.check_mark
                                      : Icons.check,
                                  size: 18,
                                  color: scheme.surface,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
