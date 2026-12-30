import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import 'keyboard_focus.dart';
import 'page_scaffold.dart';
import 'text_widths.dart';

/// The iOS inset grouped list (BD6, DESIGN_SYSTEM §7): the building block of
/// Settings and of every form on iOS. Flutter's `CupertinoListSection` is not
/// used: its header is 20 pt bold, its footer 17 pt, its tiles truncate their
/// titles to one line and its margins ignore the page gutter.
///
/// - [GroupedSection] draws one rounded group with hairline dividers, an
///   optional 13 pt header above it and footer below it.
/// - [GroupedRow] is one row: a title that wraps, an optional value on the
///   trailing side (under the title rather than split a word of either), an
///   optional leading icon and chevron (left out, in that order, rather than
///   split a word), at least 44 pt tall.

/// A rounded group of rows on the page background, with an optional [header]
/// above it and [footer] below it. Both read in the iOS Footnote style
/// (13 pt, regular, secondary color) and the header is announced as a heading.
class GroupedSection extends StatelessWidget {
  const GroupedSection({
    super.key,
    this.header,
    this.footer,
    this.footerWidget,
    this.inset = true,
    required this.children,
  }) : assert(footer == null || footerWidget == null);

  final String? header;
  final String? footer;

  /// A footer that is more than plain text (a live preview).
  final Widget? footerWidget;
  final List<Widget> children;

  /// False inside a page that already applies the gutter.
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final caption = context.appText.iosCaption;
    final gutter = inset ? pageGutter(context) : 0.0;
    // Header and footer text lines up with the text inside the rows.
    final textInset = gutter + Space.lg;
    final footerChild =
        footerWidget ?? (footer == null ? null : Text(footer!, style: caption));
    return Padding(
      padding: const EdgeInsets.only(top: Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                textInset,
                0,
                textInset,
                Space.sm,
              ),
              child: Semantics(
                header: true,
                child: Text(header!, style: caption),
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: ClipRRect(
              borderRadius: const BorderRadius.all(Radii.group),
              child: DecoratedBox(
                decoration: BoxDecoration(color: scheme.surface),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < children.length; i++) ...[
                      if (i > 0)
                        Container(
                          height: _hairline,
                          margin: const EdgeInsetsDirectional.only(
                            start: Space.lg,
                          ),
                          color: scheme.outlineVariant,
                        ),
                      children[i],
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (footerChild != null)
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                textInset,
                Space.sm,
                textInset,
                0,
              ),
              child: footerChild,
            ),
        ],
      ),
    );
  }

  static const _hairline = 0.5;
}

/// One row of a [GroupedSection]. Either a [title] row (with an optional
/// [subtitle], [value] and [leading]) or a [child] row for custom
/// content such as a text field. Text wraps at large sizes; nothing is
/// ellipsized. A row with [onTap] highlights while pressed and is announced as
/// a button.
class GroupedRow extends StatelessWidget {
  const GroupedRow({
    super.key,
    required String this.title,
    this.subtitle,
    this.value,
    this.valuePlaceholder = false,
    this.leading,
    this.chevron = false,
    this.tinted = false,
    this.tint,
    this.onTap,
    this.error,
    this.semanticLabel,
  }) : child = null,
       padding = null;

  /// A row around custom [child] content, with the row padding and minimum
  /// height. [onTap] makes the whole row tappable.
  const GroupedRow.content({
    super.key,
    required Widget this.child,
    this.onTap,
    this.padding,
  }) : title = null,
       subtitle = null,
       value = null,
       valuePlaceholder = false,
       leading = null,
       chevron = false,
       tinted = false,
       tint = null,
       error = null,
       semanticLabel = null;

  final String? title;
  final String? subtitle;

  /// The current setting, at the trailing side.
  final String? value;

  /// [value] is a prompt ("Choose a date"), shown in the secondary color.
  final bool valuePlaceholder;

  /// An icon, so that its width is known before layout.
  final Icon? leading;
  final bool chevron;

  /// An action row ("Add milestone"): the title in the tint color.
  final bool tinted;

  /// Overrides the title colour (a destructive action).
  final Color? tint;
  final VoidCallback? onTap;
  final Widget? child;

  /// Replaces the default row padding (a [GroupedRow.content] row only).
  final EdgeInsetsGeometry? padding;

  /// A validation message under the row, with its icon.
  final Widget? error;

  /// Replaces the merged text of the row for a screen reader.
  final String? semanticLabel;

