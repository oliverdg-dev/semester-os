import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import '../time/civil_format.dart';
import 'app_button.dart';
import 'grouped_list.dart';
import 'page_scaffold.dart';
import 'text_widths.dart';

/// Form building blocks (DESIGN_SYSTEM §9, §13). One API, two looks (BD6):
///
/// - Android: Material fields with a visible label above each, the error under
///   it in the capacity color with an icon (never color alone).
/// - iOS: inset grouped sections ([FormSection], [GroupedSection]) with
///   label-left, value-right rows, as the system Settings and Calendar apps
///   build their forms. Every iOS field lives inside a [FormSection].
///
/// Screens compose these and never branch on the platform themselves.

bool _ios(BuildContext context) =>
    isCupertinoPlatform(Theme.of(context).platform);

/// A label above [child] and, when [errorText] is set, the error below it.
/// On iOS the label is the small caption of a stacked row of a grouped
/// section.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.errorText,
    this.helperText,
    this.childAnnouncesLabel = false,
  });

  final String label;
  final Widget child;
  final String? errorText;
  final String? helperText;

  /// [child] announces the label itself (a text field), so the visible label
  /// is not read a second time.
  final bool childAnnouncesLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = _ios(context);
    final labelStyle = ios
        ? context.appText.iosCaption
        : theme.textTheme.labelLarge;
    final helperStyle = ios
        ? context.appText.iosCaption
        : theme.textTheme.bodySmall;
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: Space.xs),
          child: childAnnouncesLabel
              ? ExcludeSemantics(child: Text(label, style: labelStyle))
              : Text(label, style: labelStyle),
        ),
        child,
        if (errorText != null) FieldError(message: errorText!),
        if (errorText == null && helperText != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(
              helperText!,
              semanticsLabel: spokenDurations(helperText!),
              style: helperStyle,
            ),
          ),
      ],
    );
    // A text field brings its own 12 pt of padding, so the row adds none below.
    return ios
        ? GroupedRow.content(
            padding: EdgeInsets.fromLTRB(
              Space.lg,
              Space.sm,
              Space.lg,
              childAnnouncesLabel ? 0 : Space.sm,
            ),
            child: column,
          )
        : column;
  }
}

