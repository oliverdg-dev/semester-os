import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/time/civil_format.dart';
import '../../../../core/widgets/grouped_list.dart';
import '../../../tasks/domain/task.dart';

/// One section of the page: an iOS inset group, or a Material heading with
/// rows parted by hairlines. No cards on Android.
class InsightSection extends StatelessWidget {
  const InsightSection({
    super.key,
    required this.header,
    required this.children,
  });

  final String header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isCupertinoPlatform(theme.platform)) {
      return GroupedSection(
        header: header,
        inset: false,
        children: [for (final c in children) GroupedRow.content(child: c)],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            container: true,
            child: Text(header, style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: Space.xs),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.sm),
              child: children[i],
            ),
          ],
        ],
      ),
    );
  }
}

/// A tappable line that keeps the target size of the platform and is read as
/// one button.
class TapRow extends StatelessWidget {
  const TapRow({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.expanded,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  /// Non-null for a row that opens and closes others.
  final bool? expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    final body = Row(
      children: [
        Expanded(child: child),
        const SizedBox(width: Space.sm),
        Icon(
          switch (expanded) {
            null => ios ? CupertinoIcons.chevron_forward : Icons.chevron_right,
            true => ios ? CupertinoIcons.chevron_up : Icons.expand_less,
            false => ios ? CupertinoIcons.chevron_down : Icons.expand_more,
          },
          size: 18,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ],
    );
    final box = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: ios ? Space.iosMinTarget : Space.minTarget,
      ),
      child: body,
    );
    return Semantics(
      container: true,
      button: true,
      expanded: expanded,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: ios
          ? CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(Space.iosMinTarget, Space.iosMinTarget),
              alignment: AlignmentDirectional.centerStart,
              onPressed: onTap,
              child: box,
            )
          : InkWell(onTap: onTap, child: box),
    );
  }
}

/// A task and when it is due; a tap opens it.
class TaskDeadlineRow extends StatelessWidget {
  const TaskDeadlineRow(
    this.task, {
    super.key,
    required this.onTap,
    this.indent = 0,
  });

  final Task task;
  final VoidCallback onTap;

  /// For a row under a [Disclosure].
  final double indent;

  @override
  Widget build(BuildContext context) => TapRow(
    label: '${task.title}, ${formatDue(task.deadline)}',
    onTap: onTap,
    child: Padding(
      padding: EdgeInsetsDirectional.only(
        start: indent,
        top: Space.xs,
        bottom: Space.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(task.title, style: Theme.of(context).textTheme.bodyLarge),
          Text(formatDue(task.deadline), style: context.appText.numericSmall),
        ],
      ),
    ),
  );
}

/// Which [Disclosure]s are open. Kept above the column layout, so a resize or
/// new data does not close one.
final openDisclosuresProvider = NotifierProvider<OpenDisclosures, Set<String>>(
  OpenDisclosures.new,
);

class OpenDisclosures extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void toggle(String id) =>
      state = state.contains(id) ? state.difference({id}) : {...state, id};
}

/// A [TapRow] that shows [children] under it while open.
class Disclosure extends ConsumerWidget {
  const Disclosure({
    super.key,
    required this.id,
    required this.title,
    required this.detail,
    required this.children,
  });

  final String id;
  final String title;
  final String? detail;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final detail = this.detail;
    final open = ref.watch(openDisclosuresProvider).contains(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TapRow(
          label: [title, ?detail].join(', '),
          expanded: open,
          onTap: () => ref.read(openDisclosuresProvider.notifier).toggle(id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: theme.textTheme.bodyLarge),
              if (detail != null)
                Text(detail, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        if (open) ...children,
      ],
    );
  }
}

/// Filled, hollow and grey bars differ in more than one way, so no chart
/// relies on hue.
enum BarStyle { studied, planned, unplanned }

/// A bar of a chart.
class Bar extends StatelessWidget {
  const Bar({super.key, required this.style, this.width, this.height});

  final BarStyle style;
  final double? width;
  final double? height;

  /// The shortest a bar with any time is drawn: enough for the hollow one to
  /// stay hollow.
  static const minExtent = 6.0;

  @override
  Widget build(BuildContext context) {
    // No time, no bar: an empty outline would still draw its border.
    if (width == 0 || height == 0) return const SizedBox.shrink();
    final muted = context.semantic.textSecondary;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: switch (style) {
          BarStyle.studied => Theme.of(context).colorScheme.primary,
          BarStyle.planned => null,
          BarStyle.unplanned => muted,
        },
        border: style == BarStyle.planned
            ? Border.all(color: muted, width: 1.5)
            : null,
      ),
    );
  }
}

/// The names of the kinds of bar in a chart. The values are already in text,
/// so a screen reader skips it.
class Legend extends StatelessWidget {
  const Legend(this.entries, {super.key});

  final List<(BarStyle, String)> entries;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Wrap(
      spacing: Space.lg,
      runSpacing: Space.xs,
      children: [
        for (final (style, label) in entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Bar(style: style, width: Space.md, height: Space.md),
              const SizedBox(width: Space.xs),
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
      ],
    ),
  );
}