  static const _valueShare = 0.6;
  static const double _chevronSize = 18;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = context.appText;
    final Widget body;
    if (child != null) {
      body = child!;
    } else {
      final titleStyle = text.iosBody.copyWith(
        color: tint ?? (tinted ? scheme.primary : scheme.onSurface),
      );
      final valueStyle = text.iosBody.copyWith(
        color: valuePlaceholder ? scheme.primary : scheme.onSurfaceVariant,
      );
      body = LayoutBuilder(
        builder: (context, constraints) {
          final share = constraints.maxWidth * _valueShare;
          // The value goes under the title where beside it a word would be
          // split: its own (a time range is one), or one of the title's. Where
          // a word still does not fit, the icon goes (decorative: the title
          // names the row), then the chevron if that is what it takes (the
          // row stays a button).
          var below = false;
          var icon = leading;
          var arrow = chevron;
          if (value != null || icon != null || arrow) {
            var word = textWidths(context, title!, titleStyle).word;
            if (subtitle != null) {
              word = math.max(
                word,
                textWidths(context, subtitle!, text.iosCaption).word,
              );
            }
            var iconRoom = 0.0;
            if (icon != null) {
              final size = icon.size ?? IconTheme.of(context).size ?? 24;
              iconRoom = size + Space.md;
            }
            final arrowRoom = arrow ? Space.sm + _chevronSize : 0.0;
            final width = constraints.maxWidth;
            if (value != null) {
              final beside = textWidths(context, value!, valueStyle);
              final left =
                  width -
                  iconRoom -
                  arrowRoom -
                  Space.md -
                  math.min(share, beside.line);
              below = beside.word > share || word > left;
              if (below) word = math.max(word, beside.word);
            }
            if ((value == null || below) &&
                word > width - iconRoom - arrowRoom) {
              icon = null;
              // A word wider than the whole row keeps its chevron.
              if (word > width - arrowRoom && word <= width) arrow = false;
            }
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (icon != null) ...[icon, const SizedBox(width: Space.md)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title!, style: titleStyle),
                    if (subtitle != null) ...[
                      const SizedBox(height: Space.xs),
                      Text(subtitle!, style: text.iosCaption),
                    ],
                    if (below) Text(value!, style: valueStyle),
                  ],
                ),
              ),
              if (value != null && !below) ...[
                const SizedBox(width: Space.md),
                // The value takes the room it needs, up to 60% of the row, then
                // wraps; the title wraps in what is left. Nothing is cut off.
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: share),
                  child: Text(
                    value!,
                    textAlign: TextAlign.end,
                    style: valueStyle,
                  ),
                ),
              ],
              if (arrow) ...[
                const SizedBox(width: Space.sm),
                Icon(
                  CupertinoIcons.chevron_forward,
                  size: _chevronSize,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ],
          );
        },
      );
    }
    // One announcement for the whole tappable row: "Subject, No subject". The
    // error stays its own node, or a screen reader would never hear it.
    final spoken = semanticLabel ?? [?title, ?subtitle, ?value].join(', ');
    final replaced =
        semanticLabel != null || (onTap != null && spoken.isNotEmpty);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Space.iosMinTarget),
      child: Padding(
        padding:
            padding ??
            EdgeInsets.symmetric(
              horizontal: Space.lg,
              vertical: child != null ? Space.sm : Space.md,
            ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              excluding: replaced,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: body,
              ),
            ),
            if (error != null) Semantics(container: true, child: error),
          ],
        ),
      ),
    );
    if (onTap == null) {
      if (semanticLabel == null) return row;
      return Semantics(container: true, label: semanticLabel, child: row);
    }
    return Semantics(
      button: true,
      label: replaced ? spoken : null,
      onTap: onTap,
      child: _Pressable(onTap: onTap!, child: row),
    );
  }
}

/// Tap target with the iOS pressed highlight that the keyboard can also reach
/// (Tab, then Enter or Space) and that shows where it is. Keeps the row's
/// semantics: the caller wraps it in a button [Semantics].
class _Pressable extends StatefulWidget {
  const _Pressable({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return KeyboardTarget(
      onActivate: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The row's Semantics carries the tap; a second node would be unnamed.
        excludeFromSemantics: true,
        onTap: widget.onTap,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        child: ColoredBox(
          color: _pressed ? scheme.surfaceContainerHighest : Colors.transparent,
          child: widget.child,
        ),
      ),
    );
  }
}