/// The message under an invalid field: icon and text in the capacity color.
class FieldError extends StatelessWidget {
  const FieldError({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final color = context.semantic.capacity;
    final ios = _ios(context);
    final style = ios
        ? context.appText.iosCaption
        : Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              ios ? CupertinoIcons.exclamationmark_circle : Icons.error_outline,
              size: 18,
              color: color,
            ),
            const SizedBox(width: Space.xs),
            Expanded(
              child: Text(
                message,
                semanticsLabel: spokenText(message),
                style: style?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A single-line (or multi-line) text input: a Material field on Android, a
/// borderless field in a grouped row on iOS. Labelled and showing [errorText]
/// below.
///
/// [inline] puts the label left and a short value right (a number such as an
/// estimate, with its [unit] after it): a trailing field in a row on iOS, a
/// field with a suffix on Android. On iOS the whole row is the tap target; at
/// large text sizes the label moves above the value so it never truncates.
class AdaptiveTextField extends StatefulWidget {
  const AdaptiveTextField({
    super.key,
    required this.label,
    required this.controller,
    this.errorText,
    this.helperText,
    this.autofocus = false,
    this.textInputAction = TextInputAction.next,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.sentences,
    this.onChanged,
    this.onSubmitted,
    this.maxLines = 1,
    this.leading,
    this.focusNode,
    this.inline = false,
    this.unit,
    this.unitSpoken,
  });

  final String label;
  final TextEditingController controller;
  final String? errorText;
  final String? helperText;
  final bool autofocus;
  final TextInputAction textInputAction;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int? maxLines;

  /// A control left of the field on the same row, under the label (the
  /// checkbox of a milestone).
  final Widget? leading;
  final FocusNode? focusNode;

  /// Label left, short value right (numbers).
  final bool inline;

  /// What the number counts, shown after it ("min", "%").
  final String? unit;

  /// [unit] as a screen reader says it ("minutes", "percent").
  final String? unitSpoken;

  @override
  State<AdaptiveTextField> createState() => _AdaptiveTextFieldState();
}

class _AdaptiveTextFieldState extends State<AdaptiveTextField> {
  FocusNode? _ownFocus;

  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void dispose() {
    _ownFocus?.dispose();
    super.dispose();
  }

  String get _semanticLabel => widget.unitSpoken == null
      ? widget.label
      : '${widget.label}, ${widget.unitSpoken}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final invalid = widget.errorText != null;
    if (_ios(context)) {
      return widget.inline
          ? _iosInline(context, scheme)
          : _iosStacked(context, scheme);
    }
    final borderColor = invalid ? context.semantic.capacity : scheme.outline;
    final field = TextField(
      controller: widget.controller,
      focusNode: _focus,
      autofocus: widget.autofocus,
      textInputAction: widget.textInputAction,
      keyboardType: widget.keyboardType,
      textCapitalization: widget.textCapitalization,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      minLines: 1,
      maxLines: widget.maxLines,
      decoration: InputDecoration(
        suffixText: widget.unit,
        enabledBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radii.block),
          borderSide: BorderSide(color: borderColor),
        ),
      ),
    );
    return LabeledField(
      label: widget.label,
      childAnnouncesLabel: true,
      errorText: widget.errorText,
      helperText: widget.helperText,
      child: _withLeading(_merged(field)),
    );
  }

  /// One node for a screen reader: the label (and unit) joined to the field's
  /// own value and text-field role, not a labelled shell around a label-less
  /// field.
  Widget _merged(Widget field) =>
      Semantics(label: _semanticLabel, child: field);

  Widget _withLeading(Widget field) => widget.leading == null
      ? field
      : Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            widget.leading!,
            const SizedBox(width: Space.sm),
            Expanded(child: field),
          ],
        );

  CupertinoTextField _cupertinoField(
    BuildContext context,
    ColorScheme scheme, {
    TextAlign textAlign = TextAlign.start,
    // 12 pt above and below one line of 17 pt text: a 46 pt tap target.
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(vertical: Space.md),
  }) => CupertinoTextField.borderless(
    controller: widget.controller,
    focusNode: _focus,
    autofocus: widget.autofocus,
    textInputAction: widget.textInputAction,
    keyboardType: widget.keyboardType,
    textCapitalization: widget.textCapitalization,
    onChanged: widget.onChanged,
    onSubmitted: widget.onSubmitted,
    minLines: 1,
    maxLines: widget.maxLines,
    textAlign: textAlign,
    textAlignVertical: TextAlignVertical.center,
    padding: padding,
    style: context.appText.iosBody.copyWith(color: scheme.onSurface),
    cursorColor: scheme.primary,
  );

  /// Label above the value, as a stacked row (titles, descriptions).
  Widget _iosStacked(BuildContext context, ColorScheme scheme) {
    final field = _merged(_cupertinoField(context, scheme));
    return LabeledField(
      label: widget.label,
      childAnnouncesLabel: true,
      errorText: widget.errorText,
      helperText: widget.helperText,
      child: _withLeading(field),
    );
  }

  /// Label left, number right, the whole row focusing the field.
  Widget _iosInline(BuildContext context, ColorScheme scheme) {
    final text = context.appText;
    final scaler = MediaQuery.textScalerOf(context);
    final unit = widget.unit;
    final unitText = unit == null
        ? null
        : ExcludeSemantics(
            child: Text(
              unit,
              style: text.iosBody.copyWith(color: scheme.onSurfaceVariant),
            ),
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Inside the row padding. When the label would be squeezed (large
        // text on a narrow window) it moves above the value.
        final stacked = constraints.maxWidth < scaler.scale(280);
        final field = _merged(
          _cupertinoField(
            context,
            scheme,
            textAlign: stacked ? TextAlign.start : TextAlign.end,
            padding: const EdgeInsets.symmetric(vertical: Space.md),
          ),
        );
        final value = Row(
          mainAxisSize: stacked ? MainAxisSize.max : MainAxisSize.min,
          children: [
            stacked
                ? Expanded(child: field)
                : SizedBox(width: scaler.scale(72), child: field),
            if (unitText != null) ...[
              const SizedBox(width: Space.xs),
              unitText,
            ],
          ],
        );
        // The field announces the label; the visible copy is not read twice.
        final label = ExcludeSemantics(
          child: Text(
            widget.label,
            style: text.iosBody.copyWith(color: scheme.onSurface),
          ),
        );
        return GroupedRow.content(
          // The row is the target; the field inside focuses itself.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: _focus.requestFocus,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: Space.iosMinTarget - 2 * Space.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (stacked) ...[
                    label,
                    value,
                  ] else
                    Row(
                      children: [
                        Expanded(child: label),
                        const SizedBox(width: Space.md),
                        value,
                      ],
                    ),
                  if (widget.errorText != null)
                    FieldError(message: widget.errorText!),
                  if (widget.errorText == null && widget.helperText != null)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.xs),
                      child: Text(
                        widget.helperText!,
                        semanticsLabel: spokenDurations(widget.helperText!),
                        style: text.iosCaption,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A switch with its label on one row: a Material list tile on Android, a
/// grouped row with a Cupertino switch on iOS. The whole row toggles. The
/// switch goes under the label rather than split one of its words.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  // What the two switches take across (Material: track 52 and 4 each side).
  static const _materialSwitchWidth = 60.0;
  static const _cupertinoSwitchWidth = 59.0;

  /// The gap a list tile leaves between its title and its trailing widget.
  static const _tileGap = 16.0;

  @override
  Widget build(BuildContext context) =>
      _ios(context) ? _iosRow(context) : _materialRow(context);

  // What SwitchListTile builds, except that the switch can move under the
  // title. One widget for both places, so the row keeps its keyboard focus.
  Widget _materialRow(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final below =
          textWidths(
            context,
            label,
            Theme.of(context).textTheme.bodyLarge,
          ).word >
          constraints.maxWidth - _tileGap - _materialSwitchWidth;
      final control = ExcludeFocus(
        child: Switch(
          value: value,
          onChanged: onChanged,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
      return MergeSemantics(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: below
              ? Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: control,
                )
              : null,
          trailing: below ? null : control,
          onTap: () => onChanged(!value),
          // As SwitchListTile: the switch names the row's role.
          internalAddSemanticForOnTap: false,
        ),
      );
    },
  );

  Widget _iosRow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = context.appText.iosBody.copyWith(color: scheme.onSurface);
    return Semantics(
      container: true,
      label: label,
      // iOS draws a toggle as a UISwitch and dims it unless told it is on
      // duty: no `enabled` reads as disabled there.
      enabled: true,
      toggled: value,
      onTap: () => onChanged(!value),
      excludeSemantics: true,
      child: GroupedRow.content(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () => onChanged(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: Space.iosMinTarget - 2 * Space.sm,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final beside =
                    constraints.maxWidth - Space.md - _cupertinoSwitchWidth;
                final below = textWidths(context, label, style).word > beside;
                // A label as wide as the row sends the switch to the next
                // line without rebuilding it, so it keeps its focus.
                return Wrap(
                  spacing: Space.md,
                  runAlignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: below ? constraints.maxWidth : beside,
                      child: Text(label, style: style),
                    ),
                    CupertinoSwitch(
                      value: value,
                      activeTrackColor: scheme.primary,
                      onChanged: onChanged,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A text-style action with an icon, for "Add milestone" style rows: a tinted
/// grouped row on iOS, a Material text button on Android. At least 44 pt
/// (iOS) or 48 dp (Android) tall.
class InlineActionButton extends StatelessWidget {
  const InlineActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.iosIcon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final IconData iosIcon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_ios(context)) {
      return GroupedRow(
        title: label,
        tinted: true,
        leading: Icon(iosIcon, size: 20, color: theme.colorScheme.primary),
        onTap: onPressed,
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: AppButton.text(label: label, icon: icon, onPressed: onPressed),
    );
  }
}

/// A tappable row that shows a value and opens a picker (a date, a type): a
/// bordered block with the value and a chevron, labelled above, on Android; a
/// label-left, value-right row with a chevron on iOS.
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.errorText,
    this.helperText,
    this.placeholder = 'Choose',
  });

  final String label;
  final String? value;
  final VoidCallback onTap;
  final String? errorText;

  /// A hint under the field ("Plans 2 h. Change in Settings.").
  final String? helperText;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final spoken = '$label, ${value ?? placeholder}';
    if (_ios(context)) {
      final row = GroupedRow(
        title: label,
        subtitle: errorText == null ? helperText : null,
        value: value ?? placeholder,
        valuePlaceholder: value == null,
        chevron: true,
        onTap: onTap,
        semanticLabel: spoken,
        error: errorText == null ? null : FieldError(message: errorText!),
      );
      if (errorText != null || helperText == null) return row;
      // The row's label replaces its text: the hint under it is said as one.
      return Semantics(hint: spokenDurations(helperText!), child: row);
    }
    final invalid = errorText != null;
    return LabeledField(
      label: label,
      errorText: errorText,
      helperText: helperText,
      child: Semantics(
        button: true,
        label: spoken,
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radii.block),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            // The value starts where typed text does. The border takes a
            // hairline of the inset.
            padding: const EdgeInsetsDirectional.fromSTEB(
              Space.fieldInset - Space.hairline,
              Space.md,
              Space.md,
              Space.md,
            ),
            decoration: BoxDecoration(
              border: Border.all(
                color: invalid ? context.semantic.capacity : scheme.outline,
              ),
              borderRadius: const BorderRadius.all(Radii.block),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value ?? placeholder,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: value == null
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: Space.sm),
                Icon(
                  Icons.arrow_drop_down,
                  color: scheme.onSurfaceVariant,
                  size: 24,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Free content inside a [FormSection] (a progress bar, a message): a plain
/// widget on Android, a padded grouped row on iOS.
class FormBlock extends StatelessWidget {
  const FormBlock({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _ios(context) ? GroupedRow.content(child: child) : child;
}

/// A group of related fields: an inset grouped section with an optional
/// header and footer on iOS; on Android a heading above the fields, with the
/// footer text below them.
class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    this.header,
    this.footer,
    this.footerWidget,
    required this.children,
  });

  final String? header;
  final String? footer;
  final Widget? footerWidget;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (_ios(context)) {
      return GroupedSection(
        header: header,
        footer: footer,
        footerWidget: footerWidget,
        children: children,
      );
    }
    final theme = Theme.of(context);
    final footerChild =
        footerWidget ??
        (footer == null
            ? null
            : Text(footer!, style: theme.textTheme.bodySmall));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Semantics(
              header: true,
              child: Text(
                header!,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: Space.lg),
          children[i],
        ],
        if (footerChild != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: footerChild,
          ),
      ],
    );
  }
}

/// The scrolling frame of a form: readable width, the keyboard dismissed by
/// dragging. Android adds the gutter and an even gap between [children]; on
/// iOS the children are sections that carry their own margins, so every child
/// must be a section (or build one): a loose child would sit flush to the edge.
class FormPage extends StatelessWidget {
  const FormPage({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    final ios = _ios(context);
    return SafeArea(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: ios
            ? const EdgeInsets.only(bottom: Space.xxl)
            : EdgeInsets.fromLTRB(gutter, Space.lg, gutter, Space.xxl),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Space.maxContentWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (!ios && i > 0) const SizedBox(height: Space.lg),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
