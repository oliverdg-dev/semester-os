import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import 'grouped_list.dart';
import 'page_scaffold.dart';

/// One row of a settings-shaped list. Exactly one of [subtitle] and [value]
/// is usually set: [subtitle] explains, [value] shows the current setting.
class SettingsTile {
  const SettingsTile({
    required this.title,
    this.subtitle,
    this.value,
    this.icon,
    this.iosIcon,
    this.onTap,
    this.isAction = false,
  });

  final String title;
  final String? subtitle;
  final String? value;
  final IconData? icon;
  final IconData? iosIcon;
  final VoidCallback? onTap;

  /// An action row (e.g. "Copy diagnostics"): tinted, no chevron.
  final bool isAction;
}

/// A group of settings rows (BD6): an inset grouped list on iOS, Material
/// list tiles on Android.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, this.header, required this.tiles});

  final String? header;
  final List<SettingsTile> tiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isCupertinoPlatform(theme.platform)) return _ios(context, theme);
    final gutter = pageGutter(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null)
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, Space.lg, gutter, Space.sm),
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
        for (final t in tiles)
          ListTile(
            contentPadding: EdgeInsets.symmetric(horizontal: gutter),
            leading: t.icon == null ? null : Icon(t.icon),
            title: Text(
              t.title,
              style: t.isAction
                  ? TextStyle(color: theme.colorScheme.primary)
                  : null,
            ),
            subtitle: t.subtitle == null ? null : Text(t.subtitle!),
            trailing: t.value == null
                ? null
                : Text(t.value!, style: context.appText.numeric),
            onTap: t.onTap,
          ),
      ],
    );
  }

  Widget _ios(BuildContext context, ThemeData theme) {
    final scheme = theme.colorScheme;
    return GroupedSection(
      header: header,
      children: [
        for (final t in tiles)
          GroupedRow(
            leading: t.iosIcon == null
                ? null
                : Icon(t.iosIcon, color: scheme.primary),
            title: t.title,
            subtitle: t.subtitle,
            value: t.value,
            tinted: t.isAction,
            chevron: t.onTap != null && !t.isAction,
            onTap: t.onTap,
          ),
      ],
    );
  }
}

/// A settings list: clear of side insets and no wider than a reading column
/// (RESPONSIVE_DESIGN §1).
class SettingsColumn extends StatelessWidget {
  const SettingsColumn({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Space.maxContentWidth),
        child: ListView(children: children),
      ),
    ),
  );
}
