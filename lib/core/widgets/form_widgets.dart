import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import 'page_scaffold.dart';

/// Form building blocks (DESIGN_SYSTEM §9): a visible label above every field
/// (never placeholder-only) and the error under it in the capacity color with
/// an icon, so an error is never color alone. The next checklist batch (full
/// task form, validation, unsaved-changes prompt) builds on these.

/// A label above [child] and, when [errorText] is set, the error below it.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.errorText,
    this.helperText,
  });

  final String label;
  final Widget child;
  final String? errorText;
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: Space.xs),
          child: Text(label, style: theme.textTheme.labelLarge),
        ),
        child,
        if (errorText != null) FieldError(message: errorText!),
        if (errorText == null && helperText != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(helperText!, style: theme.textTheme.bodySmall),
          ),
      ],
    );
  }
}

/// The message under an invalid field: icon and text in the capacity color.
class FieldError extends StatelessWidget {
  const FieldError({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final color = context.semantic.capacity;
    final cupertino = isCupertinoPlatform(Theme.of(context).platform);
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              cupertino
                  ? CupertinoIcons.exclamationmark_circle
                  : Icons.error_outline,
              size: 18,
              color: color,
            ),
            const SizedBox(width: Space.xs),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A single-line (or multi-line) text input: Cupertino on iOS, Material on
/// Android, labelled above and showing [errorText] below.
class AdaptiveTextField extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final invalid = errorText != null;
    final borderColor = invalid ? context.semantic.capacity : scheme.outline;
    final Widget field = isCupertinoPlatform(theme.platform)
        ? CupertinoTextField(
            controller: controller,
            autofocus: autofocus,
            textInputAction: textInputAction,
            keyboardType: keyboardType,
            textCapitalization: textCapitalization,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            minLines: 1,
            maxLines: maxLines,
            padding: const EdgeInsets.all(Space.md),
            style: TextStyle(
              fontFamily: kIosSystemFontFamily,
              fontSize: 17,
              color: scheme.onSurface,
            ),
            cursorColor: scheme.primary,
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border.all(color: borderColor),
              borderRadius: const BorderRadius.all(Radii.block),
            ),
          )
        : TextField(
            controller: controller,
            autofocus: autofocus,
            textInputAction: textInputAction,
            keyboardType: keyboardType,
            textCapitalization: textCapitalization,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            minLines: 1,
            maxLines: maxLines,
            decoration: InputDecoration(
              enabledBorder: OutlineInputBorder(
                borderRadius: const BorderRadius.all(Radii.block),
                borderSide: BorderSide(color: borderColor),
              ),
            ),
          );
    return LabeledField(
      label: label,
      errorText: errorText,
      helperText: helperText,
      child: leading == null
          ? Semantics(label: label, textField: true, child: field)
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                leading!,
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Semantics(label: label, textField: true, child: field),
                ),
              ],
            ),
    );
  }
}

/// A text-style action with an icon, for "Add milestone" style rows: a
/// Cupertino button on iOS, a Material text button on Android. At least 48 dp
/// tall.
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
    if (isCupertinoPlatform(theme.platform)) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 48),
          onPressed: onPressed,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(iosIcon, size: 20),
              const SizedBox(width: Space.xs),
              Flexible(
                child: Text(
                  label,
                  style: const TextStyle(fontFamily: kIosSystemFontFamily),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
      ),
    );
  }
}

/// A tappable row that shows a value and opens a picker (a date, a type): a
/// bordered block with the value and a chevron, labelled above like a field.
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.errorText,
    this.placeholder = 'Choose',
  });

  final String label;
  final String? value;
  final VoidCallback onTap;
  final String? errorText;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cupertino = isCupertinoPlatform(theme.platform);
    final invalid = errorText != null;
    return LabeledField(
      label: label,
      errorText: errorText,
      child: Semantics(
        button: true,
        label: '$label, ${value ?? placeholder}',
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radii.block),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.md,
              vertical: Space.md,
            ),
            decoration: BoxDecoration(
              color: cupertino ? scheme.surface : null,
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
                  cupertino
                      ? CupertinoIcons.chevron_forward
                      : Icons.arrow_drop_down,
                  color: scheme.onSurfaceVariant,
                  size: cupertino ? 18 : 24,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The scrolling frame of a form: gutter padding, readable width, even spacing
/// between [children], and the keyboard dismissed by dragging.
class FormPage extends StatelessWidget {
  const FormPage({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    return SafeArea(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(gutter, Space.lg, gutter, Space.xxl),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Space.maxContentWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: Space.lg),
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
