import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';

enum AppButtonKind {
  /// The one primary action of a screen or block.
  filled,

  /// The quieter action beside it.
  secondary,

  /// A text action.
  text,
}

/// Every button of a page (BD6, DESIGN_SYSTEM §7, §9): Material 3 on Android,
/// the iOS filled, tinted and plain buttons on iOS. Bar, dialog and sheet
/// actions keep their platform widgets (`adaptive_dialogs.dart`).
///
/// A [AppButtonKind.text] button has no side padding, so its words start on the
/// margin of the text above it, and keeps the 48 dp / 44 pt target. Turn
/// [flush] off for one at the trailing end of a row.
class AppButton extends StatefulWidget {
  const AppButton.filled({
    super.key,
    required this.label,
    required this.onPressed,
    this.expand = false,
    this.busy = false,
    this.semanticLabel,
  }) : kind = AppButtonKind.filled,
       flush = false,
       destructive = false,
       icon = null,
       iosIcon = null,
       focusNode = null;

  const AppButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.expand = false,
    this.busy = false,
  }) : kind = AppButtonKind.secondary,
       semanticLabel = null,
       flush = false,
       destructive = false,
       icon = null,
       iosIcon = null,
       focusNode = null;

  const AppButton.text({
    super.key,
    required this.label,
    required this.onPressed,
    this.expand = false,
    this.flush = true,
    this.destructive = false,
    this.icon,
    this.iosIcon,
    this.focusNode,
  }) : kind = AppButtonKind.text,
       semanticLabel = null,
       busy = false;

  final AppButtonKind kind;
  final String label;

  /// What a screen reader says instead of [label].
  final String? semanticLabel;

  /// Null shows the button disabled.
  final VoidCallback? onPressed;

  /// Takes the whole width, its words centred.
  final bool expand;

  /// Inline progress before the words, which a screen reader is told of.
  /// Keyboard focus lost to the disabled button comes back afterwards.
  final bool busy;
  final bool flush;

  /// The danger color, for an action that deletes (always with words, and an
  /// icon where it sits beside a harmless one).
  final bool destructive;
  final IconData? icon;
  final IconData? iosIcon;

  /// For a text button that focus is moved to or from.
  final FocusNode? focusNode;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  /// The node of a filled or secondary button, the ones that can be busy.
  final _node = FocusNode();

  bool _refocus = false;

  /// Where focus went when the busy button gave it up.
  FocusNode? _parked;

  @override
  void didUpdateWidget(AppButton old) {
    super.didUpdateWidget(old);
    if (widget.busy && !old.busy && _node.hasPrimaryFocus) {
      _refocus = true;
      _parked = null;
      // Focus changes apply in a microtask after the frame that disables.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => scheduleMicrotask(
          () => _parked = FocusManager.instance.primaryFocus,
        ),
      );
    } else if (!widget.busy && old.busy && _refocus) {
      _refocus = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Not if the student moved on, or the page is no longer the one shown.
        if (mounted &&
            FocusManager.instance.primaryFocus == _parked &&
            (ModalRoute.of(context)?.isCurrent ?? true) &&
            TickerMode.valuesOf(context).enabled) {
          _node.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  AppButtonKind get kind => widget.kind;
  VoidCallback? get onPressed => widget.onPressed;
  bool get flush => widget.flush;
  bool get expand => widget.expand;
  bool get destructive => widget.destructive;
  FocusNode? get focusNode => widget.focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ios = isCupertinoPlatform(theme.platform);
    final enabled = onPressed != null;
    final glyph = ios ? widget.iosIcon ?? widget.icon : widget.icon;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.busy) ...[
          // The app's word for a spinner (DelayedProgress), live so it is
          // said when the button turns busy.
          Semantics(
            label: 'Loading',
            liveRegion: true,
            excludeSemantics: true,
            child: SizedBox.square(
              dimension: Space.lg,
              child: ios
                  ? const CupertinoActivityIndicator()
                  : const CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
          const SizedBox(width: Space.sm),
        ],
        if (glyph != null) ...[
          Icon(glyph, size: 18),
          const SizedBox(width: Space.sm),
        ],
        Flexible(
          child: Text(
            widget.label,
            semanticsLabel: widget.semanticLabel,
            textAlign: flush ? TextAlign.start : TextAlign.center,
          ),
        ),
      ],
    );
    final button = ios
        // CupertinoButton does not say it is disabled, and without a container
        // it merges with the text around it into one big button.
        ? Semantics(
            container: true,
            enabled: enabled,
            child: _cupertino(scheme, child, enabled),
          )
        : _material(scheme, child);
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }

  /// Material gives a button no vertical padding, so a label on two lines, or
  /// a very large one, would touch the edge. The 48 dp height hides this
  /// otherwise.
  static Widget _roomy(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.sm),
    child: child,
  );

  Widget _material(ColorScheme scheme, Widget child) => switch (kind) {
    AppButtonKind.filled => FilledButton(
      focusNode: _node,
      onPressed: onPressed,
      child: _roomy(child),
    ),
    AppButtonKind.secondary => OutlinedButton(
      focusNode: _node,
      onPressed: onPressed,
      child: _roomy(child),
    ),
    AppButtonKind.text => TextButton(
      focusNode: focusNode,
      style: TextButton.styleFrom(
        padding: flush && !expand ? EdgeInsets.zero : null,
        alignment: flush && !expand
            ? AlignmentDirectional.centerStart
            : Alignment.center,
        foregroundColor: destructive ? scheme.error : null,
      ),
      onPressed: onPressed,
      child: child,
    ),
  };

  Widget _cupertino(ColorScheme scheme, Widget child, bool enabled) {
    const size = Size(Space.iosMinTarget, Space.iosMinTarget);
    const padding = EdgeInsets.symmetric(
      horizontal: Space.lg,
      vertical: Space.md,
    );
    final words = DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: kIosSystemFontFamily),
      child: child,
    );
    switch (kind) {
      case AppButtonKind.filled:
        return CupertinoButton.filled(
          focusNode: _node,
          minimumSize: size,
          padding: padding,
          // The stock disabled fill keeps white words, which cannot be read.
          disabledColor: scheme.surfaceContainerHighest,
          foregroundColor: enabled ? null : scheme.onSurfaceVariant,
          onPressed: onPressed,
          child: words,
        );
      case AppButtonKind.secondary:
        // The accent container keeps accent words at 4.5:1 in both themes,
        // which the stock translucent tint does not.
        return CupertinoButton(
          focusNode: _node,
          minimumSize: size,
          padding: padding,
          color: scheme.primaryContainer,
          disabledColor: scheme.surfaceContainerHighest,
          foregroundColor: enabled ? scheme.primary : scheme.onSurfaceVariant,
          onPressed: onPressed,
          child: words,
        );
      case AppButtonKind.text:
        final aligned = flush && !expand;
        return CupertinoButton(
          focusNode: focusNode,
          minimumSize: size,
          padding: aligned
              ? const EdgeInsets.symmetric(vertical: Space.sm)
              : padding,
          alignment: aligned
              ? AlignmentDirectional.centerStart
              : Alignment.center,
          foregroundColor: enabled && destructive ? scheme.error : null,
          onPressed: onPressed,
          child: words,
        );
    }
  }
}
